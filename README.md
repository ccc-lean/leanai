# leanai — All-in-One AI: making Lean a general-purpose language

[English](README.md) | [繁體中文](README.tw.md)

[![CI/CD](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml/badge.svg)](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml) [![Website](https://img.shields.io/badge/website-ccc--lean.github.io/leanai-9fe8b0)](https://ccc-lean.github.io/leanai/)

🌐 **Project website**: [https://ccc-lean.github.io/leanai/](https://ccc-lean.github.io/leanai/) — vision, package guide, and quick start. 繁體中文版：[https://ccc-lean.github.io/leanai/tw/](https://ccc-lean.github.io/leanai/tw/)

## Why leanai?

Lean is famous for theorem proving and formalized mathematics. But its strict, statically-typed, total language is also an excellent foundation for **everyday computing** — the kind of work you would normally reach for Python to do: arrays and linear algebra, statistics, machine learning, deep learning, databases, web servers and clients, plotting, even AI coding assistants.

**leanai** is a batteries-included collection that pushes Lean in that direction. The name is a pun:

- **AI** = *Artificial Intelligence* — neural networks, machine learning, RL environments, and an LLM coding agent, all implemented in Lean.
- **AI** = *All in One* — one `lake build`, one `import Leanai`, and you have the core stack. Not a math library: a general-purpose toolkit.

If you know Python, the map is straightforward:

| In the Python world | In leanai |
|---|---|
| NumPy | `sci/tensor` (incl. shape-typed `STensor`) |
| pandas | `data` (`Data.DataFrame`) |
| R / SciPy | `sci/rstat` |
| scikit-learn | `ml` |
| PyTorch (a compact taste of it) | `nn` / `irnn` |
| matplotlib | `sci/rplot` |
| SQLAlchemy + sqlite3 | `util/db` |
| Flask / FastAPI + requests / httpx | `web` |
| BeautifulSoup | `web` (`Web.Html`) |
| networkx | `sci/graph` |
| typer + rich | `util/cli` |
| openpyxl / reportlab | `util/office` |
| Streamlit | `web/notebook` |
| manim | `sci/anim` |
| llama.cpp | `ai/llm` |
| tiktoken (BPE) | `data` (`Data.Tokenizer`) |
| datetime / re / pathlib | `util/lib` |
| gym | `ai/world` |
| hashlib | `util/crypto` |
| Claude Code / opencode | `agent` |
| batteries / stdlib extras | `util/lib` |

Everything is implemented in Lean itself, end to end and reproducible (seeded RNG everywhere). Only a few small, clearly separated native backends are used through FFI: a Rust **sqlx** driver for databases, a Rust **rustls** backend for TLS, and the `util/ir/` accelerator (Cranelift JIT + Apple MPS GPU matmul on macOS, a pure-C CPU shim on Linux) — all vendored in this repository and built on demand. Everything else, including the LLM inference engine, is pure Lean.

## The packages

| Package | Description | Comparable to | Details |
|---|---|---|---|
| `util/lib/` | General utilities: PCG32 RNG, ZIP/zlib, complex numbers, `DateTime`, `Path` (pathlib-style), pure-Lean `Regex` engine, `#test` compile-time tests | stdlib extras (`random`, `zipfile`, `datetime`, `re`, `pathlib`) | [`util/lib/README.md`](util/lib/README.md) |
| `sci/tensor/` | NumPy-like arrays: broadcasting, reductions, slicing/shape ops, zero-copy views, linalg (`det`/`inv`/`solve`/Cholesky/QR/LU/SVD/eig), tensordot/einsum, autodiff, CSR sparse, FFT/convolve/integrate, random arrays; **shape-typed `STensor`** (`Tensor.Typed`: dimensions in the type, zero custom axioms, typed MLP/GPT bit-identical to the dynamic versions) | NumPy / SciPy | [`sci/tensor/README.md`](sci/tensor/README.md) |
| `ai/nn/` | Neural networks: tape autodiff, Linear/Adam/AdamW, dropout, minibatch training, small GPT, MNIST (MLP & CNN), PyTorch `.pt` model-file I/O (bidirectional interop) | PyTorch (compact) | [`ai/nn/README.md`](ai/nn/README.md) |
| `sci/rstat/` | R-style statistics: d/p/q/r for 15+ distributions, descriptive stats, `t.test`, binom/prop/chisq/var/cor/wilcox/ks/anova, `lm` inference, PCA, Mahalanobis, reproducible sampling | R / SciPy | [`sci/rstat/README.md`](sci/rstat/README.md) |
| `sci/rplot/` | SVG plotting after R base graphics: plot, lines, points, abline, hist, barplot, boxplot; browser GUI | matplotlib / R plots | [`sci/rplot/README.md`](sci/rplot/README.md) |
| `ai/ml/` | scikit-learn-style ML: Linear/Ridge/Lasso/Logistic, kNN, trees, forests, Naive Bayes, k-means, PCA, cross-validation & grid search, datasets via `Data.Datasets` | scikit-learn | [`ai/ml/README.md`](ai/ml/README.md) |
| `util/db/` | SQLAlchemy-style database layer: `Table`/`Column` DSL, parameterized queries, transactions; SQLite today (Rust/sqlx driver), PostgreSQL next | SQLAlchemy + sqlite3 | [`util/db/README.md`](util/db/README.md) |
| `web/` | Web framework: HTTP/1.1 server (routing, middleware, static files, sessions, CORS, SSE), FastAPI-style layer (`Web.Framework`: typed routes, templates, auth, auto OpenAPI/docs), WebSocket, HTTPS client & crawler; tolerant HTML parser + CSS selectors (`Web.Html`) | Flask/FastAPI + requests + BeautifulSoup | [`web/README.md`](web/README.md) |
| `util/crypto/` | Pure-Lean hashing and encoding: SHA-1, SHA-256/HMAC, Base64 | hashlib / base64 | [`util/crypto/README.md`](util/crypto/README.md) |
| `ai/world/` | gym-style RL environments: FrozenLake & CartPole with `render_mode` (`ansi` text animation / `human` browser animation / `none`) | gym | [`ai/world/README.md`](ai/world/README.md) |
| `util/ir/` | Compilable tensor-program IR with accelerated backends: SSA graph, shape inference, validator, evaluator, JSON serialization; Cranelift CPU JIT (elementwise), Apple MPS GPU matmul on macOS, pure-C CPU shim on Linux (same FFI symbols), LLVM IR (`.ll`) emission | XLA / TVM (compact) | [`util/ir/README.md`](util/ir/README.md) |
| `ai/irnn/` | Accelerated neural networks on `util/ir/` backends: tape autograd with Cranelift JIT elementwise + MPS GPU matmul; full `ai/nn/` example parity (Sequential/fit/minibatch, dropout, AdamW, MNIST MLP & CNN, char-level GPT with checkpointing) — `ai/nn/` stays pure CPU, no `util/ir/` dependency | PyTorch (accelerated) | [`ai/irnn/README.md`](ai/irnn/README.md) |
| `util/gui/` | Desktop GUI from Lean via Rust/Tauri + the OS WebView (WebKitGTK / WebKit): string & JSON protocols, `eval`, background work + main-thread dispatch, assets dir, custom `leanaigui://` scheme | Electron / Tauri (compact) | [`util/gui/README.md`](util/gui/README.md) |
| `ai/agent/` | A Claude Code / opencode-style coding agent in pure Lean: OpenAI-compatible chat completions (NVIDIA, MiniMax), tool use (bash/read/write/list_dir) with confirmation, REPL & one-shot modes | Claude Code / opencode | [`ai/agent/README.md`](ai/agent/README.md) |
| `ai/prover/` | LLM-assisted proving tactic `llm_prove`: sends the goal via `ai/agent`'s `Agent.Provider`/`chatComplete` (NVIDIA, MiniMax), executes the returned tactic, feeds errors back for correction rounds; mock provider for offline tests | LeanDojo / LLM tactic assistants (compact) | [`ai/prover/README.md`](ai/prover/README.md) |
| `util/ffmpeg/` | Audio/video processing via FFmpeg/libav: probe, cut/convert, frames → tensors, audio → PCM & STFT, encode, filters, per-frame `Movie.mapFrames`, subtitle burn-in | ffmpeg-python + PyAV + moviepy | [`util/ffmpeg/README.md`](util/ffmpeg/README.md) |
| `util/image/` | Pure-Lean image processing (CLI `imgtool` + library): BMP/PNG/JPEG/PPM codecs, filters, Canny, color spaces | Pillow / OpenCV (compact) | [`util/image/README.md`](util/image/README.md) |
| `ai/expert/` | Lean expert system (Datalog-style): backward chaining, backtracking, proof traces, user queries, and a `expert` DSL | Prolog / CLIPS (compact) | [`ai/expert/README.md`](ai/expert/README.md) |
| `ai/pexpert/` | Probabilistic expert system: Bayesian networks with noisy-OR, variable elimination, enumeration cross-check, and a probabilistic DSL | Hugin / pgmpy (compact) | [`ai/pexpert/README.md`](ai/pexpert/README.md) |
| `data/` | Data layer (`Data` lib): typed `DataFrame` (CSV/TSV, groupBy, join, describe), byte-level BPE `Tokenizer`, MNIST loader + `mnist/download.sh`, text/datasets/preprocessing/scaler, corpora in `data/corpus/` | pandas + tiktoken | [tutorial ch. 2](doc/tutorial/02-dataframe.md) |
| `ai/lm/` | Character-level GPT specialized in learning Lean, trained with `irnn` (standalone Lake package, `lake exe lm`) | nanoGPT (compact) | [`ai/lm/README.md`](ai/lm/README.md) |
| `ai/llm/` | LLM inference: safetensors loading, HF BPE tokenizer, Llama-architecture forward (RoPE/GQA/KV cache/SwiGLU, bf16 storage + f32 compute), sampling; runs **SmolLM2-135M** base + instruct, multi-turn `--chat` CLI | llama.cpp (compact) | [tutorial ch. 20](doc/tutorial/20-llm.md) |
| `ai/ppo/` | PPO training for `ai/world/` environments (`world_ppo` executable) | Stable-Baselines3 (compact) | — |
| `ai/game/` | Gomoku with AlphaZero-style play (`gomoku` executable; Connect4 in `ai/irnn/`) | — | — |
| `ai/mc/` | Monte Carlo / probabilistic modeling | PyMC (compact) | [`ai/mc/README.md`](ai/mc/README.md) |
| `sci/graph/` | Graph algorithms: BFS/DFS, Dijkstra, components/SCC, topological sort, PageRank, Kruskal MST; BFS reachability proved | networkx | [tutorial ch. 10](doc/tutorial/10-graph.md) |
| `util/cli/` | Declarative CLI parsing (subcommands, auto `--help`/`--version`) + rich terminal UI (tables, progress bars, panels, trees, ANSI markup) | typer + rich | [tutorial ch. 16](doc/tutorial/16-cli.md) |
| `util/office/` | Excel `.xlsx` read/write (DEFLATE, sharedStrings, DataFrame interop) and PDF generation (tables, charts, JPEG embedding) | openpyxl / reportlab | [tutorial ch. 17](doc/tutorial/17-office.md) |
| `web/notebook/` | Two modes: Streamlit-style data apps (`notebookdemo`, script reruns on widget change) and Colab-style literate notebooks (`colabapp`, Markdown/TeX/Lean cells, run per cell, export/import `.ipynb`) | Streamlit / Jupyter-Colab | [tutorial ch. 18](doc/tutorial/18-notebook.md) |
| `sci/anim/` | Math animation: mobjects, create/write/fade/morph/indicate, easing, timeline; animated SVG (SMIL) + mp4 via ffmpeg | manim | [tutorial ch. 19](doc/tutorial/19-anim.md) |
| `sci/sym/` | Symbolic math (expressions, calculus, Gröbner bases, LaTeX output) + DE/GR/NM/QM sub-libraries | sympy (compact) | [`sci/sym/README.md`](sci/sym/README.md) |
| `sci/ct/` | Computability & type theory: finite-state machines, grammars, Turing machines, μ-recursion, Church encoding, typed λ-calculi with machine-checked type safety (STLC, System F), LTL/CTL model checking | — | [`sci/ct/README.md`](sci/ct/README.md) |
| `util/tex/` | TeX typesetting helpers | — | [`util/tex/README.md`](util/tex/README.md) |

AI code and weights are concentrated under `ai/` (nn, irnn, ml, expert, pexpert, agent, game, mc, ppo, lm, llm, `weights/`); data code in `util/data/` (assets in `data/`). The 13-item expansion roadmap [`doc/md/roadmap7_muse.md`](doc/md/roadmap7_muse.md) (DataFrame → shape-typed Tensor) was completed on 2026-12-12; design docs: [LLM inference](doc/md/design8_llm_inference_muse.md), [shape-typed Tensor](doc/md/design11_shape_tensor_muse.md). A beginner tutorial (chapters 00–21 + cheat sheet) lives in [`doc/tutorial/`](doc/tutorial/README.md).

## How it fits together

The repository is a monorepo with a **single Lake package `leanai`** that declares one `lean_lib` per sub-package (via `srcDir`), plus the entry module `Leanai.lean` — `import Leanai` brings in the core stack (Lib, Tensor, NN, RStat, RPlot, ML, World, Web, Agent, Crypto, IR, DB, Sym, Ct, Data); newer libraries are imported individually (`Cli`, `Office`, `Anim`, `Notebook`, `LLM`, `Graph`, …). Downstream projects only ever `require leanai`, so there are no package-name collisions.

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

Dependencies: `lib` and `crypto` are standalone; `tensor` uses `lib` (RNG, complex numbers); `nn` uses `tensor`; `rstat` uses `tensor` and `lib`; `rplot` uses `rstat`; `ml` uses `lib`, `tensor`, `rstat`, `rplot`, `data`; `web` and `db` call their Rust backends through FFI; `world` uses `web`; `agent` uses `web`; `irnn` uses `ir` (and `nn` stays independent of both); `gui` is standalone (vendored from `leangui`, Rust/Tauri backend built on demand with `sh util/gui/native/build.sh`). Two Rust backends are vendored in this repository and built on demand (`sh web/framework/tls/build.sh`, `sh util/db/build.sh` — Rust/cargo required only for linking executables that use them).

## Directory Layout

```
(root)
├── lakefile.lean           # single package 'leanai': one lean_lib per sub-directory (srcDir)
├── lean-toolchain          # leanprover/lean4:v4.36.0
├── Leanai.lean             # entry point: imports the core stack
├── README.md / README.tw.md
├── ai/                     # all AI code + weights
│   ├── nn/  irnn/  ml/     # neural nets (pure / accelerated), scikit-learn-style ML
│   ├── expert/  pexpert/   # expert systems, Bayesian networks
│   ├── agent/              # LLM coding agent
│   ├── game/  mc/  ppo/    # gomoku, Monte Carlo, PPO training
│   ├── world/              # gym-style RL environments (FrozenLake, CartPole)
│   ├── lm/                 # Lean-specialized char GPT (standalone package)
│   ├── llm/                # SmolLM2-135M inference (weights/ + weights-instruct/, gitignored)
│   └── weights/            # trained weights (.bin)
├── data/                   # data assets: corpus/ + mnist/
├── sci/                    # scientific computing
│   ├── tensor/             # NDArray + shape-typed STensor (Tensor/Typed.lean)
│   ├── rstat/  rplot/      # R-style statistics, SVG plotting
│   ├── graph/              # graph algorithms (networkx-style)
│   ├── anim/               # manim-style math animation (SVG/mp4)
│   ├── sym/                # symbolic math (+DE/GR/NM/QM)
│   └── ct/                 # computability + type theory (FSM, Turing machines, typed λ-calculi, LTL/CTL)
├── util/                   # general-purpose libraries & tools
│   ├── lib/                # Rng, Zip, Zlib, Complex, DateTime, Path, Regex, Test (#test)
│   ├── cli/                # Cli.Args + Cli.Rich (typer + rich)
│   ├── data/               # Data lib: DataFrame, Tokenizer (BPE), MNIST, Text (examples/ + tests/)
│   ├── office/             # Xlsx + Pdf (openpyxl / reportlab)
│   ├── notebook/           # Streamlit-style data apps
│   ├── db/                 # SQLAlchemy-style layer (rs/ = Rust sqlx driver)
│   ├── gui/  ffmpeg/  image/  # Tauri GUI, libav media, pure-Lean imaging (imgtool)
│   ├── ir/                 # tensor-program IR (rs/ = Cranelift JIT, metal/ = MPS, cpu/ = C shim)
│   ├── crypto/             # hashing/encoding
│   └── tex/                # TeX helpers
└── doc/                    # tutorial/ (ch. 00–21), md/ (roadmaps, design docs), website/
```

## Requirements

- [elan](https://github.com/leanprover/elan), the Lean version manager. leanai does **not** pin a Lean version: it builds with the toolchain already installed on your machine (tested with 4.36–4.37), so nothing extra is downloaded if you have Lean already. On a fresh machine, `rupm setup lean` (or the elan script below) installs the latest stable.
- **Rust (cargo)** for the `db`/`web` Rust backends; needed when linking executables that use them (`colabapp`, `colabkernel`, … link the TLS backend, which the lakefile builds automatically with cargo the first time). **scipy** for rstat's cross-validation script.
- Optional: install everything with [rupm](https://github.com/ccc-claude-opus/rupm) instead of by hand (see below).

```bash
# Install elan (macOS / Linux)
curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh
```

Reopen your terminal afterwards and confirm that `lake --version` works.

## Install with rupm

```bash
cargo install rupm                                   # rupm itself (Rust)
rupm setup lean                                      # elan / lake, if you don't have Lean yet
rupm install lean:leanai --bin leanrepl,colabkernel,colabapp   # build & install to ~/.local/bin
```

rupm uses your machine's existing default toolchain (never downloads the version pinned by a package), and the TLS backend is built automatically with cargo during the first build.

## Quick Start

```bash
lake build                                    # at the repo root: builds every library and the Leanai entry module
lake build leanrepl colabkernel colabapp     # one line: the common executables (REPL + notebook)
```

The first `lake build` takes a few minutes; subsequent builds only recompile changed files.

Once built, `import Leanai` in any Lean file gives you the core stack; you can also import a single library: `Lib`, `Tensor`, `NN`, `RStat`, `RPlot`, `ML`, `World`, `Web`, `Agent`, `DB`, `Crypto`, `Data`, `Graph`, `Cli`, `Office`, `Anim`, `Notebook`, `LLM`. New here? Start with the [tutorial](doc/tutorial/README.md) (chapters 00–21).

## Example Commands

All commands run from the repository root.

| Example | Command | Approx. time |
|---|---|---|
| tensor array ops | `lake env lean --run sci/tensor/Demo.lean` | seconds |
| lib RNG / ZIP / complex demos | `lake env lean --run util/lib/RngDemo.lean` · `--run util/lib/ZipDemo.lean` · `util/lib/ComplexDemo.lean` | seconds |
| nn autodiff & XOR | `lake env lean ai/nn/Demo.lean` | ~20 s |
| rstat descriptive stats & t-test | `lake env lean --run sci/rstat/Demo.lean` | ~20 s |
| rplot plotting demo | `lake env lean --run sci/rplot/examples/Demo.lean` | seconds |
| rplot browser GUI | `lake env lean --run sci/rplot/examples/GuiDemo.lean` (Ctrl-C to exit) | seconds |
| ml machine-learning demo | `lake env lean --run ai/ml/Demo.lean` | seconds |
| ml plotting (browser) | `lake env lean --run ai/ml/PlotDemo.lean` (Ctrl-C to exit) | seconds |
| ml structural tests (40) | `lake env lean --run ai/ml/tests/Check.lean` | seconds |
| world text-environment demo | `lake env lean ai/world/examples/Demo.lean` | seconds |
| world random-policy simulation | `lake exe world --episodes 5` | seconds |
| world browser animation | `sh web/framework/tls/build.sh && lake build frozenlake cartpole && lake exe cartpole --mode human` | seconds |
| db demo (SQLite in memory) | `sh util/db/build.sh && lake build dbdemo && ./.lake/build/bin/dbdemo` | seconds |
| db tests (10 checks) | `./.lake/build/bin/dbtest` | seconds |
| coding agent (one-shot, needs API key) | `lake exe agent "列出 ai/agent/ 目錄"` | seconds–minutes |
| coding agent REPL | `lake exe agent` (env keys required) | interactive |
| character-level GPT | `lake exe gpt data/corpus/gpt-zh.txt 4000` | ~1 min |
| MNIST (MLP) | `lake exe mnist mlp 1000 60000` | ~3 min |
| MNIST (CNN) | `lake exe mnist cnn 1000 10000` | ~10 min |
| DataFrame demo (iris groupBy) | `lake env lean --run util/data/examples/DataFrameDemo.lean` | seconds |
| BPE tokenizer demo | `lake env lean --run util/data/examples/TokenizerDemo.lean` | seconds |
| graph demo (Taiwan cities) | `lake env lean --run sci/graph/examples/GraphDemo.lean` | seconds |
| CLI + rich demo | `lake exe clidemo --help` · `lake exe clidemo train data.csv --epochs 3 -v` | seconds |
| Excel/PDF demo | `lake env lean --run util/office/examples/OfficeDemo.lean` | seconds |
| Streamlit-style ML app | `sh web/framework/tls/build.sh && lake build notebookdemo && lake exe notebookdemo --port 8501` | interactive |
| math animation (Pythagoras) | open `sci/anim/examples/pythagoras.svg` / `.mp4`; source `sci/anim/examples/Pythagoras.lean` | — |
| LLM inference (SmolLM2-135M) | `lake exe llm --prompt "The capital of France is" --max-tokens 32` (weights first, see below) | ~0.6 tok/s |
| LLM instruct / multi-turn chat | `lake exe llm --instruct --prompt "What is 2+2?"` · `lake exe llm --chat` | interactive |

LLM weights are not in git. Download SmolLM2-135M (and `-Instruct` for `--instruct`/`--chat`) from Hugging Face:

```bash
mkdir -p ai/llm/weights ai/llm/weights-instruct
curl -L -o ai/llm/weights/model.safetensors https://huggingface.co/HuggingFaceTB/SmolLM2-135M/resolve/main/model.safetensors
curl -L -o ai/llm/weights-instruct/model.safetensors https://huggingface.co/HuggingFaceTB/SmolLM2-135M-Instruct/resolve/main/model.safetensors
# plus config.json / tokenizer.json / tokenizer_config.json / generation_config.json / special_tokens_map.json from the same repos
```

Most executables share the `util/cli/` argument parser: `--help`/`--version` everywhere, rich tables and progress bars in training/test output.

For parameters, expected outputs, and measured training results of each example, see the per-package READMEs (`ai/nn/`, `ai/ml/`, `util/db/`, `ai/agent/`, `ai/world/`, …).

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

- **roadmap7 expansion (2026-12-12, all 13 items)**: DataFrame groupBy/describe match pandas to 4.05e-11; HTML extraction byte-identical to BeautifulSoup on Hacker News; graph algorithms match networkx on random graphs (PageRank max diff 4.08e-12) with a proved BFS-reachability theorem; regex matches Python `re` on 75/75 comparison cases; BPE merges identical to the Python reference (1,397 merges); xlsx round-trips through openpyxl, PDF parses in pypdf; shape-typed MLP/GPT are bit-identical to the dynamic versions with zero custom axioms; SmolLM2-135M greedy generation matches Python token-for-token (3 prompts × 32 tokens) at ~0.6 tok/s in pure Lean.

These numbers were produced by actually running Lean 4.36.0 on Linux and macOS; your machine may differ slightly.

## Known Limitations

Feature roadmaps: tensor vs NumPy/SciPy ([`doc/md/roadmap1_tensor.md`](doc/md/roadmap1_tensor.md)), rstat ([`doc/md/roadmap2_rstat.md`](doc/md/roadmap2_rstat.md)), rplot ([`doc/md/roadmap3_rplot.md`](doc/md/roadmap3_rplot.md)), ml ([`doc/md/roadmap4_ml.md`](doc/md/roadmap4_ml.md)); the completed general-purpose expansion is [`doc/md/roadmap7_muse.md`](doc/md/roadmap7_muse.md).

- All array operations are naive implementations, far slower than PyTorch or NumPy — suitable for learning and small models.
- The GPT is single-layer, single-head attention, without LayerNorm or Dropout, and no batch training.
- The CNN has a single convolution layer, without batch normalization.
- GPU acceleration is macOS-only (Apple MPS via `util/ir/`); Linux uses a pure-C CPU shim with the same FFI symbols. MPS execution still needs verification on a Mac.
- LLM inference is pure Lean at ~0.6 tok/s — enough for correctness checks and short generation, not interactive serving; `util/ir/` backend acceleration is future work.
- PDF generation has no CJK font support (built-in Helvetica/WinAnsi; Chinese text becomes `?`).
- The regex engine's `\w`/`\d`/`\s` are ASCII definitions (Python defaults to Unicode); no lookahead/lookbehind.
- `notebook` apps keep a single global state (single-user, full-page rerender on each widget change).
- `db` currently supports SQLite (PostgreSQL is the next driver); blobs are reported as size placeholders.
- `agent` makes one tool call per turn, sends the full history each request, and requires a well-behaved model for the text-based tool protocol.
- ml algorithms are naive implementations (decision trees scan candidate thresholds, kNN compares everything, k-means lacks k-means++), suitable for learning and small datasets.

## Troubleshooting

- **`no configuration file ... lakefile`**: `lake` must be run at the repository root (the single package).
- **`lake exe mnist` file not found**: run it from the repository root; the data path `data/mnist/` is baked in (run `sh data/mnist/download.sh` first if the IDX files are missing).
- **Linker errors mentioning `leanai_db` / `leanweb_tls`**: build the Rust backends first (`sh util/db/build.sh`, `sh web/framework/tls/build.sh`) — needed only for executables.
- **Version errors**: confirm `lean --version` is 4.36.0.
- **rstat's `tests/run_check.sh`**: requires `pip install scipy`.
- **`ignoring missing manifest` warnings**: harmless for compilation; can be ignored.
- **`lake exe llm` cannot find weights**: download them first (see Example Commands); `*.safetensors` and `ai/llm/weights/` are gitignored.

The project website lives at [ccc-lean.github.io/leanai](https://ccc-lean.github.io/leanai/) (source in `doc/website/`, deployed by CI to GitHub Pages).

For more, see the per-package READMEs: [`ai/nn/README.md`](ai/nn/README.md), [`ai/ml/README.md`](ai/ml/README.md), [`util/db/README.md`](util/db/README.md), [`ai/agent/README.md`](ai/agent/README.md), [`web/README.md`](web/README.md), [`ai/world/README.md`](ai/world/README.md), [`sci/rstat/README.md`](sci/rstat/README.md), [`sci/rplot/README.md`](sci/rplot/README.md), [`sci/tensor/README.md`](sci/tensor/README.md), [`util/lib/README.md`](util/lib/README.md), [`util/crypto/README.md`](util/crypto/README.md).
