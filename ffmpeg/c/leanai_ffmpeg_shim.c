/* leanai FFmpeg C shim：libav 解碼（第一版：視訊逐畫格 → RGBA / GRAY8）。
 *
 * 設計原則（見 ffmpeg/doc/roadmap.md）：
 * - AVFrame/AVPacket/SwsContext 等 libav 物件生命週期全部關在本檔內，
 *   Lean 端只看到 ByteArray 與 UInt64 handle，絕不曝露 libav 指標。
 * - handle 以 uintptr_t 傳遞（0 代表失敗/已關閉）。
 */
#include <lean/lean.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
#include <libavutil/imgutils.h>

typedef struct {
  AVFormatContext* fmt;
  AVCodecContext* codec;
  int vidx;                       /* 視訊串流索引 */
  AVFrame* frame;                 /* 解碼器輸出 */
  AVPacket* pkt;
  struct SwsContext* sws;         /* 縮放/格式轉換（快取） */
  int swsSrcW, swsSrcH, swsDstW, swsDstH;
  int swsSrcFmt, swsDstFmt;       /* enum AVPixelFormat */
  uint8_t* out;                   /* 轉換後畫素（連續，無 padding） */
  int outCap;
  int outW, outH;                 /* 轉換後尺寸 */
  long index;                     /* 已解碼畫格數 */
  int64_t ptsMs;                  /* 目前畫格時間戳（毫秒） */
  int eof;
} VideoDec;

static void dec_free(void* p) {
  VideoDec* d = (VideoDec*)p;
  if (!d) return;
  if (d->sws) sws_freeContext(d->sws);
  if (d->out) free(d->out);
  if (d->frame) av_frame_free(&d->frame);
  if (d->pkt) av_packet_free(&d->pkt);
  if (d->codec) avcodec_free_context(&d->codec);
  if (d->fmt) avformat_close_input(&d->fmt);
  free(d);
}

/* 取得轉換後畫素：把目前 d->frame 轉成 dstFmt/dstW/dstH，寫入 d->out。 */
static int dec_convert(VideoDec* d, int dstFmt, int dstW, int dstH) {
  int bytes = (dstFmt == AV_PIX_FMT_GRAY8) ? dstW * dstH : dstW * dstH * 4;
  if (bytes <= 0) return -1;
  if (!d->out || d->outCap < bytes) {
    uint8_t* p = (uint8_t*)realloc(d->out, bytes);
    if (!p) return -1;
    d->out = p;
    d->outCap = bytes;
  }
  if (!d->sws || d->swsSrcW != d->frame->width || d->swsSrcH != d->frame->height ||
      d->swsSrcFmt != d->frame->format || d->swsDstW != dstW || d->swsDstH != dstH ||
      d->swsDstFmt != dstFmt) {
    if (d->sws) sws_freeContext(d->sws);
    d->sws = sws_getContext(d->frame->width, d->frame->height, (enum AVPixelFormat)d->frame->format,
                            dstW, dstH, (enum AVPixelFormat)dstFmt,
                            SWS_BILINEAR, NULL, NULL, NULL);
    if (!d->sws) return -1;
    d->swsSrcW = d->frame->width;
    d->swsSrcH = d->frame->height;
    d->swsSrcFmt = d->frame->format;
    d->swsDstW = dstW;
    d->swsDstH = dstH;
    d->swsDstFmt = dstFmt;
  }
  uint8_t* dstData[4] = { d->out, NULL, NULL, NULL };
  int dstLinesize[4] = { (dstFmt == AV_PIX_FMT_GRAY8) ? dstW : dstW * 4, 0, 0, 0 };
  if (sws_scale(d->sws, (const uint8_t* const*)d->frame->data, d->frame->linesize,
                0, d->frame->height, dstData, dstLinesize) <= 0)
    return -1;
  d->outW = dstW;
  d->outH = dstH;
  return 0;
}

/* 不斷餵 packet 直到解出一個畫格；回傳 0 表示 d->frame 可用。 */
static int dec_next(VideoDec* d) {
  int ret;
  while (1) {
    ret = avcodec_receive_frame(d->codec, d->frame);
    if (ret == 0) return 0;
    if (ret == AVERROR_EOF) return -1;
    if (ret != AVERROR(EAGAIN)) return -1;
    /* 需要更多輸入 */
    int sent = 0;
    while (1) {
      ret = av_read_frame(d->fmt, d->pkt);
      if (ret < 0) {
        /* 檔案結束：沖刷解碼器 */
        avcodec_send_packet(d->codec, NULL);
        sent = 1;
        break;
      }
      if (d->pkt->stream_index == d->vidx) {
        avcodec_send_packet(d->codec, d->pkt);
        av_packet_unref(d->pkt);
        sent = 1;
        break;
      }
      av_packet_unref(d->pkt);
    }
    (void)sent;
  }
}

