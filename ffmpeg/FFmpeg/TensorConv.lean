import FFmpeg.Frame
import IR

/-! # FFmpeg.TensorConv：畫格 ↔ IR.Tensor（第三階段：張量互通）

畫格直接轉成 ir 的連續 f32 張量，可餵 `irnn/` 推論與 MPS GPU。
RGB 為 [H,W,3]（0~1）、灰階為 [H,W]，扁平版為 [1,N]。 -/

namespace FFmpeg

/-- RGBA 畫格 → [H,W,3] f32（0~1）。 -/
def Frame.toTensorRGB (f : Frame) : Except String IR.Tensor := do
  unless f.data.size == f.width * f.height * 4 do
    throw s!"toTensorRGB：資料大小不符（{f.data.size} vs {f.width}×{f.height}×4）"
  let n := f.width * f.height
  let data : Array Float := Id.run do
    let mut out : Array Float := Array.replicate (n * 3) 0
    for i in [0:n] do
      for k in [0:3] do
        out := out.set! (i * 3 + k) (Float.ofNat (f.data.get! (i * 4 + k)).toNat / 255.0)
    return out
  return { shape := #[f.height, f.width, 3], data }

/-- GRAY8 畫格 → [H,W] f32（0~1）。 -/
def Frame.toTensorGray (f : Frame) : Except String IR.Tensor := do
  unless f.data.size == f.width * f.height do
    throw s!"toTensorGray：資料大小不符（{f.data.size} vs {f.width}×{f.height}）"
  let data := (Array.range f.data.size).map fun i =>
    Float.ofNat (f.data.get! i).toNat / 255.0
  return { shape := #[f.height, f.width], data }

/-- 畫格 → [1,N] 扁平向量（灰階為 N、RGB 為 3N；0~1），供 MLP 輸入。 -/
def Frame.toFlatTensor (f : Frame) : Except String IR.Tensor := do
  if f.data.size == f.width * f.height then
    let t ← Frame.toTensorGray f
    return { t with shape := #[1, t.data.size] }
  else
    let t ← Frame.toTensorRGB f
    return { t with shape := #[1, t.data.size] }

/-- 畫格序列 → [T,H,W,C] 4D 張量（所有畫格需同尺寸與同格式）。 -/
def framesToTensor (fs : Array Frame) : Except String IR.Tensor := do
  if fs.isEmpty then
    throw "framesToTensor：空序列"
  let f0 := fs.getD 0 default
  let gray := f0.data.size == f0.width * f0.height
  let c := if gray then 1 else 3
  let hw := f0.width * f0.height
  unless fs.all (fun f => f.width == f0.width && f.height == f0.height
    && f.data.size == hw * (if gray then 1 else 4)) do
    throw "framesToTensor：畫格尺寸或格式不一致"
  let data : Array Float := Id.run do
    let mut out : Array Float := Array.replicate (fs.size * hw * c) 0
    for (f, ti) in fs.zipIdx do
      if gray then
        for i in [0:hw] do
          out := out.set! (ti * hw * c + i) (Float.ofNat (f.data.get! i).toNat / 255.0)
      else
        for i in [0:hw] do
          for k in [0:3] do
            out := out.set! (ti * hw * c + i * 3 + k)
              (Float.ofNat (f.data.get! (i * 4 + k)).toNat / 255.0)
    return out
  return { shape := #[fs.size, f0.height, f0.width, c], data }

end FFmpeg
