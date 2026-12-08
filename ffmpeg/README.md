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

## Building (FFI phases)

`sh ffmpeg/build.sh` compiles the C shim against libav (pkg-config).

