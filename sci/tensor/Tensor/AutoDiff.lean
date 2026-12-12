import Tensor.Core
import Tensor.Ops
import Tensor.Shape
import Tensor.UFunc
import Tensor.Linalg

namespace Tensor

/-! ## 操作級自動微分（反向模式，類似小型 autograd）

用法：在 `AD.ADM` 單子中用 `mkVar` 建立變數、以運算組合出輸出，
再用 `grad out xs` 反向傳播取得各變數的梯度（廣播的梯度會自動縮回原形狀）。

```lean
#eval AD.run do
  let x ← AD.mkVar (NDArray.ofList [1.0, 2.0])
  let y ← AD.mul x x
  let g ← AD.grad y #[x]
  pure g   -- [[2.0, 4.0]]
```
-/

namespace AD

/-- 運算種類（決定反向傳播規則）。 -/
inductive OpKind where
  | leaf                    -- 葉節點（變數或常數）
  | add                     -- 逐元素相加（廣播）
  | sub                     -- 逐元素相減（廣播）
  | mul                     -- 逐元素相乘（廣播）
  | scale (s : Float)       -- 乘純量
  | matmul                  -- 矩陣乘法
  | exp                     -- 逐元素指數
  | tanh                    -- 逐元素 tanh
  | sigmoid                 -- 逐元素 sigmoid
  | relu                    -- 逐元素 ReLU
  | sum                     -- 全部加總成純量
deriving Repr, Inhabited

/-- 計算圖節點：前向值、父節點與運算種類。 -/
structure Node where
  value : NDArray Float
  parents : Array Nat
  op : OpKind
deriving Inhabited

/-- 計算圖：節點依建立順序存放（父節點編號必小於自身，反向可直接倒序走訪）。 -/
abbrev Tape := Array Node

/-- 計算圖中的變數（指向節點編號）。 -/
structure Var where
  node : Nat
deriving Repr, Inhabited

/-- AD 計算單子：狀態為計算圖，底層以 `Except String` 處理形狀錯誤。 -/
abbrev ADM := StateT Tape (Except String)

/-- 執行 AD 計算。 -/
def run (m : ADM α) : Except String (α × Tape) := StateT.run m #[]

/-- 讀取變數的前向值。 -/
def value (t : Tape) (v : Var) : NDArray Float := t[v.node]!.value

/-- 在單子中讀取變數的前向值。 -/
def current (v : Var) : ADM (NDArray Float) := do
  let t ← get
  return t[v.node]!.value

def mkNode (value : NDArray Float) (parents : Array Nat) (op : OpKind) : ADM Var := do
  let t ← get
  set (t.push { value := value, parents := parents, op := op })
  return ⟨t.size⟩

/-- 建立變數（或常數；兩者皆為葉節點，差別只在是否對它取梯度）。 -/
def mkVar (v : NDArray Float) : ADM Var := mkNode v #[] .leaf

/-- 建立常數。 -/
def constant (v : NDArray Float) : ADM Var := mkNode v #[] .leaf

/-- 逐元素相加（支援廣播）。 -/
def add (x y : Var) : ADM Var := do
  let t ← get
  mkNode (← NDArray.add t[x.node]!.value t[y.node]!.value) #[x.node, y.node] .add

/-- 逐元素相減（支援廣播）。 -/
def sub (x y : Var) : ADM Var := do
  let t ← get
  mkNode (← NDArray.sub t[x.node]!.value t[y.node]!.value) #[x.node, y.node] .sub

/-- 逐元素相乘（支援廣播）。 -/
def mul (x y : Var) : ADM Var := do
  let t ← get
  mkNode (← NDArray.mul t[x.node]!.value t[y.node]!.value) #[x.node, y.node] .mul

/-- 乘純量。 -/
def scale (x : Var) (s : Float) : ADM Var := do
  let t ← get
  mkNode (t[x.node]!.value.map (· * s)) #[x.node] (.scale s)

/-- 矩陣乘法（二維）。 -/
def matmul (x y : Var) : ADM Var := do
  let t ← get
  mkNode (← NDArray.matmul t[x.node]!.value t[y.node]!.value) #[x.node, y.node] .matmul

/-- 逐元素指數。 -/
def exp (x : Var) : ADM Var := do
  let t ← get
  mkNode (t[x.node]!.value.map Float.exp) #[x.node] .exp

/-- 逐元素 tanh。 -/
def tanh (x : Var) : ADM Var := do
  let t ← get
  mkNode (t[x.node]!.value.map Float.tanh) #[x.node] .tanh

/-- 逐元素 sigmoid。 -/
def sigmoid (x : Var) : ADM Var := do
  let t ← get
  mkNode (t[x.node]!.value.map (fun v => 1 / (1 + Float.exp (-v)))) #[x.node] .sigmoid

/-- 逐元素 ReLU。 -/
def relu (x : Var) : ADM Var := do
  let t ← get
  mkNode (t[x.node]!.value.map (fun v => if v > 0 then v else 0.0)) #[x.node] .relu

