import Tensor

namespace NN
open Tensor

/-- 計算圖上的運算種類。 -/
inductive Op where
  | input                 -- 常數輸入（不需要梯度，但仍存在圖中）
  | param                 -- 可學習參數
  | add | sub | mul | div | matmul
  | relu | sigmoid | tanh | exp | log
  | sum                   -- 全部元素求和，結果為純量
  | sumAxis (axis : Nat)  -- 沿軸求和
  | scale (c : Float)     -- 乘以常數
  | transpose
  | reshape
  | gather (idx : Array Nat) (shape : Array Nat)  -- 扁平索引收集（卷積 im2col、池化用）
  deriving Inhabited

def Op.isParam : Op → Bool
  | .param => true
  | _ => false

/-- 計算圖節點：運算、父節點 id、前向結果。 -/
structure Node where
  op : Op
  parents : Array Nat
  value : NDArray Float
  deriving Inhabited

/-- 計算圖（tape），依建立順序排列，節點 id 即其索引。 -/
abbrev Tape := Array Node

/-- 符號變數：圖中的 id 加上前向計算值。 -/
structure Var where
  id : Nat
  value : NDArray Float

/-- 建圖的 monad：狀態為 tape，錯誤為 `String`。 -/
abbrev M := StateT Tape (Except String)

def liftE {α : Type} (e : Except String α) : M α :=
  match e with
  | .ok x => pure x
  | .error msg => throw msg

def push (op : Op) (parents : Array Nat) (value : NDArray Float) : M Var := do
  let tape ← get
  set (tape.push { op := op, parents := parents, value := value })
  pure { id := tape.size, value := value }

/-- 建立常數輸入。 -/
def input (x : NDArray Float) : M Var := push .input #[] x

/-- 建立可學習參數。 -/
def param (w : NDArray Float) : M Var := push .param #[] w

def binary (op : Op) (f : NDArray Float → NDArray Float → Except String (NDArray Float))
    (a b : Var) : M Var := do
  let v ← liftE (f a.value b.value)
  push op #[a.id, b.id] v

def unary (op : Op) (f : NDArray Float → NDArray Float) (a : Var) : M Var :=
  push op #[a.id] (f a.value)

def unaryE (op : Op) (f : NDArray Float → Except String (NDArray Float)) (a : Var) : M Var := do
  let v ← liftE (f a.value)
  push op #[a.id] v

-- 二元運算（支援廣播）
def add (a b : Var) : M Var := binary .add (fun x y => NDArray.add x y) a b
def sub (a b : Var) : M Var := binary .sub (fun x y => NDArray.sub x y) a b
def mul (a b : Var) : M Var := binary .mul (fun x y => NDArray.mul x y) a b
def div (a b : Var) : M Var := binary .div (fun x y => NDArray.div x y) a b
def matmul (a b : Var) : M Var := binary .matmul (fun x y => NDArray.matmul x y) a b

-- 一元逐元素運算
def relu (a : Var) : M Var :=
  unary .relu (fun x => x.map (fun v => if v > 0 then v else 0)) a
def sigmoid (a : Var) : M Var :=
  unary .sigmoid (fun x => x.map (fun v => 1 / (1 + Float.exp (-v)))) a
def tanh (a : Var) : M Var := unary .tanh (fun x => x.map Float.tanh) a
def exp (a : Var) : M Var := unary .exp (fun x => x.map Float.exp) a
def log (a : Var) : M Var := unary .log (fun x => x.map Float.log) a

-- 歸約與形狀
def sum (a : Var) : M Var :=
  push .sum #[a.id] (NDArray.scalar (NDArray.sumAll a.value))

def sumAxis (a : Var) (axis : Nat) : M Var :=
  unaryE (.sumAxis axis) (fun x => NDArray.sumAxis x axis) a

def scale (a : Var) (c : Float) : M Var :=
  unary (.scale c) (fun x => x.map (fun v => v * c)) a

def mean (a : Var) : M Var := do
  let s ← sum a
  scale s (1.0 / a.value.size.toFloat)

def transpose (a : Var) : M Var :=
  unaryE .transpose (fun x => NDArray.transpose x) a

def reshape (a : Var) (shape : Array Nat) : M Var :=
  unaryE .reshape (fun x => NDArray.reshape x shape) a

/-- 扁平索引收集：out[k] = x[idx[k]]；索引超出範圍時填 0（可用於補零）。 -/
def gatherOp (x : NDArray Float) (idx shape : Array Nat) : NDArray Float :=
  { shape := shape,
    data := idx.map fun i => if i < x.data.size then x.data[i]! else 0 }

/-- gather 的反向：把梯度散射加回對應的輸入位置。 -/
def scatterAdd (x : NDArray Float) (idx : Array Nat) (g : NDArray Float) : NDArray Float :=
  let out : Array Float := Id.run do
    let mut acc : Array Float := (Array.range x.data.size).map fun _ => 0
    for k in [0:idx.size] do
      let i := idx[k]!
      if i < acc.size then
        acc := acc.set! i (acc[i]! + g.data[k]!)
    return acc
  { shape := x.shape, data := out }

/-- 扁平索引收集（可微分）。 -/
def gather (a : Var) (idx shape : Array Nat) : M Var :=
  unary (.gather idx shape) (fun x => gatherOp x idx shape) a

