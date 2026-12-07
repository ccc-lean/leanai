# nn

[English](README.md) | [繁體中文](README.tw.md)

A small deep-learning toolkit implemented in Lean 4, consisting of three parts:

- **tensor**: A NumPy-like multidimensional array library (broadcasting, reductions, matrix multiplication).
- **nn**: A PyTorch-like reverse-mode automatic differentiation and neural network package, including Linear layers, activation functions, loss functions, SGD/Adam, a small GPT, and **model I/O in the PyTorch `.pt` format**.
- **Examples**: Linear regression, XOR, character-level GPT, MNIST (MLP and CNN).

All numerical computation is done inside Lean, with no external numerical packages or FFI.

## Requirements

- [elan](https://github.com/leanprover/elan) (the Lean version manager)
- Lean **4.36.0** (installed automatically by `lean-toolchain`)

Install elan:

```bash
# macOS / Linux
curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh
```

On Windows, download the installer from the elan release page. After installing, reopen your terminal and confirm that `lake --version` produces output.

## Directory Layout

```
project/
├── tensor/                  # Array library (nn depends on it)
│   ├── lakefile.lean
│   ├── lean-toolchain
│   ├── Tensor.lean
│   ├── Tensor/
│   │   ├── Core.lean         # NDArray struct, indexing, reshape, map
│   │   ├── Ops.lean          # Broadcasting, elementwise ops, axis reductions, statistics
│   │   └── Linalg.lean       # matmul, dot, transpose
│   └── Demo.lean
└── nn/
    ├── lakefile.lean         # require tensor from "../tensor"
    ├── lean-toolchain
    ├── NN.lean           # Root module
    ├── NN/
    │   ├── Autograd.lean     # Computation graph, differentiable ops, backward (incl. gather)
    │   ├── Functional.lean   # mseLoss, logSoftmax, softmax, cross entropy
    │   ├── Layers.lean       # Layer, Sequential, parameter init (Xavier uniform from Tensor.Random)
    │   ├── Optim.lean        # SGD (with weight decay), minibatch training (fitMiniBatch), StepLR, predict
    │   ├── Adam.lean         # Adam/AdamW, single-step GPT training
    │   ├── PT.lean           # PyTorch .pt model files: saveParams/loadParams, Sequential.save/loadInto
    │   ├── Transformer.lean  # Small GPT (causal attention), generation
    │   ├── Text.lean         # Character vocabulary, line splitting, EOS
    │   └── MNIST.lean        # MLP/CNN models, IDX parsing, training, evaluation
    ├── Demo.lean             # Linear regression, XOR, gradient check
    ├── GptMain.lean           # Executable gpt: character-level GPT
    ├── MnistMain.lean        # Executable mnist: MNIST
    ├── input.txt             # GPT training corpus (147 lines of short Chinese sentences)
    └── data/                 # The four IDX files for MNIST (uncompressed)
```

## Quick Start

```bash
cd nn
lake build
```

`lake build` compiles the tensor and nn libraries. The `gpt` and `mnist` executables are built automatically the first time you run `lake exe`; to pre-build them, run `lake build gpt mnist`. The first build takes a few minutes; afterwards only changed files are recompiled.

## Running the Examples

### 1. tensor Array Demo

```bash
cd tensor
lake env lean Demo.lean
```

Covers shapes, sums, axis sums, transpose, matrix multiplication, broadcast addition, mean, and square root.

### 2. nn Autodiff and Training Demo

```bash
cd nn
lake env lean Demo.lean
```

This demo runs through the interpreter and takes about 20 seconds. It includes:

- Linear regression: trains a Linear layer on data from `y = 2x + 1`.
- XOR: an MLP with a tanh hidden layer and a sigmoid output learns XOR.
- Gradient check: `y = (x·w)²` with `x = [1, 2]`, `w = [3, 4]`; the hand-computed `dL/dw` is `[22, 44]`.

### 2b. Model File I/O (PyTorch `.pt` Format)

```bash
cd nn
lake env lean --run tests/Check.lean     # Save/load roundtrip (incl. ZIP/pickle unit tests)
python3 tests/pt_cross.py && lake env lean --run tests/LoadTorch.lean
                                         # Two-way interop with torch.save/torch.load (requires pip install torch)
```

```lean
import NN
open NN

-- Whole model: keys "0.weight", "0.bias", "2.weight"… (linear layer indices)
m.save "/tmp/model.pt"
let m2 ← m.loadInto "/tmp/model.pt"

-- Custom key names (matching the state_dict keys of a PyTorch model):
saveParams "/tmp/model.pt" #["layer.weight", "layer.bias"] params
let loaded ← loadParams "/tmp/model.pt"   -- List (String × NDArray Float)
```

The format is the zip+pickle (protocol 2) of `torch.save(state_dict, ...)`: the Lean side writes float32
(rounded to hardware precision via `Float.toFloat32`), and reading float32 automatically promotes it to float64.
DoubleStorage and views with non-contiguous strides are supported. It interoperates both ways with
PyTorch (≥1.6) and has been verified against torch 2.12.

### 3. Character-level GPT (`gpt`)

```bash
cd nn
lake exe gpt input.txt 4000
```

The arguments are, in order, the corpus path (default `input.txt`) and the number of training steps (default `5000`).

The model configuration is: embedding dimension 16, single-head causal attention, MLP hidden size 32, a single Transformer block, Adam (learning rate 0.01). Each training line is terminated with a newline character `\n` acting as the end-of-sentence token (EOS); generation stops when it emits `\n`, producing at most 40 characters.

To use your own corpus, just replace `input.txt` with one sentence per line.

### 4. MNIST (`mnist`)

```bash
cd nn
lake exe mnist mlp 1000 60000     # MLP, 1000 steps, all 60000 training samples
lake exe mnist cnn 1000 10000     # CNN, 1000 steps, 10000 training samples
```

The arguments are, in order, the model (`mlp` or `cnn`), the number of training steps, and the number of training samples. The defaults are `mlp`, 1000 steps, and 60000 samples.

- MLP: 784 → 64 → 10, ReLU.
- CNN: 3×3 convolution (8 filters) → ReLU → 2×2 average pooling → fully connected layer to 10 classes.
- Batch size 32, Adam with learning rate 0.002.
- Evaluation uses the first 1000 test samples.

Each CNN step is roughly 3× slower than an MLP step; a full 1000-step CNN run takes about 10 minutes. Try fewer steps or samples first.

## Results

The numbers below were recorded from actual runs on a Linux container with Lean 4.36.0 (not macOS). Your numbers will differ slightly.

### tensor Demo

```
{ shape := #[2, 3], data := #[1, 2, 3, 4, 5, 6] }
#[2, 3]
21
some { shape := #[3], data := #[5, 7, 9] }        -- 軸 0 加總
some { shape := #[2], data := #[6, 15] }          -- 軸 1 加總
some { shape := #[3, 2], data := #[1, 4, 2, 5, 3, 6] }   -- 轉置
some { shape := #[2, 2], data := #[14, 32, 32, 77] }     -- 矩陣乘法
some { shape := #[2, 3], data := #[11, 12, 13, 14, 15, 16] }  -- 廣播加 10
2.500000                                          -- 平均值
#[1.000000, 1.414214, 1.732051, 2.000000]         -- 開根號
```

All of the results above match hand calculations.

### nn Demo (Demo.lean)

| Item | Result |
|---|---|
| Linear regression (500 steps, lr 0.05) final loss | 0.000000, learns w = 2, b = 1 |
| XOR (3000 steps, lr 0.5) final loss | 0.000421 |
| XOR predictions (inputs `00, 01, 10, 11`) | 0.011, 0.979, 0.979, 0.025 |
| Gradient check `dL/dw` | `[22.0, 44.0]`, matches hand calculation |

### Character-level GPT (`lake exe gpt input.txt 4000`)

Corpus: 147 lines, vocabulary size 96 (including `\n`), context length 9.

| Steps | Loss |
|---|---|
| 500 | 3.978901 |
| 1000 | 1.323392 |
| 1500 | 1.186562 |
| 2000 | 1.116448 |
| 2500 | 1.314366 |
| 3000 | 1.110400 |
| 3500 | 0.821261 |
| 4000 | 0.900575 |

On a single-line corpus the loss fluctuates noticeably from step to step; non-monotonic decrease is normal. Generated text (fixed random seed per prompt, sampled):

```
小貓 → 小貓吃了肉
我 → 我喜歡小魚
天上 → 天上有大狗
今天 → 今天很開陽看游
小鳥 → 小鳥吃了蟲
```

Sentences stop at the EOS token; the sentence patterns and vocabulary come from the corpus, but the semantics are not yet coherent, which is expected for a model and dataset this small.

### MNIST (`lake exe mnist`)

| Model | Steps | Training samples | Loss (last logged) | Test accuracy (first 1000) | Per step |
|---|---|---|---|---|---|
| MLP | 200 | 10000 | 0.474774 (step 200) | **86.5%** | 0.17 s |
| CNN | 50 | 10000 | — | **81.0%** | 0.6 s |
| CNN | 300 | 10000 | 0.293057 (step 300) | **89.6%** | 0.6 s |

CNN loss log: 0.890632 at step 100, 0.515743 at step 200, and 0.293057 at step 300.

These are short experiments; a full run of 1000 steps or 60000 samples should reach higher accuracy, but I have not actually run it.

## Implementation Notes

- **Autodiff**: Every forward pass builds a computation graph (tape); `backward` walks it backward from a scalar loss and accumulates gradients. Gradients of broadcast operations are automatically reduced back to the original shape.
- **Convolution**: There is no separate convolution op. Both im2col and pooling are implemented with `gather` (flat-index gathering), whose backward is a scatter-add.
- **Attention**: The causal mask is a constant matrix of -1e9 added to the scores; softmax uses the numerically stable form that subtracts the row maximum.
- **Positional encoding**: Implemented by selecting slices of a matrix, so the sequence length can be shorter than `ctx`.
- **Cross-version compatibility**: Avoids APIs such as `String.trim` and `String.mk` that were renamed or deprecated in Lean 4.36.

## Known Limitations

- The GPT has a single layer with single-head attention, no LayerNorm, no Dropout, and no batch training; each step processes a single corpus line.
- The MNIST CNN has only one convolution layer and no batch normalization.
- All array operations are naive (boxed `Float`, per-element index computation) and are far slower than PyTorch or NumPy; suited for learning and small models.
- No GPU support and no concurrent I/O.

## Troubleshooting

- **`no configuration file ... lakefile`**: `lake` must be run from the `nn/` directory (the one containing `lakefile.lean`), not from a deeper subdirectory.
- **tensor not found**: `tensor/` must sit at the same level as `nn/`.
- **`lake exe mnist` cannot find files**: The command must be run from the `nn/` directory, because the program reads from the relative path `data/...`.
- **Version errors**: Confirm `lean --version` reports 4.36.0; the `lean-toolchain` file should contain `leanprover/lean4:v4.36.0`.
- **Manifest warning from `lake build`**: `warning: ... ignoring missing manifest` does not affect compilation and can be ignored.