/-- 全部加總成純量。 -/
def sum (x : Var) : ADM Var := do
  let t ← get
  mkNode (NDArray.scalar (t[x.node]!.value.data.foldl (· + ·) 0.0)) #[x.node] .sum

/-- 把廣播過的梯度縮回原形狀：對多出來的前導軸與大小為 1 的軸加總。 -/
def unbroadcast (g : NDArray Float) (shape : Array Nat) : Except String (NDArray Float) := do
  let mut cur := g
  let extra := g.ndim - shape.size
  for _ in [0:extra] do
    cur ← NDArray.reduceAxis (· + ·) 0 cur 0
  let ones := (Array.range shape.size).filter (fun i => shape[i]! == 1)
  for ii in [0:ones.size] do
    let i := ones[ones.size - 1 - ii]!
    if i < cur.ndim && cur.shape[i]! > 1 then
      cur ← NDArray.reduceAxis (· + ·) 0 cur i
  cur.reshape shape

/-- 反向傳播：以全 1 為種子，倒序走訪計算圖，回傳 `xs` 各變數的梯度。 -/
def grad (out : Var) (xs : Array Var) : ADM (Array (NDArray Float)) := do
  let t ← get
  let mut g : Array (NDArray Float) := Array.replicate t.size (NDArray.scalar 0.0)
  g := g.set! out.node (NDArray.full t[out.node]!.value.shape 1.0)
  for ii in [0:out.node + 1] do
    let i := out.node - ii
    let node := t[i]!
    let gi := g[i]!
    let acc (gp : Array (NDArray Float)) (p : Nat) (dg : NDArray Float) :
        Except String (Array (NDArray Float)) := do
      pure (gp.set! p (← NDArray.add gp[p]! dg))
    match node.op with
    | .leaf => pure ()
    | .add => do
      let p0 := node.parents[0]!
      let p1 := node.parents[1]!
      g := (← acc g p0 (← unbroadcast gi t[p0]!.value.shape))
      g := (← acc g p1 (← unbroadcast gi t[p1]!.value.shape))
    | .sub => do
      let p0 := node.parents[0]!
      let p1 := node.parents[1]!
      g := (← acc g p0 (← unbroadcast gi t[p0]!.value.shape))
      g := (← acc g p1 (← unbroadcast (← NDArray.mul gi (NDArray.full gi.shape (-1.0))) t[p1]!.value.shape))
    | .mul => do
      let p0 := node.parents[0]!
      let p1 := node.parents[1]!
      let va := t[p0]!.value
      let vb := t[p1]!.value
      g := (← acc g p0 (← unbroadcast (← NDArray.mul gi vb) va.shape))
      g := (← acc g p1 (← unbroadcast (← NDArray.mul gi va) vb.shape))
    | .scale s => do
      let p0 := node.parents[0]!
      g := (← acc g p0 (← unbroadcast (gi.scale s) t[p0]!.value.shape))
    | .matmul => do
      let p0 := node.parents[0]!
      let p1 := node.parents[1]!
      let va := t[p0]!.value
      let vb := t[p1]!.value
      let vbT ← vb.transpose
      let vaT ← va.transpose
      g := (← acc g p0 (← NDArray.matmul gi vbT))
      g := (← acc g p1 (← NDArray.matmul vaT gi))
    | .exp => do
      let p0 := node.parents[0]!
      let ev := NDArray.exp t[p0]!.value
      g := (← acc g p0 (← unbroadcast (← NDArray.mul gi ev) t[p0]!.value.shape))
    | .tanh => do
      let p0 := node.parents[0]!
      let th := t[p0]!.value.map Float.tanh
      let d ← NDArray.sub (NDArray.full th.shape 1.0) (← NDArray.mul th th)
      g := (← acc g p0 (← unbroadcast (← NDArray.mul gi d) t[p0]!.value.shape))
    | .sigmoid => do
      let p0 := node.parents[0]!
      let s := t[p0]!.value.map (fun v => 1 / (1 + Float.exp (-v)))
      let d ← NDArray.mul s (← NDArray.sub (NDArray.full s.shape 1.0) s)
      g := (← acc g p0 (← unbroadcast (← NDArray.mul gi d) t[p0]!.value.shape))
    | .relu => do
      let p0 := node.parents[0]!
      let va := t[p0]!.value
      let mask ← NDArray.gt va (NDArray.full va.shape 0.0)
      let step ← NDArray.select mask (NDArray.full va.shape 1.0) (NDArray.full va.shape 0.0)
      g := (← acc g p0 (← unbroadcast (← NDArray.mul gi step) t[p0]!.value.shape))
    | .sum => do
      let p0 := node.parents[0]!
      g := (← acc g p0 (NDArray.full t[p0]!.value.shape gi.data[0]!))
  return xs.map (fun x => g[x.node]!)

end AD
end Tensor
