import IR.Tensor
import IR.Graph
import IR.Eval
import IR.Json
import IR.Jit
import IR.Mps
import IR.LLVM

/-! # ir：可編譯的張量程式圖（加速層的前端）

在 Lean 端定義 SSA 形式的張量程式圖（Node/Graph/形狀推導/驗證器/參考求值器），
序列化為 JSON 後交給 Rust 後端編譯與執行。後端可互換：

- Cranelift：CPU JIT（AArch64/x64 機器碼）
- wgpu：WebGPU compute shader（M3 上後端為 Metal）
- MLIR + MPS：MLR 架構的 MLIR 文件管線，runtime 有 CPU 與 Metal Performance
  Shaders 兩個可互換的後端（見 roadmap6 第四階段）

各後端的結果必須與 `Graph.eval`（純 Lean 參考求值器）在浮點容差內一致。
詳見 `doc/md/roadmap6_ir.md`。 -/
