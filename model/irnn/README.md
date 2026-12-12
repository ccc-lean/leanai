# irnn: An Accelerated Neural Network Library (JIT + GPU)

[English](README.md) | [繁體中文](README.tw.md)

`irnn` is a neural network library built on `ir/`'s compiled backends — the accelerated sibling of `model/nn/`. It keeps the same tape-autograd design, but every hot op is dispatched to a compiled kernel:

| Op | Backend |
|---|---|
| element-wise (`add`/`sub`/`mul`/`div`, `relu`/`sigmoid`/`tanh`/`exp`/`neg`) | **Cranelift CPU JIT** (native AArch64/x64 machine code) |
| `matmul` (large) | **Apple MPS GPU** (Metal Performance Shaders, M1–M3) |
| `matmul` (small) | CPU reference (avoids per-call GPU overhead) |
| fallback | pure-Lean reference — always available if a backend fails |

`model/nn/` remains the CPU-only, pure-Lean library and has **no dependency on `ir/` or `model/irnn/`**. Use `irnn` when you want the same workflow with hardware acceleration.

## Modules and Features

| Module | Contents |
|---|---|
| `IRNN.Base` | broadcast (NumPy rules), `transposeT`, `unbroadcast`, xorshift RNG (`randTensor`, `uniform`, `bernoulliMask`, `randPerm`, `nextBounded`), backend dispatch (`binAccel`/`unAccel`/`matmulAccel`, GPU size threshold `setGpuThreshold`) |
| `IRNN.Autograd` | tape autograd on continuous f32 tensors: accelerated elementwise & matmul forward, `logV`/`transposeV`/`reshapeV`/`gatherV` (im2col-capable), reverse-mode `backwardTape`, `paramGrads` |
| `IRNN.Func` | `logSoftmax`/`softmaxV`, `mseLoss`, `crossEntropyLoss` (numerically stabilized) |
| `IRNN.Layers` | `Linear` (Glorot init, weights in `IO.Ref`), `mlpV`, `mse` loss |
| `IRNN.Optim` | `sgdStep`, `Adam` (bias-corrected), list-based `adamStep`/`adamStepWd` (AdamW), `AdamCfg`, `trainStep`, `evalLoss` |
| `IRNN.Seq` | `Layer`/`Sequential` (like `torch.nn.Sequential`), `sgdUpdateWd`, `fit`/`fitMiniBatch` (shuffled batches, reproducible), inverted `dropoutMask`/`dropoutVar`, `stepLR` scheduler |
| `IRNN.Transformer` | small GPT: embedding + positional encoding, single-head causal self-attention, FFN, `gptLogits`/`gptLossGraph`, autoregressive `generate` |
| `Data.Text` | character-level `Vocab`, `buildVocab`, corpus helpers (in `data/`) |
| `IRNN.Checkpoint` | GPT checkpoint save/load (custom binary format, IEEE 754-exact floats) |
| `IRNN.MNIST` | `mlpModel` (784→H→10) & `cnnModel` (3×3 conv via im2col + 2×2 avg-pool), batched training with Adam, test-set accuracy |

## Examples (full parity with `model/nn/`)

| Executable | Contents | Sample result |
|---|---|---|
| `lake exe irnndemo` | linear regression, XOR (SGD + AdamW), autodiff, minibatch training, StepLR/weight-decay/dropout checks | every expected value matches |
| `lake exe irnnmnist [mlp\|cnn] [steps] [n]` | MNIST MLP (784→64→10) and CNN (3×3 conv + pooling) trained with Adam | MLP 89.6% / CNN 87.2% after only 400/200 steps |
| `lake exe irnngpt data/corpus/gpt-zh.txt 3000` | char-level GPT training on the corpus, checkpoint save + byte-identical reload, generation | loss 3.7 → 1.0; generates coherent completions |

Inline usage:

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
.lake/build/bin/irnntest   # 11 tests: JIT/GPU correctness, broadcast,
                           # gradient checks (MLP / cross-entropy / gather),
                           # XOR training, SGD, checkpoint round-trip
```

GPU is used automatically when `m·n·k ≥ 16384`; tune with `IRNN.setGpuThreshold`.
MNIST data files live in `data/mnist` (run `sh data/mnist/download.sh` if missing) (pass a directory as 4th argument to override).

## AlphaZero (Connect 4)

`IRNN.AZ` is a game-independent AlphaZero framework (`IRNN/AlphaZero.lean`, `IRNN/AlphaZeroTrain.lean`):
PUCT MCTS with Dirichlet root noise, self-play with symmetry augmentation, a policy/value MLP
on IRNN autograd, replay buffer, Adam, and evaluation against a random player.
`IRNN.Connect4` implements the game (7×6 gravity board) as an instance of `AZ.Game`.

```sh
lake build irnnconnect4
.lake/build/bin/irnnconnect4 selftest                       # rules, MCTS immediate win, loss decrease
.lake/build/bin/irnnconnect4 train --minutes 10                # train for 10 minutes (saves model/weights/c4_az.bin)
.lake/build/bin/irnnconnect4 train --resume --minutes 60       # continue from the checkpoint for 60 more minutes
.lake/build/bin/irnnconnect4 eval model/weights/c4_az.bin            # win/draw/loss vs random player
.lake/build/bin/irnnconnect4 play model/weights/c4_az.bin            # you (X, first) vs the AI (O)
```

The network is a residual CNN (3×3 convolutions via im2col + matmul, `IRNN/Conv.lean`), like the
reference project but smaller by default (32 filters, 2 blocks; `--filters`/`--blocks` to change).

`train` options: `--minutes M` (wall-clock budget for this run; self-play stops early when time is up,
the current round still trains and is saved), `--iters N` (round limit, used when `--minutes` is absent),
`--resume` (continue from `--out`, default `model/weights/c4_az.bin`: network, Adam state, replay buffer and round
count are all restored). Without `--resume`, an existing `--out` file is never overwritten.

Checkpoints: `IRNAZ003` (network + training state, used by `--resume`) or `IRNAZ002` (network only).
Both load for `eval`/`play`. Not PyTorch `.pt`.
