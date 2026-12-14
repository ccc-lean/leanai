import IR.Tensor

/-! # ir 的程式圖（SSA 形式）

`Graph` 是一張節點陣列：每個節點的輸出以**索引**引用（只能引用更早的節點，
天然無環）。形狀在編譯前靜態推導，並可序列化為 JSON 交給 Rust 後端
（Cranelift JIT / wgpu / MLIR+MPS，見 roadmap6）。 -/

namespace IR
open Lean

/-- 二元逐元素運算。 -/
inductive BinOp where
  | add | sub | mul | div
  deriving Repr, DecidableEq, Inhabited

/-- 一元逐元素運算。 -/
inductive UnOp where
  | relu | sigmoid | tanh | exp | neg
  deriving Repr, DecidableEq, Inhabited

/-- 縮減運算。 -/
inductive ReduceOp where
  | sum | max | mean
  deriving Repr, DecidableEq, Inhabited

/-- 圖節點。輸出形狀由 `inferShapes` 推導。 -/
inductive Node where
  | input (name : String) (shape : Shape)
  | const (values : Array Float) (shape : Shape)
  | bin (op : BinOp) (a b : Nat)
  | un (op : UnOp) (a : Nat)
  | matmul (a b : Nat)
  | reduce (op : ReduceOp) (a : Nat) (axis : Nat) (keepDims : Bool)
  deriving Repr, DecidableEq, Inhabited

/-- 程式圖：`inputs` 為外部輸入的名稱（對應 `input` 節點），`output` 為輸出節點索引。 -/
structure Graph where
  nodes : Array Node
  inputs : Array String
  output : Nat
  deriving Repr, Inhabited

/-! ## 形狀推導 -/

/-- 單一節點的輸出形狀（`shapes` 為先前節點的輸出形狀）。 -/
def nodeShape (g : Graph) (shapes : Array Shape) (i : Nat) : Except String Shape := do
  match g.nodes[i]! with
  | .input _ s => pure s
  | .const _ s => pure s
  | .bin _ a b => do
    let sa := shapes.getD a (#[])
    let sb := shapes.getD b (#[])
    unless sa == sb do
      throw s!"節點 {i}: 二元運算形狀不符 {sa} vs {sb}"
    pure sa
  | .un _ a => pure (shapes.getD a (#[]))
  | .matmul a b => do
    let sa := shapes.getD a (#[])
    let sb := shapes.getD b (#[])
    unless sa.size == 2 && sb.size == 2 && sa[1]! == sb[0]! do
      throw s!"節點 {i}: matmul 內維不符 {sa} · {sb}"
    pure #[sa[0]!, sb[1]!]
  | .reduce _ a axis keepDims =>
    let sa := shapes.getD a (#[])
    unless axis < sa.size do
      throw s!"節點 {i}: reduce axis {axis} 超出 {sa}"
    pure (if keepDims then sa.set! axis 1 else (sa.take axis ++ sa.drop (axis + 1)))

/-- 依序推導整張圖的輸出形狀。 -/
def inferShapes (g : Graph) : Except String (Array Shape) := do
  let mut shapes : Array Shape := #[]
  for i in [0:g.nodes.size] do
    let s ← nodeShape g shapes i
    shapes := shapes.push s
  return shapes

/-! ## 驗證 -/

/-- 圖的靜態檢查：節點只引用更早的節點、輸入名稱唯一且都有對應 input 節點、
    輸出索引有效、形狀可推導。 -/
def Graph.validate (g : Graph) : Except String (Array Shape) := do
  for i in [0:g.nodes.size] do
    let refs := match g.nodes[i]! with
      | .bin _ a b => #[a, b]
      | .un _ a => #[a]
      | .matmul a b => #[a, b]
      | .reduce _ a _ _ => #[a]
      | _ => #[]
    for r in refs do
      unless r < i do
        throw s!"validate: 節點 {i} 引用了較晚（或自己）的節點 {r}"
  let inputNames := g.nodes.foldl (fun acc n =>
    match n with
    | .input name _ => acc.push name
    | _ => acc) #[]
  let uniqueNames := inputNames.foldl (fun a n => if a.contains n then a else a.push n) (#[] : Array String)
  unless inputNames.size == uniqueNames.size do
    throw "validate: input 節點名稱重複"
  unless inputNames.size == g.inputs.size &&
         g.inputs.all (fun n => inputNames.contains n) do
    throw s!"validate: inputs 與 input 節點不一致（{g.inputs} vs {inputNames}）"
  unless g.output < g.nodes.size do
    throw s!"validate: 輸出節點索引 {g.output} 超出範圍"
  inferShapes g

end IR
