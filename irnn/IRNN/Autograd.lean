import IRNN.Base

/-! # IRNN 自動微分：tape 反向傳播（前向加速、反向 CPU）

與 `NN.Autograd` 同構的 tape 設計，但：
- 張量為 `IR.Tensor`（連續 f32，可直接餵 JIT/GPU）
- 前向逐元素運算走 Cranelift JIT、matmul 走 MPS GPU
- 建圖 monad 為 `StateT Tape IO`（加速後端是 IO）
- 反向傳播在 tape 上以 CPU 完成（matmul 反向也會派發到 GPU/CPU） -/

namespace IRNN
open IR

/-- 計算圖上的運算種類。 -/
inductive Op where
  | input
  | param
  | add | sub | mul | div | matmul
  | relu | sigmoid | tanh | exp | log | neg
  | sum
  | sumAxis (axis : Nat)
  | scale (c : Float)
  | transpose
  | reshape (shape : Shape)
  | gather (idx : Array Nat) (shape : Shape)
  deriving Inhabited

/-- 計算圖節點。 -/
structure Node where
  op : Op
  parents : Array Nat
  value : Tensor
  deriving Inhabited

/-- tape：依建立順序排列，節點 id 即索引。 -/
abbrev Tape := Array Node

/-- 符號變數。 -/
structure Var where
  id : Nat
  value : Tensor
  deriving Inhabited

/-- 建圖 monad。 -/
abbrev M := StateT Tape IO

def liftE {α : Type} (e : Except String α) : M α :=
  match e with
  | .ok x => pure x
  | .error msg => throw (IO.userError msg)

