import IRNN.Func
import IRNN.Optim

/-! # IRNN 順序容器與訓練迴圈（對應 `NN.Layers` + `NN.Optim`）

`Layer`/`Sequential`、SGD（含 weight decay）、dropout、`fit`/`fitMiniBatch`、
學習率排程。與 `nn/` 相同的介面，但前向運算走 JIT/GPU 加速。 -/

namespace IRNN
open IR

/-- 網路層。`linear w b` 的權重形狀為 [in, out]，偏置為 [out]。 -/
inductive Layer where
  | linear (w b : Tensor)
  | relu
  | sigmoid
  | tanh
  deriving Inhabited

/-- 順序容器，類似 `torch.nn.Sequential`。 -/
structure Sequential where
  layers : List Layer
  deriving Inhabited

/-- 線性層，權重以 Xavier 均勻初始化（xorshift，相同 `seed` 必得相同初始權重）。 -/
def linearLayer (inF outF seed : Nat) : Layer :=
  let bound := Float.sqrt (6.0 / Float.ofNat (inF + outF))
  let (w, _) := uniform #[inF, outF] (-bound) bound (UInt64.ofNat seed ||| 1)
  let b : Tensor := Tensor.zeros #[outF]
  .linear w b

/-! ### Dropout -/

/-- 產生 inverted dropout 遮罩：以保留機率 `1 − pDrop` 取 1，保留值再乘上
    `1/(1 − pDrop)`（期望值不變）；`pDrop = 0` 時全為 1（恆等）。 -/
