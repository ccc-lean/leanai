import IRNN.Autograd

/-! # IRNN 層與損失函數

- `Linear`：全連接層（權重存於 `IO.Ref`，訓練時 optimizer 直接更新）
- `mlpV`：多層前饋網路
- `mse`：均方誤差損失 -/

namespace IRNN
open IR

/-- 全連接層：`y = x @ W + b`（W: [inDim, outDim]、b: [1, outDim] 廣播）。 -/
structure Linear where
  inDim : Nat
  outDim : Nat
  wRef : IO.Ref Tensor
  bRef : IO.Ref Tensor
  wId : IO.Ref Nat
  bId : IO.Ref Nat

/-- 建立層（Glorot 均勻初始化）。 -/
def Linear.create (inDim outDim : Nat) (seed : UInt64) : IO Linear := do
  let limit := Float.sqrt (6.0 / Float.ofNat (inDim + outDim))
  let wR ← IO.mkRef (randTensor #[inDim, outDim] limit seed)
  let bR ← IO.mkRef (Tensor.zeros #[1, outDim])
  let wI ← IO.mkRef 0
  let bI ← IO.mkRef 0
  return { inDim := inDim, outDim := outDim, wRef := wR, bRef := bR, wId := wI, bId := bI }

/-- 以給定權重建層（測試／載入用）。 -/
def Linear.ofTensors (w b : Tensor) : IO Linear := do
  let wR ← IO.mkRef w
  let bR ← IO.mkRef b
  let wI ← IO.mkRef 0
  let bI ← IO.mkRef 0
  return { inDim := w.shape.getD 0 0, outDim := w.shape.getD 1 0,
           wRef := wR, bRef := bR, wId := wI, bId := bI }

/-- 前向：把當前權重推入 tape，計算 `x @ W + b`。 -/
def Linear.forward (l : Linear) (x : Var) : M Var := do
  let w ← paramV (← l.wRef.get)
  l.wId.set w.id
  let b ← paramV (← l.bRef.get)
  l.bId.set b.id
  let z ← matmulV x w
  addV z b

/-- 多層前饋網路：最後一層不加激活。 -/
def mlpV (ls : Array Linear) (x : Var) (hiddenAct : Var → M Var) : M Var := do
  let mut v := x
  let n := ls.size
  let mut i := 0
  for l in ls do
    v ← Linear.forward l v
    i := i + 1
    if i < n then
      v ← hiddenAct v
  return v

/-- 均方誤差：`mean((pred - target)²)`，結果為 [1] 純量。 -/
def mse (pred target : Var) : M Var := do
  let d ← subV pred target
  let sq ← mulV d d
  let s ← sumV sq
  scaleV s (1.0 / Float.ofNat pred.value.data.size)

end IRNN
