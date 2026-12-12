# ffmpeg: Media Processing via FFmpeg (CLI + libav FFI)

[English](README.md) | [繁體中文](README.tw.md)

Audio/video processing for `leanai`, powered by [FFmpeg](https://ffmpeg.org/) —
probe media, cut/convert, extract frames to tensors, decode audio to PCM,
apply filters, encode video. The analogue of
`ffmpeg-python` + `PyAV` + `moviepy`.

## Scope

This package is a **Lean wrapper around FFmpeg/libav**, not a complete FFmpeg binding.

- **Covered now (phases 1–5):** probing, cut/convert/gif/thumbnail via the `ffmpeg` CLI;
  in-memory frame decoding (RGBA/gray, seek, scaling) via libav; audio decoding to f32 PCM
  with resampling; STFT spectrograms (pure Lean FFT); frame → `IR.Tensor` conversion;
  encoding RGBA frames to mp4 (libx264); single-pass libavfilter graphs; concat/fade/speed/text;
  per-frame processing with `Movie.mapFrames` (pull/push, pure Lean); subtitle burn-in (needs libass).
- **Not yet implemented:** audio muxing into encoded video (frame-processing and encoding output are video-only).
- **Verification gap:** the local FFmpeg build has neither `drawtext` nor `subtitles` (no freetype/libass),
  so `overlayText` and `burnSubtitles` return a descriptive error here and their output is untested.
- **Not a goal:** hardware acceleration (VideoToolbox / NVDEC / NVENC; decided against after
  benchmarking), and exposing every FFmpeg filter, codec, or container option. Anything outside
  the list above is reachable only by passing a raw filter description or CLI arguments.
- **Requires** FFmpeg installed at runtime (CLI and/or shared libav libraries); the core
  `leanai` packages do not depend on it.

Roadmap: [`doc/roadmap.md`](doc/roadmap.md).

## Quick Start

Requires ffmpeg on PATH (macOS `brew install ffmpeg`, Ubuntu `apt install ffmpeg`);
or set `LEANAI_FFMPEG` to the directory holding `ffmpeg`/`ffprobe`.

```bash
lake build ffmpegtest && ./.lake/build/bin/ffmpegtest
```

## API (Phase 1: CLI)

```lean
import FFmpeg
open FFmpeg

def main : IO Unit := do
  -- 探測（回傳 IO (Except String MediaInfo)，要處理錯誤分支）
  match ← probe "cat.mp4" with
  | .error e => IO.eprintln e
  | .ok m =>
    match m.videoStream with
    | some v => IO.println s!"{v.width}x{v.height} @{parseRatio v.rFrameRate} fps"
    | none => pure ()

  -- 剪輯（moviepy 風格；皆回傳 IO (Except String Unit)）
  let _ ← Movie.cut "in.mp4" "out.mp4" 10 5          -- 精準剪輯（重編碼）
  let _ ← Movie.cutCopy "in.mp4" "out2.mp4" 10 5     -- 快速剪輯（串流複製）
  let _ ← Movie.extractAudio "in.mp4" "out.wav"
  let _ ← Movie.thumbnail "in.mp4" "frame.png" 3.5
  let _ ← Movie.gif "in.mp4" "out.gif" 0 2 12
  let _ ← Movie.scaleVideo "in.mp4" "small.mp4" 640 360
  let _ ← Movie.stripAudio "in.mp4" "silent.mp4"
```

All operations return `IO (Except String Unit)`; tools missing → descriptive error
with install instructions.

## API (Phases 2–3: libav FFI + tensors)

Build the C shim first (`sh util/ffmpeg/build.sh`), then link executables with `ffmpegLinkArgs`.

```lean
import FFmpeg
open FFmpeg

-- 逐畫格解碼（swscale 縮放 / 灰階）
let h ← Frame.openVideo "cat.mp4"
let some f ← Frame.next h .rgba 224 224 | pure ()
let some g ← Frame.next h .gray8 0 0 | pure ()

-- 抽幀序列：startSec、count、fps、gray、目標尺寸
let fs ← Frame.readFrames "cat.mp4" 0.0 30 15 true 32 32

-- 畫格 → IR.Tensor（可餵 irnn / MPS GPU）
let t ← Frame.toTensorRGB f          -- [H,W,3]，f32 0~1
let v ← Frame.toFlatTensor g         -- [1, N]
let batch ← framesToTensor fs        -- [T,H,W,C]
```

`lake exe videomlp`：影片 → 12 幀（32×32 灰階）→ IR.Tensor → irnn MLP 推論。

## API (Phase 4: audio)

```lean
import FFmpeg
open FFmpeg

-- 解碼為交錯 f32 PCM（swresample 重採樣；0 = 原生取樣率/聲道數）
match ← readAudio "song.mp3" 44100 1 with
| .ok a =>
  IO.println s!"{a.sampleRate}Hz × {a.channels}ch，{a.duration}s，RMS {a.rms}"
  let mono := a.mono                     -- 單聲道化（平均）
  match stft mono 1024 512 with          -- STFT 幅度譜 → IR.Tensor [T, 512]
  | .ok spec => pure ()                  -- 可畫成 rplot 熱圖或餵模型
  | .error e => pure ()
| .error e => pure ()
```

## API (Phase 5: encode / filters / Movie v2)

```lean
import FFmpeg
open FFmpeg

-- RGBA 畫格序列 → mp4（libx264，yuv420p）
let frames : Array ByteArray := ...      -- 每格 w·h·4 bytes
let _ ← Encode.framesToVideo "out.mp4" 640 360 30 frames

-- 逐格寫入（大量畫格時避免整批放進記憶體）
let .ok h ← Encode.openVideo "out.mp4" 640 360 30 | pure ()
let _ ← Encode.writeFrame h rgba
let _ ← Encode.close h

-- libavfilter 濾鏡圖（一次套多個；輸出不含音訊）
let _ ← Filter.apply "in.mp4" "scale=640:360,fade=t=in:st=0:d=1" "out.mp4"

-- Movie v2
let _ ← Movie.concat #[("a.mp4", 0, 5), ("b.mp4", 0, 5)] "out.mp4"
let _ ← Movie.fade "in.mp4" "out.mp4" 1.0 1.0     -- 首尾淡入淡出（音訊保留）
let _ ← Movie.speed "in.mp4" "fast.mp4" 2.0      -- 2 倍速（音訊 atempo）
let _ ← Movie.overlayText "in.mp4" "out.mp4" "hello" 32
```

Known limits: `Encode` writes video only (no audio track); `Filter.apply` and
`Movie.concat`/`fade`/`overlayText` drop or copy audio as noted in each function's doc.

## API (Phase 7: Movie v3)

```lean
import FFmpeg
open FFmpeg

-- Per-frame processing: each decoded RGBA frame goes through your Lean function.
-- The function must return an RGBA buffer of the same size (w·h·4 bytes).
let _ ← Movie.mapFrames "in.mp4" "out.mp4" fun fr => do
  pure (ByteArray.mk (fr.data.data.map fun b => 255 - b))   -- invert colors

-- Subtitle burn-in (requires an ffmpeg built with libass)
let _ ← Movie.burnSubtitles "in.mp4" "subs.srt" "out.mp4"

-- Check whether a filter is compiled into the local ffmpeg
let ok ← Movie.hasFilter "subtitles"
```

Frame processing is a pull/push loop (`Frame.next` → your function → `Encode.writeFrame`),
so no C code ever calls back into Lean. Output frame rate is the source rate rounded to an integer.
