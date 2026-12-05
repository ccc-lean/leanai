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

/-- 線性同餘產生器（LCG），用於確定性的參數初始化。 -/
def lcg (s : Nat) : Nat := (s * 1103515245 + 12345) % 2147483648

/-- 在 [-bound, bound] 中均勻取樣的陣列，回傳陣列與新的種子。 -/
def randArray (shape : Array Nat) (bound : Float) (seed : Nat) : NDArray Float × Nat := Id.run do
  let n := shape.foldl (· * ·) 1
  let mut s := seed
  let mut out : Array Float := #[]
  for _ in [0:n] do
    s := lcg s
    let u := s.toFloat / 2147483648.0 * 2.0 - 1.0
    out := out.push (u * bound)
  return ({ shape := shape, data := out }, s)

/-- 線性層，權重以 Xavier 風格的範圍初始化。 -/
def linearLayer (inF outF seed : Nat) : Layer :=
  let bound := 1.0 / Float.sqrt inF.toFloat
  let (w, _) := randArray #[inF, outF] bound seed
  let b : NDArray Float := NDArray.zeros #[outF]
  .linear w b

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
