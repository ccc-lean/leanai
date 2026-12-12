# leanai — All-in-One AI: making Lean a general-purpose language

[English](README.md) | [繁體中文](README.tw.md)

[![CI/CD](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml/badge.svg)](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml) [![Website](https://img.shields.io/badge/website-ccc--lean.github.io/leanai-9fe8b0)](https://ccc-lean.github.io/leanai/)

🌐 **Project website**: [https://ccc-lean.github.io/leanai/](https://ccc-lean.github.io/leanai/) — vision, package guide, and quick start. 繁體中文版：[https://ccc-lean.github.io/leanai/tw/](https://ccc-lean.github.io/leanai/tw/)

## Why leanai?

Lean is famous for theorem proving and formalized mathematics. But its strict, statically-typed, total language is also an excellent foundation for **everyday computing** — the kind of work you would normally reach for Python to do: arrays and linear algebra, statistics, machine learning, deep learning, databases, web servers and clients, plotting, even AI coding assistants.

**leanai** is a batteries-included collection that pushes Lean in that direction. The name is a pun:

- **AI** = *Artificial Intelligence* — neural networks, machine learning, RL environments, and an LLM coding agent, all implemented in Lean.
- **AI** = *All in One* — one `lake build`, one `import Leanai`, and you have the whole stack. Not a math library: a general-purpose toolkit.

If you know Python, the map is straightforward:

| In the Python world | In leanai |
|---|---|
| NumPy | `tensor` |
| pandas / R | `rstat` |
| scikit-learn | `ml` |
| PyTorch (a compact taste of it) | `nn` |
| matplotlib | `rplot` |
| SQLAlchemy + sqlite3 | `db` |
| Flask / FastAPI + requests / httpx | `web` |
| gym | `world` |
| hashlib | `crypto` |
| Claude Code / opencode | `agent` |
| batteries / stdlib extras | `lib` |

Everything is implemented in Lean itself, end to end and reproducible (seeded RNG everywhere). Only two small, clearly separated native backends are used through FFI: a Rust **sqlx** driver for databases and a Rust **rustls** backend for TLS — both vendored in this repository and built on demand.

## The packages

| Package | Description | Comparable to | Details |
|---|---|---|---|
| `lib/` | General utilities: PCG32 reproducible RNG, minimal ZIP I/O, complex numbers | stdlib extras (`random`, `zipfile`, `cmath`) | [`lib/README.md`](lib/README.md) |
| `tensor/` | NumPy-like arrays: broadcasting, reductions, slicing/shape ops, zero-copy views, linalg (`det`/`inv`/`solve`/Cholesky/QR/LU/SVD/eig), tensordot/einsum, autodiff, CSR sparse, FFT/convolve/integrate, random arrays | NumPy / SciPy | [`tensor/README.md`](tensor/README.md) |
| `model/nn/` | Neural networks: tape autodiff, Linear/Adam/AdamW, dropout, minibatch training, small GPT, MNIST (MLP & CNN), PyTorch `.pt` model-file I/O (bidirectional interop) | PyTorch (compact) | [`model/nn/README.md`](model/nn/README.md) |
| `rstat/` | R-style statistics: d/p/q/r for 15+ distributions, descriptive stats, `t.test`, binom/prop/chisq/var/cor/wilcox/ks/anova, `lm` inference, PCA, Mahalanobis, reproducible sampling | R / SciPy | [`rstat/README.md`](rstat/README.md) |
| `rplot/` | SVG plotting after R base graphics: plot, lines, points, abline, hist, barplot, boxplot; browser GUI | matplotlib / R plots | [`rplot/README.md`](rplot/README.md) |
| `model/ml/` | scikit-learn-style ML: Linear/Ridge/Lasso/Logistic, kNN, trees, forests, Naive Bayes, k-means, PCA, cross-validation & grid search, datasets via `Data.Datasets` | scikit-learn | [`model/ml/README.md`](model/ml/README.md) |
| `db/` | SQLAlchemy-style database layer: `Table`/`Column` DSL, parameterized queries, transactions; SQLite today (Rust/sqlx driver), PostgreSQL next | SQLAlchemy + sqlite3 | [`db/README.md`](db/README.md) |
| `web/` | Web framework: HTTP/1.1 server (routing, middleware, static files, sessions, CORS, SSE), WebSocket, HTTPS client & crawler | Flask/FastAPI + requests | [`web/README.md`](web/README.md) |
| `crypto/` | Pure-Lean hashing and encoding: SHA-1, SHA-256/HMAC, Base64 | hashlib / base64 | [`crypto/README.md`](crypto/README.md) |
| `world/` | gym-style RL environments: FrozenLake & CartPole with `render_mode` (`ansi` text animation / `human` browser animation / `none`) | gym | [`world/README.md`](world/README.md) |
| `ir/` | Compilable tensor-program IR with accelerated backends: SSA graph, shape inference, validator, evaluator, JSON serialization; Cranelift CPU JIT (elementwise), Apple MPS GPU matmul, LLVM IR (`.ll`) emission | XLA / TVM (compact) | [`ir/README.md`](ir/README.md) |
| `model/irnn/` | Accelerated neural networks on `ir/` backends: tape autograd with Cranelift JIT elementwise + MPS GPU matmul; full `model/nn/` example parity (Sequential/fit/minibatch, dropout, AdamW, MNIST MLP & CNN, char-level GPT with checkpointing) — `model/nn/` stays pure CPU, no `ir/` dependency | PyTorch (accelerated) | [`model/irnn/README.md`](model/irnn/README.md) |
| `gui/` | Desktop GUI from Lean via Rust/Tauri + the OS WebView (WebKitGTK / WebKit): string & JSON protocols, `eval`, background work + main-thread dispatch, assets dir, custom `leanaigui://` scheme | Electron / Tauri (compact) | [`gui/README.md`](gui/README.md) |
| `model/agent/` | A Claude Code / opencode-style coding agent in pure Lean: OpenAI-compatible chat completions (NVIDIA, MiniMax), tool use (bash/read/write/list_dir) with confirmation, REPL & one-shot modes | Claude Code / opencode | [`model/agent/README.md`](model/agent/README.md) |
| `ffmpeg/` | Audio/video processing via FFmpeg/libav: probe, cut/convert, frames → tensors, audio → PCM & STFT, encode, filters, per-frame `Movie.mapFrames`, subtitle burn-in | ffmpeg-python + PyAV + moviepy | [`ffmpeg/README.md`](ffmpeg/README.md) |
| `image/` | Pure-Lean image processing (CLI `imgtool` + library): BMP/PNG/JPEG/PPM codecs, filters, Canny, color spaces | Pillow / OpenCV (compact) | [`image/README.md`](image/README.md) |
| `model/expert/` | Lean expert system (Datalog-style): backward chaining, backtracking, proof traces, user queries, and a `expert` DSL | Prolog / CLIPS (compact) | [`model/expert/README.md`](model/expert/README.md) |
| `model/pexpert/` | Probabilistic expert system: Bayesian networks with noisy-OR, variable elimination, enumeration cross-check, and a probabilistic DSL | Hugin / pgmpy (compact) | [`model/pexpert/README.md`](model/pexpert/README.md) |

## How it fits together

The repository is a monorepo with a **single Lake package `leanai`** that declares one `lean_lib` per sub-package (via `srcDir`), plus the entry module `Leanai.lean` — `import Leanai` brings in the entire stack. Downstream projects only ever `require leanai`, so there are no package-name collisions.

```mermaid
graph LR
    crypto["crypto"] --> web
    lib["lib"] --> tensor["tensor"]
    lib --> db["db (Rust/sqlx)"]
    tensor --> nn["nn (also uses lib)"]
    tensor --> rstat["rstat"]
    lib --> rstat
    rstat --> rplot["rplot"]
    rplot --> ml["ml"]
    web["web (Rust TLS)"] --> world["world (browser animation)"]
    web --> agent["agent (HTTPS client)"]
```

Dependencies: `lib` and `crypto` are standalone; `tensor` uses `lib` (RNG, complex numbers); `nn` uses `tensor`; `rstat` uses `tensor` and `lib`; `rplot` uses `rstat`; `ml` uses `lib`, `tensor`, `rstat`, `rplot`, `data`; `web` and `db` call their Rust backends through FFI; `world` uses `web`; `agent` uses `web`; `irnn` uses `ir` (and `nn` stays independent of both); `gui` is standalone (vendored from `leangui`, Rust/Tauri backend built on demand with `sh gui/native/build.sh`). Two Rust backends are vendored in this repository and built on demand (`sh web/tls/build.sh`, `sh db/build.sh` — Rust/cargo required only for linking executables that use them).

## Directory Layout

```
(root)
├── lakefile.lean           # single package 'leanai': one lean_lib per sub-directory (srcDir)
├── lean-toolchain          # leanprover/lean4:v4.36.0
├── Leanai.lean             # entry point: imports every library
├── README.md               # this file
├── lib/                    # general utilities; sources in Lib/
│   ├── Lib.lean
│   ├── Lib/                # Rng.lean, Zip.lean, Complex.lean
│   ├── RngDemo.lean
│   ├── ZipDemo.lean
│   └── ComplexDemo.lean
├── tensor/                 # array library
│   ├── Tensor.lean
│   ├── Tensor/             # Core, Ops, Linalg, Shape, UFunc, Matrix, Decomp, CMatrix, Numerics, AutoDiff, Sparse, View, Random
│   └── Demo.lean
├── model/nn/                     # autodiff, neural networks, examples
│   ├── README.md
│   ├── NN/                 # Autograd, Layers, Optim, Adam, Transformer, MNIST, PT
│   ├── Demo.lean           # linear regression, XOR, minibatch, dropout checks
│   ├── GptMain.lean        # gpt executable: character-level GPT
│   ├── MnistMain.lean      # mnist executable: MNIST (MLP/CNN)
│   ├── tests/              # .pt model-file tests
├── rstat/                  # probability & statistics (R-style API)
│   ├── RStat/              # Special, Descriptive, Format, Htest, Dist, Tests, Lm, Multivar, Scaler
│   ├── tests/              # validation against SciPy (207 checks)
│   └── Demo.lean
├── rplot/                  # SVG plotting (R-style API)
│   ├── RPlot/              # Core, Render, Api, Server (browser GUI)
│   ├── examples/           # Demo.lean (SVG files), GuiDemo.lean (GUI)
│   └── tests/
├── model/ml/                     # machine learning (scikit-learn-style API)
│   ├── ML/                 # Metrics, LinearModel, Neighbors, Tree, Cluster, NaiveBayes, Svm, Forest, ModelSelect, Decompose, Plot
│   ├── tests/Check.lean    # 40 structural tests
│   ├── Demo.lean
│   └── PlotDemo.lean
├── db/                     # SQLAlchemy-style database layer (Rust/sqlx driver via FFI)
│   ├── DB/                 # Value, Conn (FFI + transactions), Core (Table/Column DSL)
│   ├── rs/                 # Rust crate: sqlx + tokio driver (SQLite; PostgreSQL next)
│   ├── c/leanai_db.c       # Lean FFI shim
│   ├── build.sh            # builds the Rust static library
│   ├── DbMain.lean         # dbdemo executable
│   └── DbTestMain.lean     # dbtest executable (10 checks)
├── web/                    # web framework: HTTP/1.1 server, WebSocket, HTTPS client (Rust TLS)
│   ├── Web/                # App, Http, Net, WebSocket, Hub, Client, Session, Tls.Ffi, …
│   ├── examples/           # Demo.lean (routes/SSE/WS echo), WebApp.lean (guestbook)
│   └── tls/                # Rust TLS backend (build with `sh web/tls/build.sh`; executables only)
├── crypto/                 # SHA-1, SHA-256/HMAC, Base64 (pure Lean)
├── world/                  # RL environments (gym-style API)
│   ├── World/              # FrozenLake, CartPole, Env (render_mode), WebAnim (browser animation)
│   ├── Demo.lean
│   ├── FrozenLakeMain.lean # frozenlake executable: ansi/human/none
│   ├── CartPoleMain.lean   # cartpole executable: ansi/human/none
│   └── Main.lean           # world executable: random-policy simulation
├── model/agent/                  # coding agent (LLM chat + tools)
│   ├── Agent/              # LLM.lean (providers), Tools.lean, Cli.lean (agent loop)
│   ├── AgentMain.lean      # agent executable: REPL / one-shot
│   └── tests/              # offline checks (no API keys needed)
├── model/weights/          # trained weights (.bin)
├── model/ppo/              # PPO training (world_ppo)
├── model/lm/          # Lean language model (standalone package)
└── data/                   # datasets, corpora, data code (Data lib)
    ├── mnist/              # MNIST IDX (download.sh; gitignored)
    ├── corpus/             # gpt-zh.txt, lean-pretrain.txt, lean-finetune.txt
    └── Data/               # DataFrame, MNIST, Text, Datasets, Preprocess, Scaler
```

## Requirements

- [elan](https://github.com/leanprover/elan), the Lean version manager.
- Lean **4.36.0**, installed automatically from the root `lean-toolchain`; no manual setup needed.
- Optional: **Rust (cargo)** for the `db`/`web` Rust backends (needed only when linking executables that use them); **scipy** for rstat's cross-validation script.

```bash
# Install elan (macOS / Linux)
curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh
```

Reopen your terminal afterwards and confirm that `lake --version` works.

## Quick Start

```bash
lake build                        # at the repo root: builds every library and the Leanai entry module
```

The first `lake build` takes a few minutes; subsequent builds only recompile changed files.

Once built, `import Leanai` in any Lean file gives you the entire stack; you can also import a single library: `Lib`, `Tensor`, `NN`, `RStat`, `RPlot`, `ML`, `World`, `Web`, `Agent`, `DB`, `Crypto`.

## Example Commands

All commands run from the repository root.

| Example | Command | Approx. time |
|---|---|---|
| tensor array ops | `lake env lean --run tensor/Demo.lean` | seconds |
| lib RNG / ZIP / complex demos | `lake env lean --run lib/RngDemo.lean` · `--run lib/ZipDemo.lean` · `lib/ComplexDemo.lean` | seconds |
| nn autodiff & XOR | `lake env lean model/nn/Demo.lean` | ~20 s |
| rstat descriptive stats & t-test | `lake env lean --run rstat/Demo.lean` | ~20 s |
| rplot plotting demo | `lake env lean --run rplot/examples/Demo.lean` | seconds |
| rplot browser GUI | `lake env lean --run rplot/examples/GuiDemo.lean` (Ctrl-C to exit) | seconds |
| ml machine-learning demo | `lake env lean --run model/ml/Demo.lean` | seconds |
| ml plotting (browser) | `lake env lean --run model/ml/PlotDemo.lean` (Ctrl-C to exit) | seconds |
| ml structural tests (40) | `lake env lean --run model/ml/tests/Check.lean` | seconds |
| world text-environment demo | `lake env lean world/Demo.lean` | seconds |
| world random-policy simulation | `lake exe world --episodes 5` | seconds |
| world browser animation | `sh web/tls/build.sh && lake build frozenlake cartpole && lake exe cartpole human` | seconds |
| db demo (SQLite in memory) | `sh db/build.sh && lake build dbdemo && ./.lake/build/bin/dbdemo` | seconds |
| db tests (10 checks) | `./.lake/build/bin/dbtest` | seconds |
| coding agent (one-shot, needs API key) | `lake exe agent "列出 model/agent/ 目錄"` | seconds–minutes |
| coding agent REPL | `lake exe agent` (env keys required) | interactive |
| character-level GPT | `lake exe gpt data/corpus/gpt-zh.txt 4000` | ~1 min |
| MNIST (MLP) | `lake exe mnist mlp 1000 60000` | ~3 min |
| MNIST (CNN) | `lake exe mnist cnn 1000 10000` | ~10 min |

For parameters, expected outputs, and measured training results of each example, see the per-package READMEs (`model/nn/`, `model/ml/`, `db/`, `model/agent/`, `world/`, …).

## Key Results

- **tensor**: array results match hand calculations; matrix features (det = 10, `inv @ A = I`, `solve` → (0.1, 0.3), Cholesky LLᵀ reconstruction, dominant eigenvalue 5 with eigenvector (0.894, 0.447)) all verified. Decompositions: QR with orthogonal Q and QR = A, LU with PA = LU, Jacobi eigendecomposition reconstructing the matrix, SVD with UΣVᵀ reconstruction, general eigenvalues [5, 2] with A v = λ v; complex eigendecomposition (Wilkinson-shifted QR) gives conjugate eigenvalues ±i for a rotation matrix with A v = λ v.
- **lib complex numbers** (`Lib.Complex`): arithmetic, conjugate, modulus, argument, Euler's formula `exp(iπ) ≈ -1`, principal square root of negative reals `sqrt(-1) = i`, polar conversions — all match hand calculations.
- **nn linear regression**: learns `y = 2x + 1` with loss 0.000000.
- **nn XOR**: loss 0.000421, predictions correct.
- **nn model files**: PyTorch `.pt` round-trip verified against torch 2.12 in both directions.
- **character-level GPT**: after 4000 steps generates short Chinese sentences ending in a newline, with phrasing from the corpus.
- **MNIST**: MLP 86.5% test accuracy after 200 steps; CNN 89.6% after 300 steps (first 1000 test images).
- **rplot**: SVGs for five plot types (scatter, line, histogram, barplot, boxplot) generated and visually inspected; all 5 structural tests pass.
- **rstat**: `t.test` statistic/df/p-value/confidence interval plus d/p/q functions of 15 continuous and discrete distributions all match SciPy on 117 checks (relative error ≤ 1e-7); the full test suite covers 207 checks.
- **ml**: linear regression recovers y = 2x + 1 (R² 0.9988); 40 structural tests pass, including PCA (iris PC1 explained variance 0.9246, matching sklearn), model files, and cross-validation.
- **db**: 10 checks pass (types round-trip, parameterized queries with quoting, transactions with COMMIT/ROLLBACK, file persistence).
- **web / agent**: the agent performs live LLM chat completions with tool use (verified against NVIDIA's API); the world animation servers respond over HTTP + WebSocket.
- **world**: the FrozenLake success route reaches the goal for reward 1.0 and the failure route correctly falls into a hole; the cart-pole with constant force ends in ~9 steps while the balancing policy survives all 500 steps (total reward 500) — consistent with gym CartPole-v1's Euler discretization.

These numbers were produced by actually running Lean 4.36.0 on Linux and macOS; your machine may differ slightly.

## Known Limitations

Feature roadmaps: tensor vs NumPy/SciPy ([`doc/md/roadmap1_tensor.md`](doc/md/roadmap1_tensor.md)), rstat ([`doc/md/roadmap2_rstat.md`](doc/md/roadmap2_rstat.md)), rplot ([`doc/md/roadmap3_rplot.md`](doc/md/roadmap3_rplot.md)), ml ([`doc/md/roadmap4_ml.md`](doc/md/roadmap4_ml.md)).

- All array operations are naive implementations, far slower than PyTorch or NumPy — suitable for learning and small models.
- The GPT is single-layer, single-head attention, without LayerNorm or Dropout, and no batch training.
- The CNN has a single convolution layer, without batch normalization.
- No GPU support.
- `db` currently supports SQLite (PostgreSQL is the next driver); blobs are reported as size placeholders.
- `agent` makes one tool call per turn, sends the full history each request, and requires a well-behaved model for the text-based tool protocol.
- ml algorithms are naive implementations (decision trees scan candidate thresholds, kNN compares everything, k-means lacks k-means++), suitable for learning and small datasets.

## Troubleshooting

- **`no configuration file ... lakefile`**: `lake` must be run at the repository root (the single package).
- **`lake exe mnist` file not found**: run it from the repository root; the data path `data/mnist/` is baked in (run `sh data/mnist/download.sh` first if the IDX files are missing).
- **Linker errors mentioning `leanai_db` / `leanweb_tls`**: build the Rust backends first (`sh db/build.sh`, `sh web/tls/build.sh`) — needed only for executables.
- **Version errors**: confirm `lean --version` is 4.36.0.
- **rstat's `tests/run_check.sh`**: requires `pip install scipy`.
- **`ignoring missing manifest` warnings**: harmless for compilation; can be ignored.

The project website lives at [ccc-lean.github.io/leanai](https://ccc-lean.github.io/leanai/) (source in `doc/website/`, deployed by CI to GitHub Pages).

For more, see the per-package READMEs: [`model/nn/README.md`](model/nn/README.md), [`model/ml/README.md`](model/ml/README.md), [`db/README.md`](db/README.md), [`model/agent/README.md`](model/agent/README.md), [`web/README.md`](web/README.md), [`world/README.md`](world/README.md), [`rstat/README.md`](rstat/README.md), [`rplot/README.md`](rplot/README.md), [`tensor/README.md`](tensor/README.md), [`lib/README.md`](lib/README.md), [`crypto/README.md`](crypto/README.md).
