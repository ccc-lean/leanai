/-! # MPS GPU 加速（Phase 4：重用 MLR 的 MPS runtime）

透過 FFI 呼叫 MLR 的 `mlr_matmul`（底層為 MPSMatrixMultiplication），
讓 matmul 在 M3 GPU 上加速。Elementwise ops 由 Cranelift CPU JIT 處理。

需要 `sh ir/metal/build.sh` 建置 MPS runtime（macOS only）。 -/

namespace IR.Mps

/-- GPU matmul（M3 Metal Performance Shaders）。 -/
@[extern "leanai_ir_mps_matmul"]
opaque matmulFF (a b : @& ByteArray) (m n k : UInt64) : IO ByteArray

end IR.Mps
