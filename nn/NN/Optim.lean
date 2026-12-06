import NN.Functional
import NN.Layers

namespace NN
open Tensor

/-- SGD 更新（含 L2 weight decay）：p ← p − lr · (g + wd · p)；
    `wd = 0` 時即一般 SGD。 -/
def sgdUpdateWd (lr wd : Float) (params grads : List (NDArray Float)) :
    Except String (List (NDArray Float)) :=
  match params, grads with
  | p :: ps, g :: gs => do
    let g' ← NDArray.zipWith (fun (a b : Float) => a + wd * b) g p
    let p' ← NDArray.zipWith (fun (a b : Float) => a - lr * b) p g'
    let rest ← sgdUpdateWd lr wd ps gs
    pure (p' :: rest)
  | _, _ => pure []

/-- SGD 更新：p ← p - lr · g。 -/
def sgdUpdate (lr : Float) (params grads : List (NDArray Float)) :
    Except String (List (NDArray Float)) :=
  sgdUpdateWd lr 0 params grads

/-- 以 MSE 為損失的前向圖。 -/
def mseGraph (model : Sequential) (x y : NDArray Float) : M Var := do
  let xv ← input x
  let yv ← input y
  let pred ← model.forward xv
  mseLoss pred yv

/-- 單步訓練：建圖 → 反向傳播 → SGD 更新。回傳新模型與損失值。 -/
def trainStep (model : Sequential) (lr : Float) (x y : NDArray Float) :
    Except String (Sequential × Float) := do
  let (loss, tape) ← (mseGraph model x y).run #[]
  let grads ← backward tape loss
  let ps' ← sgdUpdate lr model.params (paramGrads tape grads)
  pure (model.setParams ps', loss.value.data.getD 0 0)

/-- 推論（不建立梯度）。 -/
def predict (m : Sequential) (x : NDArray Float) : Except String (NDArray Float) := do
  let act : M Var := do
    let xv ← input x
    m.forward xv
  let (v, _) ← act.run #[]
  pure v.value

/-- 訓練 `steps` 步，回傳最終模型與最後一步的損失。 -/
def fit (model : Sequential) (lr : Float) (x y : NDArray Float) (steps : Nat) :
    Except String (Sequential × Float) := do
  let mut m := model
  let mut last : Float := 0
  for _ in [0:steps] do
    let (m', l) ← trainStep m lr x y
    m := m'
    last := l
  pure (m, last)

/-! ## Minibatch 訓練 -/

/-- `fitMiniBatch` 的結果：最終模型、每個 epoch 的平均 loss 歷史與最後 loss。 -/
structure FitResult where
  model : Sequential
  losses : Array Float   -- 每個 epoch 所有批的平均 loss
  lastLoss : Float

/-- 以 `Tensor.Random.randPerm` 洗牌 0..n-1 後切成大小 ≤ `batchSize` 的索引批
（對應 `DataLoader(shuffle=True)` 的切批；同 `rng` 狀態可重現）。 -/
def splitBatches (n batchSize : Nat) (rng : Lib.Rng) : Array (Array Nat) × Lib.Rng :=
  let (perm, r') := randPerm n rng
  let batches : Array (Array Nat) := Id.run do
    if batchSize == 0 || n == 0 then
      return #[perm]
    let mut out : Array (Array Nat) := #[]
    let mut start := 0
    while start < n do
      let stop := min n (start + batchSize)
      out := out.push (perm.extract start stop)
      start := stop
    return out
  (batches, r')

/-- 依樣本索引取出二維陣列的列，組成 [idxs.size, cols] 的批。 -/
def rowsByIdx (x : NDArray Float) (idxs : Array Nat) : Except String (NDArray Float) := do
  unless x.ndim == 2 do throw "rowsByIdx: 只支援二維陣列"
  let c := x.shape[1]!
  unless idxs.all (fun i => i < x.shape[0]!) do
    throw "rowsByIdx: 索引超出範圍"
  return { shape := #[idxs.size, c],
           data := (Array.range (idxs.size * c)).map fun k =>
             x.data[idxs[k / c]! * c + k % c]! }

/-- 單一批次的 SGD 訓練：以索引批切出 [B, ·] 的 x/y → 建圖 → 反向 → 更新。
    `idxs` 為空時不改變模型、loss 回傳 0。 -/
def trainStepBatch (model : Sequential) (lr : Float) (x y : NDArray Float)
    (idxs : Array Nat) : Except String (Sequential × Float) := do
  if idxs.isEmpty then return (model, 0)
  let xb ← rowsByIdx x idxs
  let yb ← rowsByIdx y idxs
  trainStep model lr xb yb

/-- Minibatch 訓練：每個 epoch 以 `randPerm` 洗牌切批、逐批 SGD 更新，
    回報該 epoch 的平均 loss（對應 PyTorch 的 epoch 迴圈；同 `seed` 可重現）。 -/
def fitMiniBatch (model : Sequential) (lr : Float) (x y : NDArray Float)
    (batchSize epochs : Nat) (seed : Nat := 0) : Except String FitResult := do
  unless x.ndim == 2 && y.ndim == 2 do
    throw "fitMiniBatch: x 與 y 必須是二維陣列 [N, ·]"
  unless x.shape[0]! == y.shape[0]! do
    throw s!"fitMiniBatch: x 與 y 列數不符（{x.shape[0]!} 與 {y.shape[0]!}）"
  unless batchSize ≥ 1 do throw "fitMiniBatch: batchSize 必須 ≥ 1"
  let mut m := model
  let mut rng := Lib.Rng.setSeed (UInt64.ofNat seed)
  let mut hist : Array Float := #[]
  for _ in [0:epochs] do
    let (batches, r') := splitBatches x.shape[0]! batchSize rng
    rng := r'
    let mut tot : Float := 0
    for idxs in batches do
      let (m', l) ← trainStepBatch m lr x y idxs
      m := m'
      tot := tot + l
    hist := hist.push (tot / batches.size.toFloat)
  return { model := m, losses := hist, lastLoss := hist.getD (hist.size - 1) 0 }

/-! ## 學習率排程 -/

/-- 簡單的階梯學習率排程（StepLR）：第 `step` 步（從 1 起算）的學習率為
    `baseLR · gamma^(step / stepSize)`；`stepSize = 0` 時不衰減。 -/
def stepLR (baseLR : Float) (stepSize : Nat) (gamma : Float) (step : Nat) : Float :=
  if stepSize == 0 then baseLR
  else baseLR * Float.pow gamma ((step / stepSize).toFloat)

end NN
