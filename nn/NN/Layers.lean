import NN.Autograd

namespace NN
open Tensor

/-- 網路層。`linear w b` 的權重形狀為 [in, out]，偏置為 [out]。 -/
inductive Layer where
  | linear (w b : NDArray Float)
  | relu
  | sigmoid
  | tanh
  deriving Inhabited

/-- 順序容器，類似 `torch.nn.Sequential`。 -/
structure Sequential where
  layers : List Layer
  deriving Inhabited

/-- 線性層，權重以 Xavier 均勻初始化（`Tensor.Random`，亂數核心為 `Lib.Rng` 的
PCG32；相同 `seed` 必得相同初始權重）。 -/
def linearLayer (inF outF seed : Nat) : Layer :=
  let (w, _) := xavierUniform #[inF, outF] inF outF (Lib.Rng.setSeed (UInt64.ofNat seed))
  let b : NDArray Float := NDArray.zeros #[outF]
  .linear w b

/-! ### Dropout -/

/-- 產生 inverted dropout 遮罩：以保留機率 `1 − pDrop` 取 1，保留值再乘上
    `1/(1 − pDrop)`（期望值不變）；`pDrop = 0` 時全為 1（恆等）。 -/
def dropoutMask (shape : Array Nat) (pDrop : Float) (rng : Lib.Rng) :
    NDArray Float × Lib.Rng :=
  let pKeep := 1.0 - pDrop
  let (m, r') := bernoulliMask shape pKeep rng
  (m.map fun v => if v == 0 then 0 else v / pKeep, r')

/-- 對 `a` 施加 dropout：遮罩（由 `dropoutMask` 產生）以常數 `input` 進計算圖，
    前向為 `a · mask`，反向經 `mul` 的梯度規則自動正確。
    推論時傳全 1 遮罩（或 `pDrop = 0` 的遮罩）即為恆等。 -/
def dropoutVar (a : Var) (mask : NDArray Float) : M Var := do
  let mv ← input mask
  mul a mv

/-- 依序套用各層的前向計算，參數節點在此建立。 -/
def forwardLayers : List Layer → Var → M Var
  | [], x => pure x
  | .linear w b :: rest, x => do
    let wv ← param w
    let bv ← param b
    let y ← matmul x wv
    let z ← add y bv
    forwardLayers rest z
  | .relu :: rest, x => do
    let y ← relu x
    forwardLayers rest y
  | .sigmoid :: rest, x => do
    let y ← sigmoid x
    forwardLayers rest y
  | .tanh :: rest, x => do
    let y ← tanh x
    forwardLayers rest y

/-- 取出所有參數（順序與建圖時一致）。 -/
def layerParams : List Layer → List (NDArray Float)
  | [] => []
  | .linear w b :: rest => w :: b :: layerParams rest
  | _ :: rest => layerParams rest

/-- 依序以新參數取代舊參數，回傳新層列表與剩餘參數。 -/
def setLayerParams : List Layer → List (NDArray Float) → List Layer × List (NDArray Float)
  | [], ps => ([], ps)
  | .linear _ _ :: rest, w :: b :: ps =>
    let (rest', ps') := setLayerParams rest ps
    (.linear w b :: rest', ps')
  | l :: rest, ps =>
    let (rest', ps') := setLayerParams rest ps
    (l :: rest', ps')

namespace Sequential

def forward (m : Sequential) (x : Var) : M Var := forwardLayers m.layers x

def params (m : Sequential) : List (NDArray Float) := layerParams m.layers

def setParams (m : Sequential) (ps : List (NDArray Float)) : Sequential :=
  { layers := (setLayerParams m.layers ps).1 }

end Sequential
end NN
