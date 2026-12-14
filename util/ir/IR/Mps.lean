/-! # MPS GPU 加速（Phase 4：重用 MLR 的 MPS runtime）

透過 FFI 呼叫 MLR 的 `mlr_matmul`（底層為 MPSMatrixMultiplication），
讓 matmul 在 M3 GPU 上加速。Elementwise ops 由 Cranelift CPU JIT 處理。

需要 `sh ir/metal/build.sh` 建置 MPS runtime（macOS only）。
非 macOS（如 Linux）時，同一 FFI 符號由 ir/cpu 的 CPU 後端提供
（`sh ir/cpu/build.sh`），Lean 端不需分支。

roadmap8 #1：persistent buffer handle API（決策 D1 選 (b) 明確 handle）。
權重矩陣以 `Buffer.create` 上傳一次（macOS：常駐 MTLBuffer；
Linux CPU shim：malloc 複本），之後 `Buffer.matmul` 只傳 activation，
不再每 token 以 `newBufferWithBytes` 複製整個權重矩陣。
handle 是 native registry 的索引（0 = 無效）；用完呼叫 `Buffer.free`
釋放（程序結束也會釋放，但長駐程序應明確釋放）。 -/

namespace IR.Mps

/-- GPU matmul（M3 Metal Performance Shaders）。A、B 每呼叫上傳。 -/
@[extern "leanai_ir_mps_matmul"]
opaque matmulFF (a b : @& ByteArray) (m n k : UInt64) : IO ByteArray

/-- 建立 persistent buffer：把 f32 LE bytes 複製到 native 端常駐
（macOS MTLBuffer / Linux malloc），回傳 handle id（≠ 0）。 -/
@[extern "leanai_ir_buffer_create"]
opaque bufferCreateFF (data : @& ByteArray) : IO UInt64

/-- 釋放 persistent buffer。重複釋放/無效 handle 為 no-op。 -/
@[extern "leanai_ir_buffer_free"]
opaque bufferFreeFF (handle : UInt64) : IO Unit

/-- matmul：A 取自 persistent buffer（M×K），B 每呼叫上傳（K×N）。 -/
@[extern "leanai_ir_matmul_buf"]
opaque matmulBufFF (handle : UInt64) (b : @& ByteArray)
    (m n k : UInt64) : IO ByteArray

/-- Persistent buffer handle（權重矩陣上傳一次、重複 matmul）。 -/
structure Buffer where
  id : UInt64
  bytes : Nat
deriving Repr, Inhabited

namespace Buffer

/-- 上傳 f32 LE bytes 建立常駐 buffer。 -/
def create (data : ByteArray) : IO Buffer := do
  let id ← bufferCreateFF data
  return ⟨id, data.size⟩

/-- 釋放常駐 buffer（之後不可再用此 handle）。 -/
def free (buf : Buffer) : IO Unit :=
  bufferFreeFF buf.id

/-- C(M×N) = A(M×K) · B(K×N)；A 為常駐 buffer，B 為 f32 LE bytes。 -/
def matmul (buf : Buffer) (b : ByteArray) (m n k : Nat) : IO ByteArray :=
  matmulBufFF buf.id b (UInt64.ofNat m) (UInt64.ofNat n) (UInt64.ofNat k)

end Buffer

end IR.Mps
