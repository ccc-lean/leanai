# ir: Compilable Tensor-Program IR with Accelerated Backends

[English](README.md) | [繁體中文](README.tw.md)

`ir` is the acceleration layer of `leanai`: a tensor-program representation you can *compile* — to native code (Cranelift JIT), to the GPU (Apple Metal / MPS), or to text IR (LLVM `.ll`) — instead of interpreting it op by op. It has zero dependencies on other `leanai` packages.

## Modules and Features

| Module | Contents |
|---|---|
| `IR.Tensor` | continuous f32 tensor (shape + row-major data): indexing, strides, `map1`/`map2`, `matmul`, axis reductions |
| `IR.Graph` | SSA graph: `input`/`const`/`bin`/`un`/`matmul`/`reduce` nodes, shape inference, validator |
| `IR.Eval` | pure-Lean reference evaluator (semantics oracle for every backend) |
| `IR.Json` | graph ↔ JSON serialization (the wire protocol for the Rust backends) |
| `IR.Jit` | Cranelift CPU JIT: elementwise kernels compiled to native machine code (`IR.Jit.runBin`/`runUn`; add/sub/mul/div, relu/sigmoid/tanh/exp/neg) |
| `IR.Mps` | Apple MPS GPU matmul (`IR.Mps.matmulFF`) — Metal Performance Shaders on M1–M3, dlsym-based framework loading, dedicated pthread isolation |
| `IR.LLVM` | LLVM IR text emission: elementwise straight-line code + matmul calls to `@mlr_matmul`; verified with `llc` (AArch64) |

## Acceleration Backends

```sh
sh ir/build.sh        # builds both backends (Rust/Cargo + clang for the Metal part)
lake build irtest && ./.lake/build/bin/irtest   # 11 tests, all green
```

| Backend | Used for | Notes |
|---|---|---|
| Cranelift JIT (Rust, `ir/rs`) | elementwise ops | always on; falls back to pure Lean if unavailable |
| MPS GPU (Obj-C++, `ir/metal`) | matmul when `m·n·k ≥ threshold` | macOS only; `-Wl,-undefined,dynamic_lookup` + dlsym loading |
| LLVM `.ll` text | AOT compilation via `llc`/`lli` | needs an LLVM toolchain at use time |

Linking note: `irtest`-style executables link with
`-Lir/rs/target/release -lleanai_ir -Lir/metal/build -lleanai_ir_mps -Wl,-undefined,dynamic_lookup`
(Lean's bundled lld cannot parse macOS framework TBDs; the Metal runtime resolves frameworks itself).

## Usage Examples

```lean
import IR
open IR

-- 建圖：relu(x·B + C)
def g : Graph :=
  { nodes := #[
      .input "x" #[2, 2],
      .const #[1.0, 0.0, 0.0, 1.0] #[2, 2],
      .matmul 0 1,
      .const #[0.5, 0.0, 0.0, -0.5] #[2, 2],
      .bin .add 2 3,
      .un .relu 4 ],
    inputs := #["x"],
    output := 5 }

#eval g.eval #[Tensor.mk #[2, 2] #[1.0, 2.0, 3.0, 4.0]]   -- 參考求值
#eval g.toJson                                            -- 給 Rust 後端的協定
#eval g.toLLVM                                            -- .ll 文字
```

For neural networks built on these backends, see [`model/irnn/`](../model/irnn/README.md).