LEAN_EXPORT lean_obj_res leanai_ffmpeg_open(b_lean_obj_arg path, lean_obj_arg w) {
  (void)w;
  const char* cpath = lean_string_cstr(path);
  VideoDec* d = (VideoDec*)calloc(1, sizeof(VideoDec));
  if (!d) return lean_io_result_mk_ok(lean_box_uint64(0));
  if (avformat_open_input(&d->fmt, cpath, NULL, NULL) < 0) { dec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  if (avformat_find_stream_info(d->fmt, NULL) < 0) { dec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  int vidx = av_find_best_stream(d->fmt, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
  if (vidx < 0) { dec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  d->vidx = vidx;
  AVStream* st = d->fmt->streams[vidx];
  const AVCodec* codec = avcodec_find_decoder(st->codecpar->codec_id);
  if (!codec) { dec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  d->codec = avcodec_alloc_context3(codec);
  if (!d->codec) { dec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  if (avcodec_parameters_to_context(d->codec, st->codecpar) < 0) { dec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  if (avcodec_open2(d->codec, codec, NULL) < 0) { dec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  d->frame = av_frame_alloc();
  d->pkt = av_packet_alloc();
  if (!d->frame || !d->pkt) { dec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  return lean_io_result_mk_ok(lean_box_uint64((uint64_t)(uintptr_t)d));
}

/* 跳到指定秒數（毫秒為單位傳入）；成功 0、失敗非 0。 */
LEAN_EXPORT lean_obj_res leanai_ffmpeg_seek(uint64_t h, uint64_t ms, lean_obj_arg w) {
  (void)w;
  VideoDec* d = (VideoDec*)(uintptr_t)h;
  if (!d) return lean_io_result_mk_ok(lean_box_uint32(1));
  AVStream* st = d->fmt->streams[d->vidx];
  int64_t ts = (int64_t)(ms / 1000.0 / av_q2d(st->time_base));
  if (av_seek_frame(d->fmt, d->vidx, ts, AVSEEK_FLAG_BACKWARD) < 0) {
    if (av_seek_frame(d->fmt, -1, ts, AVSEEK_FLAG_BACKWARD) < 0) {
      return lean_io_result_mk_ok(lean_box_uint32(2));
    }
  }
  avcodec_flush_buffers(d->codec);
  d->eof = 0;
  return lean_io_result_mk_ok(lean_box_uint32(0));
}

/* 下一個畫格：pixfmt 0=RGBA 1=GRAY8；dstW/dstH 0,0 = 原尺寸。
 * 回傳 ByteArray；EOF 回傳空 ByteArray。 */
LEAN_EXPORT lean_obj_res leanai_ffmpeg_next_frame(uint64_t h, uint32_t pixfmt,
                                                  uint32_t dstW, uint32_t dstH, lean_obj_arg w) {
  (void)w;
  VideoDec* d = (VideoDec*)(uintptr_t)h;
  if (!d || d->eof) return lean_io_result_mk_ok(lean_alloc_sarray(1, 0, 0));
  if (dec_next(d) != 0) {
    d->eof = 1;
    return lean_io_result_mk_ok(lean_alloc_sarray(1, 0, 0));
  }
  int fmt = (pixfmt == 1) ? AV_PIX_FMT_GRAY8 : AV_PIX_FMT_RGBA;
  int wOut = (dstW > 0) ? (int)dstW : d->frame->width;
  int hOut = (dstH > 0) ? (int)dstH : d->frame->height;
  if (dec_convert(d, fmt, wOut, hOut) != 0) {
    d->eof = 1;
    return lean_io_result_mk_ok(lean_alloc_sarray(1, 0, 0));
  }
  int bytes = (fmt == AV_PIX_FMT_GRAY8) ? wOut * hOut : wOut * hOut * 4;
  AVStream* st = d->fmt->streams[d->vidx];
  d->index += 1;
  d->ptsMs = (int64_t)(av_q2d(st->time_base) * d->frame->pts * 1000.0);
  lean_object* out = lean_alloc_sarray(1, bytes, bytes);
  memcpy(lean_sarray_cptr(out), d->out, bytes);
  return lean_io_result_mk_ok(out);
}

/* 目前畫格的資訊：24 bytes = [index u64][width u32][height u32][ptsMs u64]。 */
LEAN_EXPORT lean_obj_res leanai_ffmpeg_frame_meta(uint64_t h, lean_obj_arg w) {
  (void)w;
  VideoDec* d = (VideoDec*)(uintptr_t)h;
  if (!d) return lean_io_result_mk_ok(lean_alloc_sarray(1, 0, 0));
  lean_object* out = lean_alloc_sarray(1, 24, 24);
  uint8_t* p = (uint8_t*)lean_sarray_cptr(out);
  uint64_t idx = (uint64_t)d->index;
  uint32_t wd = (uint32_t)(d->outW > 0 ? d->outW : d->frame->width);
  uint32_t ht = (uint32_t)(d->outH > 0 ? d->outH : d->frame->height);
  uint64_t ms = (uint64_t)d->ptsMs;
  memcpy(p, &idx, 8);
  memcpy(p + 8, &wd, 4);
  memcpy(p + 12, &ht, 4);
  memcpy(p + 16, &ms, 8);
  return lean_io_result_mk_ok(out);
}

LEAN_EXPORT lean_obj_res leanai_ffmpeg_close(uint64_t h, lean_obj_arg w) {
  (void)w;
  VideoDec* d = (VideoDec*)(uintptr_t)h;
  if (d) dec_free(d);
  return lean_io_result_mk_ok(lean_box_uint32(0));
}

/* ────────────────────────────────────────────────────────────────────────
 * 音訊解碼（第四階段）：avcodec + swresample → 交錯 f32 PCM
 * ──────────────────────────────────────────────────────────────────────── */
#include <libswresample/swresample.h>

typedef struct {
  AVFormatContext* fmt;
  AVCodecContext* codec;
  int aidx;
  AVFrame* frame;
  AVPacket* pkt;
  SwrContext* swr;
  int targetRate, targetCh;
  uint8_t* out;
  int outCap;
  int64_t totalSamples;   /* 每聲道累積樣本數 */
  int eof;
} AudioDec;

static void adec_free(void* p) {
  AudioDec* d = (AudioDec*)p;
  if (!d) return;
  if (d->swr) swr_free(&d->swr);
  if (d->frame) av_frame_free(&d->frame);
  if (d->pkt) av_packet_free(&d->pkt);
  if (d->codec) avcodec_free_context(&d->codec);
  if (d->fmt) avformat_close_input(&d->fmt);
  if (d->out) free(d->out);
  free(d);
}

LEAN_EXPORT lean_obj_res leanai_ffmpeg_audio_open(b_lean_obj_arg path,
                                                  uint32_t targetRate, uint32_t targetCh,
                                                  lean_obj_arg w) {
  (void)w;
  const char* cpath = lean_string_cstr(path);
  AudioDec* d = (AudioDec*)calloc(1, sizeof(AudioDec));
  if (!d) return lean_io_result_mk_ok(lean_box_uint64(0));
  if (avformat_open_input(&d->fmt, cpath, NULL, NULL) < 0) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  if (avformat_find_stream_info(d->fmt, NULL) < 0) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  int aidx = av_find_best_stream(d->fmt, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
  if (aidx < 0) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  d->aidx = aidx;
  AVStream* st = d->fmt->streams[aidx];
  const AVCodec* codec = avcodec_find_decoder(st->codecpar->codec_id);
  if (!codec) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  d->codec = avcodec_alloc_context3(codec);
  if (!d->codec) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  if (avcodec_parameters_to_context(d->codec, st->codecpar) < 0) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  if (avcodec_open2(d->codec, codec, NULL) < 0) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  d->frame = av_frame_alloc();
  d->pkt = av_packet_alloc();
  if (!d->frame || !d->pkt) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  /* swresample：任意輸入格式 → 交錯 f32、目標取樣率/聲道數（0 = 原生） */
  d->targetRate = (targetRate > 0) ? (int)targetRate : st->codecpar->sample_rate;
  d->targetCh = (targetCh > 0) ? (int)targetCh : st->codecpar->ch_layout.nb_channels;
  AVChannelLayout outLayout;
  av_channel_layout_default(&outLayout, d->targetCh);
  int rc = swr_alloc_set_opts2(&d->swr, &outLayout, AV_SAMPLE_FMT_FLT, d->targetRate,
                               &st->codecpar->ch_layout, (enum AVSampleFormat)st->codecpar->format,
                               st->codecpar->sample_rate, 0, NULL);
  if (rc < 0 || swr_init(d->swr) < 0) { adec_free(d); return lean_io_result_mk_ok(lean_box_uint64(0)); }
  return lean_io_result_mk_ok(lean_box_uint64((uint64_t)(uintptr_t)d));
}

/* 把目前 d->frame 轉成交錯 f32 並附加到 d->out 尾端；回傳附加的每聲道樣本數。 */
static int adec_convert(AudioDec* d) {
  int maxOut = swr_get_out_samples(d->swr, d->frame->nb_samples);
  if (maxOut <= 0) return 0;
  int64_t needed = (d->totalSamples + maxOut) * d->targetCh * 4;
  if (d->outCap < needed) {
    uint8_t* p = (uint8_t*)realloc(d->out, needed);
    if (!p) return -1;
    d->out = p;
    d->outCap = (int)needed;
  }
  uint8_t* dst[1] = { d->out + d->totalSamples * d->targetCh * 4 };
  int n = swr_convert(d->swr, dst, maxOut, (const uint8_t**)d->frame->extended_data, d->frame->nb_samples);
  if (n < 0) return -1;
  if (n > 0) d->totalSamples += n;
  return n;
}

/* 讀取全部音訊：回傳交錯 f32 LE ByteArray（EOF 或錯誤時回傳目前累積內容）。 */
LEAN_EXPORT lean_obj_res leanai_ffmpeg_audio_read_all(uint64_t h, lean_obj_arg w) {
  (void)w;
  AudioDec* d = (AudioDec*)(uintptr_t)h;
  if (!d) return lean_io_result_mk_ok(lean_alloc_sarray(1, 0, 0));
  int rc;
  while (1) {
    rc = avcodec_receive_frame(d->codec, d->frame);
    if (rc == 0) {
      int n = adec_convert(d);
      if (n < 0) break;
      continue;
    }
    if (rc == AVERROR_EOF) break;
    if (rc != AVERROR(EAGAIN)) break;
    /* 需要更多輸入 */
    int got = 0;
    while (1) {
      rc = av_read_frame(d->fmt, d->pkt);
      if (rc < 0) {
        avcodec_send_packet(d->codec, NULL);   /* 沖刷 */
        got = 1;
        break;
      }
      if (d->pkt->stream_index == d->aidx) {
        avcodec_send_packet(d->codec, d->pkt);
        av_packet_unref(d->pkt);
        got = 1;
        break;
      }
      av_packet_unref(d->pkt);
    }
    (void)got;
  }
  /* 沖刷 swr 的殘留樣本 */
  int flushN = swr_get_out_samples(d->swr, 0);
  if (flushN > 0) {
    if (d->outCap < (d->totalSamples + flushN) * d->targetCh * 4) {
      uint8_t* p = (uint8_t*)realloc(d->out, (d->totalSamples + flushN) * d->targetCh * 4);
      if (p) { d->out = p; d->outCap = (d->totalSamples + flushN) * d->targetCh * 4; }
    }
    uint8_t* dst[1] = { d->out + d->totalSamples * d->targetCh * 4 };
    int n = swr_convert(d->swr, dst, flushN, NULL, 0);
    if (n > 0) d->totalSamples += n;
  }
  d->eof = 1;
  int bytes = (int)(d->totalSamples * d->targetCh * 4);
  lean_object* out = lean_alloc_sarray(1, bytes, bytes);
  if (bytes > 0) memcpy(lean_sarray_cptr(out), d->out, bytes);
  return lean_io_result_mk_ok(out);
}

/* 音訊資訊：16 bytes = [sampleRate u32][channels u32][totalSamples u64]。 */
LEAN_EXPORT lean_obj_res leanai_ffmpeg_audio_meta(uint64_t h, lean_obj_arg w) {
  (void)w;
  AudioDec* d = (AudioDec*)(uintptr_t)h;
  if (!d) return lean_io_result_mk_ok(lean_alloc_sarray(1, 0, 0));
  lean_object* out = lean_alloc_sarray(1, 16, 16);
  uint8_t* p = (uint8_t*)lean_sarray_cptr(out);
  uint32_t rate = (uint32_t)d->targetRate;
  uint32_t ch = (uint32_t)d->targetCh;
  uint64_t n = (uint64_t)d->totalSamples;
  memcpy(p, &rate, 4);
  memcpy(p + 4, &ch, 4);
  memcpy(p + 8, &n, 8);
  return lean_io_result_mk_ok(out);
}

LEAN_EXPORT lean_obj_res leanai_ffmpeg_audio_close(uint64_t h, lean_obj_arg w) {
  (void)w;
  AudioDec* d = (AudioDec*)(uintptr_t)h;
  if (d) adec_free(d);
  return lean_io_result_mk_ok(lean_box_uint32(0));
}