def dropoutMask (shape : Shape) (pDrop : Float) (rng : UInt64) :
    Tensor × UInt64 :=
  let pKeep := 1.0 - pDrop
  let (m, r') := bernoulliMask shape pKeep rng
  ({ m with data := m.data.map fun v => if v == 0 then 0 else v / pKeep }, r')

/-- 對 `a` 施加 dropout：遮罩以常數 `input` 進計算圖，前向為 `a · mask`，
    反向經 `mul` 的梯度規則自動正確。推論時傳全 1 遮罩即為恆等。 -/
def dropoutVar (a : Var) (mask : Tensor) : M Var := do
  let mv ← inputV mask
  mulV a mv

/-- 依序套用各層的前向計算，參數節點在此建立。 -/
def forwardLayers : List Layer → Var → M Var
  | [], x => pure x
  | .linear w b :: rest, x => do
    let wv ← paramV w
    let bv ← paramV b
    let y ← matmulV x wv
    let z ← addV y bv
    forwardLayers rest z
  | .relu :: rest, x => do
    let y ← reluV x
    forwardLayers rest y
  | .sigmoid :: rest, x => do
    let y ← sigmoidV x
    forwardLayers rest y
  | .tanh :: rest, x => do
    let y ← tanhV x
    forwardLayers rest y

/-- 取出所有參數（順序與建圖時一致）。 -/
def layerParams : List Layer → List Tensor
  | [] => []
  | .linear w b :: rest => w :: b :: layerParams rest
  | _ :: rest => layerParams rest

/-- 依序以新參數取代舊參數，回傳新層列表與剩餘參數。 -/
def setLayerParams : List Layer → List Tensor → List Layer × List Tensor
  | [], ps => ([], ps)
  | .linear _ _ :: rest, w :: b :: ps =>
    let (rest', ps') := setLayerParams rest ps
    (.linear w b :: rest', ps')
  | l :: rest, ps =>
    let (rest', ps') := setLayerParams rest ps
    (l :: rest', ps')

namespace Sequential

def forward (m : Sequential) (x : Var) : M Var := forwardLayers m.layers x

def params (m : Sequential) : List Tensor := layerParams m.layers

def setParams (m : Sequential) (ps : List Tensor) : Sequential :=
  { layers := (setLayerParams m.layers ps).1 }

end Sequential

/-! ### SGD 與訓練迴圈 -/

/-- SGD 更新（含 L2 weight decay）：p ← p − lr · (g + wd · p)；
    `wd = 0` 時即一般 SGD。 -/
def sgdUpdateWd (lr wd : Float) (params grads : List Tensor) :
    Except String (List Tensor) :=
  match params, grads with
  | p :: ps, g :: gs => do
    let g' ← Tensor.map2 (fun (a b : Float) => a + wd * b) g p
    let p' ← Tensor.map2 (fun (a b : Float) => a - lr * b) p g'
    let rest ← sgdUpdateWd lr wd ps gs
    pure (p' :: rest)
  | _, _ => pure []

/-- SGD 更新：p ← p - lr · g。 -/
def sgdUpdate (lr : Float) (params grads : List Tensor) :
    Except String (List Tensor) :=
  sgdUpdateWd lr 0 params grads

/-- 以 MSE 為損失的前向圖。 -/
def mseGraph (model : Sequential) (x y : Tensor) : M Var := do
  let xv ← inputV x
  let yv ← inputV y
  let pred ← Sequential.forward model xv
  mseLoss pred yv

/-- 單步訓練：建圖 → 反向傳播 → SGD 更新。回傳新模型與損失值。 -/
def trainStepSgd (model : Sequential) (lr : Float) (x y : Tensor) :
    IO (Except String (Sequential × Float)) := do
  match ← runTape (mseGraph model x y) with
  | .error e => return .error e
  | .ok (loss, tape) =>
    let grads ← backwardTape tape loss.id
    let ps' ← liftEO (sgdUpdate lr (Sequential.params model) (paramGrads tape grads).toList)
    return .ok (model.setParams ps', loss.value.data.getD 0 0)

/-- 推論（不建立梯度）。 -/
def predict (m : Sequential) (x : Tensor) : IO (Except String Tensor) := do
  match ← runTape (do
    let xv ← inputV x
    Sequential.forward m xv) with
  | .error e => return .error e
  | .ok (v, _) => return .ok v.value

/-- 訓練 `steps` 步，回傳最終模型與最後一步的損失。 -/
def fit (model : Sequential) (lr : Float) (x y : Tensor) (steps : Nat) :
    IO (Except String (Sequential × Float)) := do
  let mut m := model
  let mut last : Float := 0
  for _ in [0:steps] do
    match ← trainStepSgd m lr x y with
    | .error e => return .error e
    | .ok (m', l) =>
      m := m'
      last := l
  return .ok (m, last)

/-! ### Minibatch 訓練 -/

/-- `fitMiniBatch` 的結果：最終模型、每個 epoch 的平均 loss 歷史與最後 loss。 -/
structure FitResult where
  model : Sequential
  losses : Array Float   -- 每個 epoch 所有批的平均 loss
  lastLoss : Float

/-- 以 `randPerm` 洗牌 0..n-1 後切成大小 ≤ `batchSize` 的索引批
（對應 `DataLoader(shuffle=True)` 的切批；同 `rng` 狀態可重現）。 -/
def splitBatches (n batchSize : Nat) (rng : UInt64) : Array (Array Nat) × UInt64 :=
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
def rowsByIdx (x : Tensor) (idxs : Array Nat) : Except String Tensor := do
  unless x.shape.size == 2 do throw "rowsByIdx: 只支援二維陣列"
  let c := x.shape[1]!
  unless idxs.all (fun i => i < x.shape[0]!) do
    throw "rowsByIdx: 索引超出範圍"
  return { shape := #[idxs.size, c],
           data := (Array.range (idxs.size * c)).map fun k =>
             x.data[idxs[k / c]! * c + k % c]! }

/-- 單一批次的 SGD 訓練：以索引批切出 [B, ·] 的 x/y → 建圖 → 反向 → 更新。
    `idxs` 為空時不改變模型、loss 回傳 0。 -/
def trainStepBatch (model : Sequential) (lr : Float) (x y : Tensor)
    (idxs : Array Nat) : IO (Except String (Sequential × Float)) := do
  if idxs.isEmpty then return .ok (model, 0)
  match rowsByIdx x idxs, rowsByIdx y idxs with
  | .ok xb, .ok yb => trainStepSgd model lr xb yb
  | .error e, _ => return .error e
  | _, .error e => return .error e

/-- Minibatch 訓練：每個 epoch 以 `randPerm` 洗牌切批、逐批 SGD 更新，
    回報該 epoch 的平均 loss（對應 PyTorch 的 epoch 迴圈；同 `seed` 可重現）。 -/
def fitMiniBatch (model : Sequential) (lr : Float) (x y : Tensor)
    (batchSize epochs : Nat) (seed : Nat := 0) : IO (Except String FitResult) := do
  unless x.shape.size == 2 && y.shape.size == 2 do
    throw (IO.userError "fitMiniBatch: x 與 y 必須是二維陣列 [N, ·]")
  unless x.shape[0]! == y.shape[0]! do
    throw (IO.userError s!"fitMiniBatch: x 與 y 列數不符（{x.shape[0]!} 與 {y.shape[0]!}）")
  unless batchSize ≥ 1 do throw (IO.userError "fitMiniBatch: batchSize 必須 ≥ 1")
  let mut m := model
  let mut rng := UInt64.ofNat seed ||| 1
  let mut hist : Array Float := #[]
  for _ in [0:epochs] do
    let (batches, r') := splitBatches x.shape[0]! batchSize rng
    rng := r'
    let mut tot : Float := 0
    for idxs in batches do
      match ← trainStepBatch m lr x y idxs with
      | .error e => return .error e
      | .ok (m', l) =>
        m := m'
        tot := tot + l
    hist := hist.push (tot / batches.size.toFloat)
  return .ok { model := m, losses := hist, lastLoss := hist.getD (hist.size - 1) 0 }

/-! ## 學習率排程 -/

/-- 簡單的階梯學習率排程（StepLR）：第 `step` 步（從 1 起算）的學習率為
    `baseLR · gamma^(step / stepSize)`；`stepSize = 0` 時不衰減。 -/
def stepLR (baseLR : Float) (stepSize : Nat) (gamma : Float) (step : Nat) : Float :=
  if stepSize == 0 then baseLR
  else baseLR * Float.pow gamma ((step / stepSize).toFloat)

end IRNN
