import IR.Tensor
import IR.Graph
import IR.Eval
import Lean.Data.Json

open Lean

/-! # IR 圖的 JSON 序列化

跨 FFI 的協定：Lean 端把 `Graph` 序列化為 JSON 交給 Rust 後端編譯。
格式（v1）：

```json
{
  "nodes": [
    {"kind": "input", "name": "x", "shape": [2, 2]},
    {"kind": "const", "values": [1.0, 2.0], "shape": [2]},
    {"kind": "bin", "op": "add", "a": 0, "b": 1},
    {"kind": "un", "op": "relu", "a": 2},
    {"kind": "matmul", "a": 0, "b": 1},
    {"kind": "reduce", "op": "sum", "a": 3, "axis": 0, "keep_dims": false}
  ],
  "inputs": ["x"],
  "output": 4
}
``` -/

namespace IR
open Lean

def binOpStr : BinOp → String
  | .add => "add" | .sub => "sub" | .mul => "mul" | .div => "div"

def unOpStr : UnOp → String
  | .relu => "relu" | .sigmoid => "sigmoid" | .tanh => "tanh" | .exp => "exp" | .neg => "neg"

def reduceOpStr : ReduceOp → String
  | .sum => "sum" | .max => "max" | .mean => "mean"

/-- 圖 → JSON（交給 Rust 後端）。 -/
def Graph.toJson (g : Graph) : Json := Id.run do
  let nodes := g.nodes.map fun n =>
    match n with
    | .input name shape =>
      Json.mkObj [("kind", Lean.toJson "input"), ("name", Lean.toJson name), ("shape", Lean.toJson shape)]
    | .const vals shape =>
      Json.mkObj [("kind", Lean.toJson "const"), ("values", Lean.toJson vals), ("shape", Lean.toJson shape)]
    | .bin op a b =>
      Json.mkObj [("kind", Lean.toJson "bin"), ("op", Lean.toJson (binOpStr op)),
                  ("a", Lean.toJson a), ("b", Lean.toJson b)]
    | .un op a =>
      Json.mkObj [("kind", Lean.toJson "un"), ("op", Lean.toJson (unOpStr op)), ("a", Lean.toJson a)]
    | .matmul a b =>
      Json.mkObj [("kind", Lean.toJson "matmul"), ("a", Lean.toJson a), ("b", Lean.toJson b)]
    | .reduce op a axis keepDims =>
      Json.mkObj [("kind", Lean.toJson "reduce"), ("op", Lean.toJson (reduceOpStr op)),
                  ("a", Lean.toJson a), ("axis", Lean.toJson axis), ("keep_dims", Lean.toJson keepDims)]
  Json.mkObj [("nodes", Lean.toJson nodes), ("inputs", Lean.toJson g.inputs), ("output", Lean.toJson g.output)]

end IR
