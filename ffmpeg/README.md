# ffmpeg: Media Processing via FFmpeg (CLI + libav FFI)

[English](README.md) | [繁體中文](README.tw.md)

Audio/video processing for `leanai`, powered by [FFmpeg](https://ffmpeg.org/) —
probe media, cut/convert, extract frames to tensors, decode audio to PCM,
apply filters, encode video, with hardware acceleration. The analogue of
`ffmpeg-python` + `PyAV` + `moviepy`.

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

-- 探測
let m ← probe "cat.mp4"          -- MediaInfo：時長、串流、編碼、幀率、解析度
match m.videoStream with
| some v => IO.println s!"{v.width}x{v.height} @{parseRatio v.rFrameRate} fps"
| none => pure ()

-- 剪輯（moviepy 風格）
Movie.cut "in.mp4" "out.mp4" 10 5          -- 精準剪輯（重編碼）
Movie.cutCopy "in.mp4" "out2.mp4" 10 5     -- 快速剪輯（串流複製）
Movie.extractAudio "in.mp4" "out.wav"
Movie.thumbnail "in.mp4" "frame.png" 3.5
Movie.gif "in.mp4" "out.gif" 0 2 12
Movie.scaleVideo "in.mp4" "small.mp4" 640 360
Movie.stripAudio "in.mp4" "silent.mp4"
```

All operations return `IO (Except String Unit)`; tools missing → descriptive error
with install instructions.

## API (Phases 2–3: libav FFI + tensors)

Build the C shim first (`sh ffmpeg/build.sh`), then link executables with `ffmpegLinkArgs`.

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

