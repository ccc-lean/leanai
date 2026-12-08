import IR.Tensor
import IR.Graph

/-! # 參考求值器（純 Lean）

以 Lean 直接執行 IR 圖，作為各後端（Cranelift / wgpu / MPS）結果一致性的
對照基準。Phase 2 起的每個後端都必須與此求值器在浮點容差內一致。 -/

namespace IR
open Lean

/-- 執行整張圖：`values` 為輸入張量（順序對應 `Graph.inputs`）。 -/
def Graph.eval (g : Graph) (values : Array Tensor) : Except String Tensor := do
  let shapes ← g.validate
  unless values.size == g.inputs.size do
    throw s!"eval: 需要 {g.inputs.size} 個輸入，但得到 {values.size} 個"
  -- input 節點的值由 values 供應（依 inputs 順序）
  let mut tensors : Array Tensor := #[]
  let mut vi := 0
  for i in [0:g.nodes.size] do
    match g.nodes[i]! with
    | .input _ s =>
      unless values[vi]!.shape == s do
        throw s!"eval: 輸入 {g.inputs[vi]!} 形狀不符（{values[vi]!.shape} vs {s}）"
      tensors := tensors.push values[vi]!
      vi := vi + 1
    | .const vals s =>
      unless vals.size == s.foldl (· * ·) 1 do
        throw s!"eval: const 資料數量與形狀不符"
      tensors := tensors.push { shape := s, data := vals }
    | .bin op a b => do
      let ta := tensors.getD a (Tensor.zeros #[])
      let tb := tensors.getD b (Tensor.zeros #[])
      let t ← match op with
        | .add => Tensor.map2 (· + ·) ta tb
        | .sub => Tensor.map2 (· - ·) ta tb
        | .mul => Tensor.map2 (· * ·) ta tb
        | .div => Tensor.map2 (· / ·) ta tb
      tensors := tensors.push t
    | .un op a => do
      let ta := tensors.getD a (Tensor.zeros #[])
      let t ← match op with
        | .relu => pure (Tensor.map1 (fun x => if x > 0 then x else 0) ta)
        | .sigmoid => pure (Tensor.map1 (fun x => 1 / (1 + Float.exp (-x))) ta)
        | .tanh => pure (Tensor.map1 Float.tanh ta)
        | .exp => pure (Tensor.map1 Float.exp ta)
        | .neg => pure (Tensor.map1 (fun x => -x) ta)
      tensors := tensors.push t
    | .matmul a b => do
      let ta := tensors.getD a (Tensor.zeros #[])
      let tb := tensors.getD b (Tensor.zeros #[])
      let t ← Tensor.matmul ta tb
      tensors := tensors.push t
    | .reduce op a axis keepDims => do
      let ta := tensors.getD a (Tensor.zeros #[])
      let t ← match op with
        | .sum => Tensor.sumAxis ta axis keepDims
        | .max => Tensor.maxAxis ta axis keepDims
        | .mean => Tensor.meanAxis ta axis keepDims
      tensors := tensors.push t
  return tensors.getD g.output (Tensor.zeros #[])

end IR
