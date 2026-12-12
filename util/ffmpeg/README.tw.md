# ffmpeg：影音處理（FFmpeg CLI + libav FFI）

[English](README.md) | [繁體中文](README.tw.md)

leanai 的影音處理套件，底層用 [FFmpeg](https://ffmpeg.org/)——探測媒體、剪輯轉檔、
抽畫格成張量、解碼音訊成 PCM、套濾鏡、編碼影片。
定位類比 `ffmpeg-python` + `PyAV` + `moviepy`。

## 範圍

本套件是 **FFmpeg/libav 的 Lean 包裝**，不是 FFmpeg 的完整綁定。

- **目前已涵蓋（第一至第五階段）：** 透過 `ffmpeg` CLI 做探測、剪輯、轉檔、gif、縮圖；
  透過 libav 做記憶體內的畫格解碼（RGBA/灰階、seek、縮放）；音訊解碼成 f32 PCM 並可重採樣；
  STFT 譜圖（純 Lean FFT）；畫格 → `IR.Tensor` 轉換；RGBA 畫格編碼成 mp4（libx264）；
  單次 libavfilter 濾鏡圖；concat／fade／speed／文字疊加；
  以 `Movie.mapFrames` 逐畫格處理（純 Lean 的 pull/push）；字幕燒錄（需要 libass）。
- **尚未實作：** 編碼影片的音軌混入（逐畫格處理與編碼的輸出都只含視訊）。
- **驗證缺口：** 本機 FFmpeg 未編入 `drawtext` 與 `subtitles`（沒有 freetype／libass），
  因此 `overlayText` 與 `burnSubtitles` 在這裡會回傳明確錯誤，輸出未經測試。
- **不在目標內：** 硬體加速（VideoToolbox／NVDEC／NVENC；經實測後決定不做），以及包裝 FFmpeg 的所有濾鏡、編解碼器或容器選項。超出上述範圍的功能，
  只能透過自行傳入的濾鏡描述或 CLI 參數使用。
- **執行期需要** 已安裝 FFmpeg（CLI 及／或 libav 共享函式庫）；leanai 的核心套件不依賴它。

藍圖：[`doc/roadmap.md`](doc/roadmap.md)。

## 快速開始

需要 PATH 上有 ffmpeg（macOS `brew install ffmpeg`、Ubuntu `apt install ffmpeg`）；
或設 `LEANAI_FFMPEG` 指向 util/ffmpeg/ffprobe 所在目錄。

```bash
lake build ffmpegtest && ./.lake/build/bin/ffmpegtest
```

## API（第一階段：CLI）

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

所有操作回傳 `IO (Except String Unit)`；找不到工具時回傳含安裝指引的錯誤。

## API（第二、三階段：libav FFI + 張量）

先建置 C shim（`sh util/ffmpeg/build.sh`），執行檔以 `ffmpegLinkArgs` 連結。

```lean
import FFmpeg
open FFmpeg

-- 逐畫格解碼（swscale 縮放 / 灰階）
let h ← Frame.openVideo "cat.mp4"
let some f ← Frame.next h .rgba 224 224 | pure ()
let some g ← Frame.next h .gray8 0 0 | pure ()

-- 抽幀序列：起始秒、數量、fps、灰階、目標尺寸
let fs ← Frame.readFrames "cat.mp4" 0.0 30 15 true 32 32

-- 畫格 → IR.Tensor（可餵 irnn / MPS GPU）
let t ← Frame.toTensorRGB f          -- [H,W,3]，f32 0~1
let v ← Frame.toFlatTensor g         -- [1, N]
let batch ← framesToTensor fs        -- [T,H,W,C]
```

`lake exe videomlp`：影片 → 12 幀（32×32 灰階）→ IR.Tensor → irnn MLP 推論。

## API（第四階段：音訊）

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

## API（第五階段：編碼／濾鏡／Movie v2）

```lean
import FFmpeg
open FFmpeg

-- RGBA 畫格序列 → mp4（libx264，yuv420p）
let frames : Array ByteArray := ...      -- 每格 w·h·4 bytes
let _ ← Encode.framesToVideo "out.mp4" 640 360 30 frames

-- 逐格寫入（畫格很多時不必整批放進記憶體）
let .ok h ← Encode.openVideo "out.mp4" 640 360 30 | pure ()
let _ ← Encode.writeFrame h rgba
let _ ← Encode.close h

-- libavfilter 濾鏡圖（一次套多個；輸出不含音訊）
let _ ← Filter.apply "in.mp4" "scale=640:360,fade=t=in:st=0:d=1" "out.mp4"

-- Movie v2
let _ ← Movie.concat #[("a.mp4", 0, 5), ("b.mp4", 0, 5)] "out.mp4"
let _ ← Movie.fade "in.mp4" "out.mp4" 1.0 1.0     -- 首尾淡入淡出（保留音訊）
let _ ← Movie.speed "in.mp4" "fast.mp4" 2.0      -- 2 倍速（音訊以 atempo 變速）
let _ ← Movie.overlayText "in.mp4" "out.mp4" "hello" 32
```

已知限制：`Encode` 只寫視訊、不含音軌；`Filter.apply`、`Movie.concat`／`fade`／`overlayText`
對音訊的處理（丟棄或複製）以各函式的文件註解為準。

## API（第七階段：Movie v3）

```lean
import FFmpeg
open FFmpeg

-- 逐畫格處理：每格解碼後的 RGBA 交給 Lean 函式；回傳的 RGBA 必須與輸入同尺寸（w·h·4 bytes）
let _ ← Movie.mapFrames "in.mp4" "out.mp4" fun fr => do
  pure (ByteArray.mk (fr.data.data.map fun b => 255 - b))   -- 反相

-- 字幕燒錄（需要含 libass 的 ffmpeg）
let _ ← Movie.burnSubtitles "in.mp4" "subs.srt" "out.mp4"

-- 檢查本機 ffmpeg 是否編入某濾鏡
let ok ← Movie.hasFilter "subtitles"
```

逐畫格處理是 pull/push 迴圈（`Frame.next` → 你的函式 → `Encode.writeFrame`），
C 端從不呼叫回 Lean。輸出幀率為來源幀率四捨五入後的整數。