def liftEO {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok x => return x
  | .error msg => throw (IO.userError msg)

def push (op : Op) (parents : Array Nat) (value : Tensor) : M Var := do
  let tape ← get
  set (tape.push { op := op, parents := parents, value := value })
  return { id := tape.size, value := value }

/-- 建立常數輸入。 -/
def inputV (x : Tensor) : M Var := push .input #[] x

/-- 建立可學習參數。 -/
def paramV (w : Tensor) : M Var := push .param #[] w

/-! ## 前向運算（加速） -/

def addV (a b : Var) : M Var := do
  let v ← binAccel .add (· + ·) a.value b.value
  push .add #[a.id, b.id] v

def subV (a b : Var) : M Var := do
  let v ← binAccel .sub (· - ·) a.value b.value
  push .sub #[a.id, b.id] v

def mulV (a b : Var) : M Var := do
  let v ← binAccel .mul (· * ·) a.value b.value
  push .mul #[a.id, b.id] v

def divV (a b : Var) : M Var := do
  let v ← binAccel .div (· / ·) a.value b.value
  push .div #[a.id, b.id] v

def matmulV (a b : Var) : M Var := do
  let v ← matmulAccel a.value b.value
  push .matmul #[a.id, b.id] v

def reluV (a : Var) : M Var := do
  let v ← unAccel .relu (fun x => if x > 0 then x else 0) a.value
  push .relu #[a.id] v

def sigmoidV (a : Var) : M Var := do
  let v ← unAccel .sigmoid (fun x => 1 / (1 + Float.exp (-x))) a.value
  push .sigmoid #[a.id] v

def tanhV (a : Var) : M Var := do
  let v ← unAccel .tanh Float.tanh a.value
  push .tanh #[a.id] v

def expV (a : Var) : M Var := do
  let v ← unAccel .exp Float.exp a.value
  push .exp #[a.id] v

def logV (a : Var) : M Var :=
  push .log #[a.id] (Tensor.map1 Float.log a.value)

def negV (a : Var) : M Var := do
  let v ← unAccel .neg (fun x => -x) a.value
  push .neg #[a.id] v

def sumV (a : Var) : M Var := push .sum #[a.id] (sumAllT a.value)

def sumAxisV (a : Var) (axis : Nat) : M Var := do
  let v ← liftE (a.value.sumAxis axis)
  push (.sumAxis axis) #[a.id] v

def scaleV (a : Var) (c : Float) : M Var :=
  push (.scale c) #[a.id] (Tensor.map1 (fun x => x * c) a.value)

def meanV (a : Var) : M Var := do
  let s ← sumV a
  scaleV s (1.0 / Float.ofNat a.value.data.size)

/-- 轉置（二維）。 -/
def transposeV (a : Var) : M Var := do
  let v ← liftE (transposeT a.value)
  push .transpose #[a.id] v

/-- 重塑（元素數不變）。 -/
def reshapeV (a : Var) (shape : Shape) : M Var := do
  let v ← liftE (reshapeT a.value shape)
  push (.reshape shape) #[a.id] v

/-- out[k] = x[idx[k]]；索引超出範圍時填 0（卷積 im2col、池化用）。 -/
def gatherOp (x : Tensor) (idx shape : Shape) : Tensor :=
  { shape := shape,
    data := idx.map fun i => if i < x.data.size then x.data[i]! else 0 }

/-- gather 的反向：把梯度散射加回對應的輸入位置。 -/
def scatterAdd (x : Tensor) (idx : Array Nat) (g : Tensor) : Tensor :=
  let out : Array Float := Id.run do
    let mut acc : Array Float := (Array.range x.data.size).map fun _ => 0
    for k in [0:idx.size] do
      let i := idx[k]!
      if i < acc.size then
        acc := acc.set! i (acc[i]! + g.data.getD k 0)
    return acc
  { shape := x.shape, data := out }

/-- 扁平索引收集（可微分）。 -/
def gatherV (a : Var) (idx shape : Shape) : M Var :=
  push (.gather idx shape) #[a.id] (gatherOp a.value idx shape)

/-! ## 反向傳播 -/

/-- 單一運算的反向規則（matmul 反向走加速路徑）。 -/
def backwardAccel (op : Op) (pvals : Array Tensor) (out g : Tensor) : IO (Array Tensor) := do
  match op with
  | .input | .param => return #[]
  | .add =>
    let ga ← liftEO (unbroadcast g (pvals.getD 0 (Tensor.zeros #[])).shape)
    let gb ← liftEO (unbroadcast g (pvals.getD 1 (Tensor.zeros #[])).shape)
    return #[ga, gb]
  | .sub =>
    let ga ← liftEO (unbroadcast g (pvals.getD 0 (Tensor.zeros #[])).shape)
    let gb ← liftEO (unbroadcast (Tensor.map1 (fun x => -x) g) (pvals.getD 1 (Tensor.zeros #[])).shape)
    return #[ga, gb]
  | .mul =>
    let a := pvals.getD 0 (Tensor.zeros #[])
    let b := pvals.getD 1 (Tensor.zeros #[])
    -- 先把運算元廣播到輸出形狀（前向有廣播時，逐元素相乘才對得上）
    let aB ← liftEO (broadcastTo a g.shape)
    let bB ← liftEO (broadcastTo b g.shape)
    let ga0 ← liftEO (Tensor.map2 (fun gi y => gi * y) g bB)
    let gb0 ← liftEO (Tensor.map2 (fun gi x => gi * x) g aB)
    let ga ← liftEO (unbroadcast ga0 a.shape)
    let gb ← liftEO (unbroadcast gb0 b.shape)
    return #[ga, gb]
  | .div =>
    let a := pvals.getD 0 (Tensor.zeros #[])
    let b := pvals.getD 1 (Tensor.zeros #[])
    let aB ← liftEO (broadcastTo a g.shape)
    let bB ← liftEO (broadcastTo b g.shape)
    let ga0 ← liftEO (Tensor.map2 (fun gi y => gi / y) g bB)
    let t1 ← liftEO (Tensor.map2 (fun gi x => gi * x) g aB)
    let t2 ← liftEO (Tensor.map2 (fun y y2 => y * y2) bB bB)
    let t3 ← liftEO (Tensor.map2 (fun x d => x / d) t1 t2)
    let gb0 := Tensor.map1 (fun x => -x) t3
    let ga ← liftEO (unbroadcast ga0 a.shape)
    let gb ← liftEO (unbroadcast gb0 b.shape)
    return #[ga, gb]
  | .matmul =>
    let a := pvals.getD 0 (Tensor.zeros #[])
    let b := pvals.getD 1 (Tensor.zeros #[])
    let bT ← liftEO (transposeT b)
    let aT ← liftEO (transposeT a)
    let ga ← matmulAccel g bT
    let gb ← matmulAccel aT g
    return #[ga, gb]
  | .relu =>
    let a := pvals.getD 0 (Tensor.zeros #[])
    let r ← liftEO (Tensor.map2 (fun x gi => if x > 0 then gi else 0) a g)
    return #[← liftEO (unbroadcast r a.shape)]
  | .sigmoid =>
    let r ← liftEO (Tensor.map2 (fun y gi => gi * y * (1 - y)) out g)
    return #[r]
  | .tanh =>
    let r ← liftEO (Tensor.map2 (fun y gi => gi * (1 - y * y)) out g)
    return #[r]
  | .exp =>
    let r ← liftEO (Tensor.map2 (fun y gi => gi * y) out g)
    return #[r]
  | .neg =>
    return #[Tensor.map1 (fun x => -x) g]
  | .sum =>
    return #[broadcastScalar (g.data.getD 0 0) (pvals.getD 0 (Tensor.zeros #[])).shape]
  | .sumAxis axis =>
    let a := pvals.getD 0 (Tensor.zeros #[])
    let gk ← liftEO (reshapeT g (a.shape.set! axis 1))
    return #[← liftEO (broadcastTo gk a.shape)]
  | .scale c =>
    return #[Tensor.map1 (fun x => x * c) g]
  | .log =>
    let a := pvals.getD 0 (Tensor.zeros #[])
    let r ← liftEO (Tensor.map2 (fun x gi => gi / x) a g)
    return #[r]
  | .transpose =>
    return #[← liftEO (transposeT g)]
  | .reshape _ =>
    let a := pvals.getD 0 (Tensor.zeros #[])
    return #[← liftEO (reshapeT g a.shape)]
  | .gather idx _ =>
    let a := pvals.getD 0 (Tensor.zeros #[])
    return #[scatterAdd a idx g]

/-- 在 tape 上做反向傳播，回傳每個節點的梯度（不可達者為 none）。 -/
def backwardTape (tape : Tape) (outId : Nat) : IO (Array (Option Tensor)) := do
  let mut grads : Array (Option Tensor) := Array.replicate tape.size none
  grads := grads.set! outId (some { shape := #[1], data := #[1.0] })
  let mut i := tape.size
  while i > 0 do
    i := i - 1
    if let some g := grads.getD i none then
      let node := tape.getD i default
      let pvals := node.parents.map (fun p => (tape.getD p default).value)
      let gs ← backwardAccel node.op pvals node.value g
      for k in [0:node.parents.size] do
        let pid := node.parents.getD k 0
        if k < gs.size then
          let newG := gs.getD k (Tensor.zeros #[])
          let merged := match grads.getD pid none with
            | some e => some ((Tensor.map2 (fun x y => x + y) e newG).toOption.getD e)
            | none => some newG
          grads := grads.set! pid merged
  return grads

/-- 執行建圖運算，把 IO 錯誤轉為 `Except String`。 -/
def runTape {α : Type} (act : M α) : IO (Except String (α × Tape)) := do
  try
    let (a, tape) ← act.run #[]
    return .ok (a, tape)
  catch e =>
    return .error (toString e)

/-- 依 tape 順序取出 param 節點的梯度（與建圖時的參數順序一致）。 -/
def paramGrads (tape : Tape) (grads : Array (Option Tensor)) : Array Tensor :=
  (tape.zip grads).filterMap (fun p =>
    match p.1.op, p.2 with
    | .param, some g => some g
    | _, _ => none)

end IRNN
