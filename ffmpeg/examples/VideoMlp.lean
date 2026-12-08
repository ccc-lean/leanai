import FFmpeg
import IRNN

/-! # 影片 → 畫格 → 張量 → MLP 推論（第三階段示範）

生成 lavfi 測試影片、以 libav 抽 12 幀（32×32 灰階）、轉成 IR.Tensor、
用 irnn 的 MLP（隨機權重）逐幀推論。

用法：`lake exe videomlp` -/

open FFmpeg IRNN IR

def main : IO Unit := do
  let hasFfmpeg ← Cli.ffmpegAvailable
  unless hasFfmpeg do
    throw (IO.userError "需要 ffmpeg（brew install ffmpeg / apt install ffmpeg）")

  -- 1) 生成測試影片：2 秒 64x64 10fps
  let tv := "/tmp/leanai_ff_videomlp.mp4"
  match ← Cli.run "ffmpeg" #["-y", "-hide_banner",
      "-f", "lavfi", "-i", "testsrc2=size=64x64:rate=10:duration=2",
      "-c:v", "libx264", "-pix_fmt", "yuv420p", tv] with
  | .ok _ => pure ()
  | .error e => throw (IO.userError e)

  -- 2) 抽 12 幀，縮放 32x32 灰階
  let frames ←
    match ← Frame.readFrames tv 0.0 12 6 true 32 32 with
    | .ok fs => pure fs
    | .error e => throw (IO.userError e)
  IO.println s!"抽得 {frames.size} 幀（32×32 灰階）"

  -- 3) 模型：1024 → 16 → 3（隨機權重，僅示範管線）
  let l1 ← Linear.create 1024 16 1
  let l2 ← Linear.create 16 3 2
  let ls := #[l1, l2]

  -- 4) 逐幀推論
  for f in frames do
    let t ←
      match Frame.toFlatTensor f with
      | .ok t => pure t
      | .error e => throw (IO.userError e)
    match ← runTape (do
      let x ← inputV t
      let a ← Linear.forward l1 x
      let a ← tanhV a
      Linear.forward l2 a) with
    | .error e => throw (IO.userError e)
    | .ok (out, _) =>
      let vals := (out.value.data.map (fun v => (Float.round (v * 1000) / 1000))).toList
      IO.println s!"frame {f.index}  pts={f.ptsMs}ms  →  {vals}"
  IO.println "（權重為隨機初始化，重點是 影片→幀→張量→MLP 的管線全程在 Lean 內運作）"