/-- 把梯度從廣播後的形狀還原為 `target`：先加總多出的前導維度，再加總大小為 1 的維度。 -/
def unbroadcast (g : NDArray Float) (target : Array Nat) : Except String (NDArray Float) := do
  let mut cur := g
  for _ in [0:g.ndim] do
    if cur.ndim > target.size then
      let s ← NDArray.sumAxis cur 0
      cur := s
  for i in [0:target.size] do
    if target[i]! == 1 && cur.shape[i]! != 1 then
      let shp := cur.shape
      let s ← NDArray.sumAxis cur i
      let r ← NDArray.reshape s (shp.set! i 1)
      cur := r
  return cur

/-- 逐元素二元函式，供反向傳播使用。 -/
def ew2 (f : Float → Float → Float) (x y : NDArray Float) : Except String (NDArray Float) :=
  NDArray.zipWith f x y

/-- 單一運算的反向規則：給定輸出梯度 `g`，回傳對每個父節點的梯度。 -/
def backwardOp (op : Op) (pvals : Array (NDArray Float)) (out g : NDArray Float) :
    Except String (Array (NDArray Float)) := do
  match op with
  | .input | .param => pure #[]
  | .add =>
    let a := pvals.getD 0 default
    let b := pvals.getD 1 default
    let ga ← unbroadcast g a.shape
    let gb ← unbroadcast g b.shape
    pure #[ga, gb]
  | .sub =>
    let a := pvals.getD 0 default
    let b := pvals.getD 1 default
    let ga ← unbroadcast g a.shape
    let gb ← unbroadcast (g.map (fun x => -x)) b.shape
    pure #[ga, gb]
  | .mul =>
    let a := pvals.getD 0 default
    let b := pvals.getD 1 default
    let ga0 ← NDArray.mul g b
    let gb0 ← NDArray.mul g a
    let ga ← unbroadcast ga0 a.shape
    let gb ← unbroadcast gb0 b.shape
    pure #[ga, gb]
  | .div =>
    let a := pvals.getD 0 default
    let b := pvals.getD 1 default
    -- d(a/b)/da = 1/b，d(a/b)/db = -a/b²
    let ga0 ← NDArray.div g b
    let t1 ← NDArray.mul g a
    let t2 ← NDArray.mul b b
    let t3 ← NDArray.div t1 t2
    let gb0 := t3.map (fun x => -x)
    let ga ← unbroadcast ga0 a.shape
    let gb ← unbroadcast gb0 b.shape
    pure #[ga, gb]
  | .matmul =>
    let a := pvals.getD 0 default
    let b := pvals.getD 1 default
    let bT ← NDArray.transpose b
    let aT ← NDArray.transpose a
    let ga ← NDArray.matmul g bT
    let gb ← NDArray.matmul aT g
    pure #[ga, gb]
  | .relu =>
    let a := pvals.getD 0 default
    let r ← ew2 (fun (x : Float) (gi : Float) => if x > 0 then gi else 0) a g
    pure #[r]
  | .sigmoid =>
    let r ← ew2 (fun (y : Float) (gi : Float) => gi * y * (1 - y)) out g
    pure #[r]
  | .tanh =>
    let r ← ew2 (fun (y : Float) (gi : Float) => gi * (1 - y * y)) out g
    pure #[r]
  | .exp =>
    let r ← ew2 (fun (y : Float) (gi : Float) => gi * y) out g
    pure #[r]
  | .log =>
    let a := pvals.getD 0 default
    let r ← ew2 (fun (x : Float) (gi : Float) => gi / x) a g
    pure #[r]
  | .sum =>
    let a := pvals.getD 0 default
    pure #[NDArray.full a.shape (g.data.getD 0 0)]
  | .sumAxis axis =>
    let a := pvals.getD 0 default
    let g' ← NDArray.reshape g (a.shape.set! axis 1)
    let z : NDArray Float := NDArray.zeros a.shape
    let r ← NDArray.add z g'
    pure #[r]
  | .scale c =>
    pure #[g.map (fun x => x * c)]
  | .transpose =>
    let r ← NDArray.transpose g
    pure #[r]
  | .reshape =>
    let a := pvals.getD 0 default
    let r ← NDArray.reshape g a.shape
    pure #[r]
  | .gather idx _ =>
    let a := pvals.getD 0 default
    pure #[scatterAdd a idx g]

/-- 同一節點多次被使用時，梯度相加。 -/
def accumulate (old : Option (NDArray Float)) (c : NDArray Float) :
    Except String (NDArray Float) :=
  match old with
  | none => pure c
  | some a => NDArray.add a c

/-- 從 `root`（必須為純量）反向傳播，回傳每個節點的梯度。 -/
def backward (tape : Tape) (root : Var) : Except String (Array (Option (NDArray Float))) := do
  let n := tape.size
  let mut grads : Array (Option (NDArray Float)) := (Array.range n).map fun _ => none
  grads := grads.set! root.id (some (NDArray.full root.value.shape 1.0))
  for i in [0:n] do
    let j := n - 1 - i
    match grads[j]! with
    | none => pure ()
    | some g =>
      let node := tape[j]!
      let pvals := node.parents.map fun p => tape[p]!.value
      let contribs ← backwardOp node.op pvals node.value g
      for k in [0:node.parents.size] do
        let p := node.parents[k]!
        let c := contribs.getD k default
        let acc ← accumulate grads[p]! c
        grads := grads.set! p (some acc)
  return grads

/-- 依圖中參數節點的先後順序，取出它們的梯度。 -/
def paramGrads (tape : Tape) (grads : Array (Option (NDArray Float))) : List (NDArray Float) :=
  let ids := (List.range tape.size).filter fun i => (tape[i]!.op).isParam
  ids.filterMap fun i => grads[i]!

end NN
