# ffmpeg：影音處理（FFmpeg CLI + libav FFI）

[English](README.md) | [繁體中文](README.tw.md)

leanai 的影音處理套件，底層用 [FFmpeg](https://ffmpeg.org/)——探測媒體、剪輯轉檔、
抽畫格成張量、解碼音訊成 PCM、套濾鏡、編碼影片、硬體加速。
定位類比 `ffmpeg-python` + `PyAV` + `moviepy`。

藍圖：[`doc/roadmap.md`](doc/roadmap.md)。

## 快速開始

需要 PATH 上有 ffmpeg（macOS `brew install ffmpeg`、Ubuntu `apt install ffmpeg`）；
或設 `LEANAI_FFMPEG` 指向 ffmpeg/ffprobe 所在目錄。

```bash
lake build ffmpegtest && ./.lake/build/bin/ffmpegtest
```

## API（第一階段：CLI）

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

所有操作回傳 `IO (Except String Unit)`；找不到工具時回傳含安裝指引的錯誤。

## 建置（FFI 階段）

`sh ffmpeg/build.sh` 以 pkg-config 對 libav 編譯 C shim。

