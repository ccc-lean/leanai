# irnn: An Accelerated Neural Network Library (JIT + GPU)

[English](README.md) | [繁體中文](README.tw.md)

`irnn` is a neural network library built on `ir/`'s compiled backends — the accelerated sibling of `nn/`. It keeps the same tape-autograd design, but every hot op is dispatched to a compiled kernel:

| Op | Backend |
|---|---|
| element-wise (`add`/`sub`/`mul`/`div`, `relu`/`sigmoid`/`tanh`/`exp`/`neg`) | **Cranelift CPU JIT** (native AArch64/x64 machine code) |
| `matmul` (large) | **Apple MPS GPU** (Metal Performance Shaders, M1–M3) |
| `matmul` (small) | CPU reference (avoids per-call GPU overhead) |
| fallback | pure-Lean reference — always available if a backend fails |

`nn/` remains the CPU-only, pure-Lean library and has **no dependency on `ir/` or `irnn/`**. Use `irnn` when you want the same workflow with hardware acceleration.

## Modules and Features

| Module | Contents |
|---|---|
| `IRNN.Base` | broadcast (NumPy rules), `transposeT`, `unbroadcast`, xorshift RNG (`randTensor`), backend dispatch (`binAccel`/`unAccel`/`matmulAccel`, GPU size threshold `setGpuThreshold`) |
| `IRNN.Autograd` | tape autograd on continuous f32 tensors: `inputV`/`paramV`, accelerated `addV`…`matmulV`, `reluV`…`negV`, `sumV`/`sumAxisV`/`scaleV`/`meanV`, reverse-mode `backwardTape` (matmul grads also dispatched to GPU/CPU) |
| `IRNN.Layers` | `Linear` (Glorot init, weights in `IO.Ref`), `mlpV`, `mse` loss |
| `IRNN.Optim` | `sgdStep`, `Adam` (bias-corrected), `trainStep` (build → forward → backward → update), `evalLoss` |

## Usage Examples

```lean
import IRNN
open IRNN IR

-- XOR：MLP 2→8→1，tanh 隱藏層，Adam
let X : IR.Tensor := { shape := #[4, 2], data := #[0, 0, 0, 1, 1, 0, 1, 1] }
let Y : IR.Tensor := { shape := #[4, 1], data := #[0, 1, 1, 0] }
let l1 ← IRNN.Linear.create 2 8 7
let l2 ← IRNN.Linear.create 8 1 8
let opt ← Adam.create 0.05

for _ in [0:3000] do
  let _ ← trainStep #[l1, l2] tanhV X Y (Adam.update opt #[l1, l2])
```

Every `trainStep` rebuilds the tape, runs the forward pass through the JIT/GPU
backends, backpropagates on the tape, and applies the optimizer update to the
layers' weight refs.

## Building

The accelerated backends are built once from the repo root:

```sh
sh ir/build.sh   # Cranelift CPU JIT + Metal MPS runtime
lake build irnntest
.lake/build/bin/irnntest   # 8 tests: JIT/GPU correctness, broadcast,
                           # numerical gradient check, XOR training, SGD
```

GPU is used automatically when `m·n·k ≥ 16384`; tune with `IRNN.setGpuThreshold`.
