# leanai: Numerical Computing, Statistics, Matrices, Neural Networks, Machine Learning, and Plotting in Lean

[English](README.md) | [繁體中文](README.tw.md)

[![CI/CD](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml/badge.svg)](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml)

`leanai` consists of nine sub-packages: `lib` (general utilities, including complex numbers), `tensor` (arrays), `nn` (neural networks), `rstat` (probability & statistics), `rplot` (plotting), `ml` (machine learning), and `world` (reinforcement-learning environments).

All computation is done in Lean. The repository is a monorepo: the root directory is a single Lake package `leanai` that declares one `lean_lib` per sub-package (via `srcDir`), and provides the entry module `Leanai.lean` (`import Leanai` brings in everything at once, including the agent). This means downstream projects only ever `require leanai` — no package-name collisions. The folders and namespaces are:

| Package | Description | Details |
|---|---|---|
| `lib/` | General utilities: PCG32 reproducible RNG (`Lib.Rng`), minimal ZIP I/O (`Lib.Zip`, used by nn's `.pt` support), complex numbers (`Lib.Complex`); shared by tensor/rstat/ml | [`lib/README.md`](lib/README.md) |
| `tensor/` | NumPy-like multi-dimensional array library: broadcasting, axis reductions, slicing and shape ops, zero-copy views, matmul, determinant, inverse, linear systems, Cholesky, QR/LU/SVD/eigendecomposition (complex included), tensordot/einsum, autodiff, sparse matrices (CSR), FFT/convolution/integration/distances/polynomials, random arrays (`rand`/`randn`/`randPerm`/initializers) | [`tensor/README.md`](tensor/README.md) |
| `nn/` | PyTorch-like autodiff and neural-network package: Linear, Adam, a small GPT, MNIST (MLP & CNN), and PyTorch `.pt` model-file I/O (bidirectional interop) | [`nn/README.md`](nn/README.md) |
| `rstat/` | R-like probability & statistics library: d/p/q/r for 15+ distributions, descriptive statistics, `t.test`, binom/prop/chisq/var/cor/wilcox/ks/anova tests, `lm` statistical inference, PCA, Mahalanobis distance, reproducible sampling | [`rstat/README.md`](rstat/README.md) |
| `rplot/` | SVG plotting library styled after R base graphics: plot, lines, points, abline, hist, barplot, boxplot; `showPlots` starts a local HTTP server and displays plots in the browser (GUI) | [`rplot/README.md`](rplot/README.md) |
| `ml/` | scikit-learn-like machine-learning package: regression, logistic regression, kNN, decision trees, k-means, preprocessing and metrics; `ML.Plot` renders results in the browser via rplot | [`ml/README.md`](ml/README.md) |
| `leanweb/` | Vendored [LeanWeb](https://github.com/ccc-lean/leanweb) framework: HTTP/1.1 + WebSocket server used by world's browser animation; part of leanai under MIT | [`leanweb/README.md`](leanweb/README.md) |
| `agent/` | A Claude Code / opencode-style coding agent in pure Lean: OpenAI-compatible chat completions over HTTPS (NVIDIA `z-ai/glm-5.3-flash`, MiniMax `MiniMax-M3`; keys via `NVIDIA_API_KEY`/`MINIMAX_API_KEY`), tool use (bash/read/write/list_dir) with confirmation, REPL and one-shot modes | [`agent/README.md`](agent/README.md) |
| `db/` | SQLAlchemy-style database package: `Table`/`Column` DSL, parameterized queries, transactions; Rust (sqlx + tokio) driver via C-ABI FFI — SQLite today (bundled), PostgreSQL next | [`db/README.md`](db/README.md) |
| `world/` | Python-gym-like reinforcement-learning environments: FrozenLake and CartPole each have a standalone executable whose `render_mode` is chosen on the command line (`ansi` terminal text animation, `human` browser animation via the vendored `leanweb/` LeanWeb package + WebSocket, `none` summary only) | [`world/README.md`](world/README.md) |

`lib` has no dependencies and can be used standalone. `nn` depends on `tensor` via `require tensor from "../tensor"`; `tensor` depends on `lib` (the RNG core for `Tensor.Random`, complex numbers for `eigC`); `rstat` depends on `tensor` (matrix ops) and `lib` (RNG, sampling); `rplot` depends on `rstat`; `ml` depends on `lib`, `tensor`, `rstat`, and `rplot`; `world` depends on `leanweb` (the LeanWeb framework vendored into `leanweb/`, MIT; its Rust TLS backend is only needed for linking executables, built with `sh leanweb/tls/build.sh`). All of these folders must therefore sit side by side. The root `lake-manifest.json` records these local dependencies and must be committed to Git.

Naming convention: sub-package folders, Lake packages, and Lean namespaces no longer carry a `lean` suffix:

| Sub-package | Folder / package | Lean namespace (import name) |
|---|---|---|
| General utilities | `lib` | `Lib` (complex numbers remain under the `Complex` namespace in `Lib.Complex`) |
| Arrays | `tensor` | `Tensor` |
| Neural networks | `nn` | `NN` |
| Probability & statistics | `rstat` | `RStat` |
| Plotting | `rplot` | `RPlot` (the plot structure type is `Plot`) |
| Machine learning | `ml` | `ML` |
| RL environments | `world` | `World` |

## Directory Layout

```
(root)
├── lakefile.lean           # single package 'leanai': one lean_lib per sub-directory (srcDir)
├── lean-toolchain          # leanprover/lean4:v4.36.0
├── Leanai.lean             # entry point: imports Lib / Tensor / Complex / NN / RStat / RPlot / ML / World
├── README.md               # this file
├── lib/                    # general utilities (PCG32 RNG, ZIP, complex numbers); sources in Lib/
│   ├── Lib.lean
│   ├── Lib/                # Rng.lean, Zip.lean, Complex.lean (moved in from the former complex/)
│   ├── RngDemo.lean
│   ├── ZipDemo.lean
│   └── ComplexDemo.lean
├── tensor/                 # array library
│   ├── Tensor.lean
│   ├── Tensor/             # Core, Ops, Linalg, Shape, UFunc, Matrix, Decomp, CMatrix, Numerics, AutoDiff, Sparse, View, Random
│   └── Demo.lean
├── nn/                     # autodiff, neural networks, examples
│   ├── README.md           # full nn documentation and training results
│   ├── NN/                 # library sources
│   ├── Demo.lean           # linear regression, XOR, gradient check
│   ├── GptMain.lean        # gpt executable: character-level GPT
│   ├── MnistMain.lean      # mnist executable: MNIST (MLP/CNN)
│   ├── input.txt           # GPT training corpus
│   └── data/               # MNIST IDX data files
├── rstat/                  # probability & statistics (R-style API, depends on tensor and lib)
│   ├── README.md
│   ├── RStat/              # Special, Descriptive, Format, Htest, Dist, Tests, Lm, Multivar, Scaler
│   ├── tests/              # validation against SciPy (207 checks)
│   └── Demo.lean
├── rplot/                  # SVG plotting (R-style API, depends on rstat)
│   ├── README.md
│   ├── RPlot/              # Core, Render, Api, Server (browser GUI)
│   ├── examples/           # Demo.lean (SVG files), GuiDemo.lean (GUI), generated SVG samples
│   └── tests/
├── ml/                     # machine learning (scikit-learn-style API, depends on lib, tensor, rstat, rplot)
│   ├── README.md
│   ├── ML/                 # Datasets, Metrics, Preprocess, LinearModel, Neighbors, Tree, Cluster, NaiveBayes, Svm, Forest, Plot
│   ├── tests/Check.lean    # 12 structural tests
│   ├── Demo.lean           # terminal demo
│   └── PlotDemo.lean       # plots training results in the browser
└── world/                  # RL environments (gym-style API, text rendering)
    ├── README.md
    ├── World/              # FrozenLake, CartPole, Env (render_mode), WebAnim (presentation helpers)
    ├── Demo.lean           # text demo (routes, slipping, balancing, render_mode)
    ├── FrozenLakeMain.lean # frozenlake executable: ansi/human/none (exe root must be outside the lib)
    ├── CartPoleMain.lean   # cartpole executable: ansi/human/none
    └── Main.lean           # world executable: random-policy simulation

├── leanweb/                # vendored LeanWeb web framework (WebSocket animation; MIT)
    ├── LeanWeb/            # HTTP/1.1 + WebSocket server, Rust-backed TLS
    ├── lakefile.lean       # unused remnants removed; the lib is declared in the root lakefile
    └── tls/                # Rust TLS backend (build with `sh tls/build.sh`; only executables need it)
```

## Requirements

- [elan](https://github.com/leanprover/elan), the Lean version manager.
- Lean **4.36.0**, installed automatically from the root `lean-toolchain`; no manual setup needed.

```bash
# Install elan (macOS / Linux)
curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh
```

Reopen your terminal afterwards and confirm that `lake --version` works.

## Quick Start

```bash
lake build                        # at the repo root: builds all sub-packages and the Leanai entry module
```

The first `lake build` takes a few minutes; subsequent builds only recompile changed files.

Once built, `import Leanai` in any Lean file gives you all eight packages; you can also import just one of `Lib`, `Tensor`, `NN`, `RStat`, `RPlot`, `ML`, `World`.

## Example Commands

Run these from the repository root (Lake resolves modules and executables of sub-packages in the workspace automatically); examples marked `cd` read/write files via relative paths, so switch into that sub-package folder first.

| Example | Command | Approx. time |
|---|---|---|
| tensor array ops | `lake env lean --run tensor/Demo.lean` | seconds |
| lib RNG demo | `lake env lean --run lib/RngDemo.lean` | seconds |
| lib ZIP demo | `lake env lean --run lib/ZipDemo.lean` | seconds |
| lib complex numbers | `lake env lean lib/ComplexDemo.lean` | seconds |
| nn autodiff & XOR | `lake env lean nn/Demo.lean` | ~20 s |
| rstat descriptive stats & t-test | `lake env lean --run rstat/Demo.lean` | ~20 s |
| rplot plotting demo | `lake env lean --run rplot/examples/Demo.lean` | seconds |
| rplot browser GUI | `lake env lean --run rplot/examples/GuiDemo.lean` (Ctrl-C to exit) | seconds |
| ml machine-learning demo | `lake env lean --run ml/Demo.lean` | seconds |
| ml plotting (browser) | `lake env lean --run ml/PlotDemo.lean` (Ctrl-C to exit) | seconds |
| ml structural tests | `lake env lean --run ml/tests/Check.lean` | seconds |
| world text-environment demo | `lake env lean world/Demo.lean` | seconds |
| world random-policy simulation | `lake exe world 5` | seconds |
| db demo (SQLite in memory) | `lake build dbtest dbdemo && ./.lake/build/bin/dbdemo` | seconds |
| db tests (10 checks) | `sh db/build.sh && lake build dbtest && ./.lake/build/bin/dbtest` | seconds |
| coding agent (one-shot, needs API key) | `lake exe agent "列出 agent/ 目錄"` | seconds–minutes |
| coding agent REPL | `lake exe agent` (env keys required) | interactive |
| character-level GPT | `lake exe gpt nn/input.txt 4000` | ~1 min |
| MNIST (MLP) | `lake exe mnist mlp 1000 60000` | ~3 min |
| MNIST (CNN) | `lake exe mnist cnn 1000 10000` | ~10 min |

For parameters, expected outputs, and measured training results of each example, see [`nn/README.md`](nn/README.md).

## Key Results

- **tensor**: array results match hand calculations; matrix features (det = 10, `inv @ A = I`, `solve` → (0.1, 0.3), Cholesky LLᵀ reconstruction, dominant eigenvalue 5 with eigenvector (0.894, 0.447)) all verified. Decompositions: QR with orthogonal Q and QR = A, LU with PA = LU, Jacobi eigendecomposition reconstructing the matrix, SVD with UΣVᵀ reconstruction, general eigenvalues [5, 2] with A v = λ v; complex eigendecomposition (Wilkinson-shifted QR) gives conjugate eigenvalues ±i for a rotation matrix with A v = λ v.
- **lib complex numbers** (`Lib.Complex`): arithmetic, conjugate, modulus, argument, Euler's formula `exp(iπ) ≈ -1`, principal square root of negative reals `sqrt(-1) = i`, polar conversions — all match hand calculations.
- **nn linear regression**: learns `y = 2x + 1` with loss 0.000000.
- **nn XOR**: loss 0.000421, predictions correct.
- **character-level GPT**: after 4000 steps generates short Chinese sentences ending in a newline, with phrasing from the corpus.
- **MNIST**: MLP 86.5% test accuracy after 200 steps; CNN 89.6% after 300 steps (first 1000 test images).
- **rplot**: SVGs for five plot types (scatter, line, histogram, barplot, boxplot) generated and visually inspected; all 5 structural tests pass.
- **rstat**: `t.test` statistic/df/p-value/confidence interval plus d/p/q functions of 15 continuous and discrete distributions (normal, t, chi-squared, F, exponential, uniform, gamma, Beta, Weibull, logistic, Cauchy, binomial, Poisson, geometric, negative binomial) all match SciPy on 117 checks (relative error ≤ 1e-7); `r*` random functions have sample means/standard deviations matching theory.
- **ml**: linear regression recovers y = 2x + 1 (R² 0.9988), logistic regression reaches 100% training accuracy on separable data, k-means separates two clusters correctly; all 12 structural tests pass.
- **world**: the FrozenLake success route reaches the goal for reward 1.0 and the failure route correctly falls into a hole; the cart-pole with constant force ends in ~9 steps while the balancing policy survives all 500 steps (total reward 500) — consistent with gym CartPole-v1's Euler discretization.

These numbers were produced by actually running Lean 4.36.0 in a Linux container; your machine may differ slightly.

## Known Limitations

The feature roadmap of tensor relative to NumPy/SciPy (fully completed) is in [`doc/roadmap1_tensor.md`](doc/roadmap1_tensor.md); the rstat roadmap (including the ml migration plan, fully completed) is in [`doc/roadmap2_rstat.md`](doc/roadmap2_rstat.md); the rplot roadmap (phases 1–4 complete) is in [`doc/roadmap3_rplot.md`](doc/roadmap3_rplot.md); the ml roadmap (sklearn-style datasets and classic methods) is in [`doc/roadmap4_ml.md`](doc/roadmap4_ml.md).

- All array operations are naive implementations, far slower than PyTorch or NumPy — suitable for learning and small models.
- The GPT is single-layer, single-head attention, without LayerNorm or Dropout, and no batch training.
- The CNN has a single convolution layer, without batch normalization.
- No GPU support.
- rstat currently implements only `t.test`; no other tests or formula interface; the `r*` random functions use `IO.rand` and have no `set.seed`.
- ml algorithms are naive implementations (decision trees scan candidate thresholds, kNN compares everything, k-means lacks k-means++), suitable for learning and small datasets.

## Troubleshooting

- **`no configuration file ... lakefile`**: `lake` must be run at the repository root (the single package).
- **tensor not found**: make sure `tensor/` and `nn/` are side by side and that you ran `lake update` at the root to generate `lake-manifest.json`.
- **`lake exe mnist` file not found**: run it inside `nn/`; the program reads `data/` via a relative path.
- **Version errors**: confirm `lean --version` is 4.36.0.
- **rstat's `tests/run_check.sh`**: requires `pip install scipy`.
- **`ignoring missing manifest` warnings**: harmless for compilation; can be ignored.

For more, see [`nn/README.md`](nn/README.md) (neural networks and training results) and [`ml/README.md`](ml/README.md) (machine learning).
