# leanai — All-in-One AI：讓 Lean 成為通用語言

[English](README.md) | [繁體中文](README.tw.md)

[![CI/CD](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml/badge.svg)](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml) [![Website](https://img.shields.io/badge/website-ccc--lean.github.io/leanai-9fe8b0)](https://ccc-lean.github.io/leanai/)

🌐 **專案網站**：[https://ccc-lean.github.io/leanai/tw/](https://ccc-lean.github.io/leanai/tw/) — 願景、套件導覽與快速開始。English version：[https://ccc-lean.github.io/leanai/](https://ccc-lean.github.io/leanai/)

## 為什麼有 leanai？

Lean 以定理證明與形式化數學聞名。但它嚴格、靜態型別、total 的語言核心，其實也是
**日常運算**的絕佳基礎——那些你平常會直接伸手拿 Python 來做的事：陣列與線性代數、
統計、機器學習、深度學習、資料庫、網頁伺服器與客戶端、繪圖，甚至 AI 程式助理。

**leanai** 就是一個「電池全含」的集合，把 Lean 往這個方向推。這個名字是雙關：

- **AI** = *Artificial Intelligence*（人工智慧）——神經網路、機器學習、強化學習環境，
  以及一個用 Lean 寫成的 LLM 程式助理。
- **AI** = *All in One*（全部包在一起）——一次 `lake build`、一個 `import Leanai`，
  核心技術棧到手。這不是數學函式庫，而是通用工具箱。

如果你熟悉 Python，對應關係一目了然：

| Python 世界 | leanai |
|---|---|
| NumPy | `tensor`（含形狀型別 `STensor`） |
| pandas | `data`（`Data.DataFrame`） |
| R / SciPy | `sci/rstat` |
| scikit-learn | `ml` |
| PyTorch（精簡版） | `nn` / `irnn` |
| matplotlib | `sci/rplot` |
| SQLAlchemy + sqlite3 | `util/db` |
| Flask / FastAPI + requests / httpx | `web` |
| BeautifulSoup | `web`（`Web.Html`） |
| networkx | `sci/graph` |
| typer + rich | `util/cli` |
| openpyxl / reportlab | `util/office` |
| Streamlit | `util/notebook` |
| scapy + libpcap | `util/packet` |
| manim | `sci/anim` |
| llama.cpp | `ai/llm` |
| tiktoken（BPE） | `data`（`Data.Tokenizer`） |
| datetime / re / pathlib | `util/lib` |
| gym | `ai/world` |
| hashlib | `util/crypto` |
| Claude Code / opencode | `agent` |
| batteries / stdlib 額外工具 | `util/lib` |

全部以 Lean 本身實作、端到端、可重現（隨機處處有種子）。只有少數小而清楚隔離的
原生後端透過 FFI 使用：資料庫的 Rust **sqlx** 驅動、TLS 的 Rust **rustls** 後端，
以及 `ir/` 加速後端（macOS 上 Cranelift JIT + Apple MPS GPU matmul，Linux 上純 C
CPU shim）——都收錄在本儲存庫中，按需建置。其餘部分（含 LLM 推論引擎）都是純 Lean。

## 子套件

| 套件 | 說明 | 對應 | 詳細文件 |
|---|---|---|---|
| `util/lib/` | 通用工具：PCG32 亂數、ZIP/zlib、複數、`DateTime`、`Path`（pathlib 風格）、純 Lean `Regex` 引擎、`#test` 編譯期測試 | stdlib 額外工具 | [`util/lib/README.tw.md`](util/lib/README.tw.md) |
| `sci/tensor/` | NumPy 風格多維陣列：廣播、歸約、切片與形狀操作、零拷貝 View、線性代數（det/inv/solve/Cholesky/QR/LU/SVD/eig）、tensordot/einsum、自動微分、CSR 稀疏、FFT/摺積/積分、隨機陣列；**形狀型別 `STensor`**（`Tensor.Typed`：維度寫進型別、零自訂 axiom、形狀版 MLP/GPT 與動態版逐位元一致） | NumPy / SciPy | [`sci/tensor/README.tw.md`](sci/tensor/README.tw.md) |
| `ai/nn/` | 神經網路：tape 自動微分、Linear/Adam/AdamW、dropout、minibatch 訓練、小型 GPT、MNIST（MLP 與 CNN）、PyTorch `.pt` 模型檔雙向存取 | PyTorch（精簡） | [`ai/nn/README.tw.md`](ai/nn/README.tw.md) |
| `sci/rstat/` | R 風格統計：15+ 種分佈 d/p/q/r、描述統計、`t.test`、binom/prop/chisq/var/cor/wilcox/ks/anova 檢定、`lm` 推論、PCA、馬氏距離、可重現抽樣 | R / SciPy | [`sci/rstat/README.tw.md`](sci/rstat/README.tw.md) |
| `sci/rplot/` | R base graphics 風格 SVG 繪圖：plot、lines、points、abline、hist、barplot、boxplot；瀏覽器 GUI | matplotlib / R 繪圖 | [`sci/rplot/README.tw.md`](sci/rplot/README.tw.md) |
| `ai/ml/` | scikit-learn 風格機器學習：Linear/Ridge/Lasso/Logistic、kNN、決策樹、森林、單純貝氏、k-means、PCA、交叉驗證與網格搜尋、資料集經 `Data.Datasets` | scikit-learn | [`ai/ml/README.tw.md`](ai/ml/README.tw.md) |
| `util/db/` | SQLAlchemy 風格資料庫層：`Table`／`Column` DSL、參數化查詢、交易；今天支援 SQLite（Rust/sqlx 驅動），PostgreSQL 接續 | SQLAlchemy + sqlite3 | [`util/db/README.tw.md`](util/db/README.tw.md) |
| `web/` | 網頁框架：HTTP/1.1 伺服器（路由、中介層、靜態檔、session、CORS、SSE）、WebSocket、HTTPS 客戶端與爬蟲；容錯 HTML 解析 + CSS selectors（`Web.Html`） | Flask/FastAPI + requests + BeautifulSoup | [`web/README.tw.md`](web/README.tw.md) |
| `util/crypto/` | 純 Lean 雜湊與編碼：SHA-1、SHA-256/HMAC、Base64 | hashlib / base64 | [`util/crypto/README.tw.md`](util/crypto/README.tw.md) |
| `ai/world/` | gym 風格強化學習環境：FrozenLake 與 CartPole，`render_mode` 由命令列決定（`ansi` 文字動畫／`human` 瀏覽器動畫／`none`） | gym | [`ai/world/README.tw.md`](ai/world/README.tw.md) |
| `ir/` | 可編譯的張量程式圖（含加速後端）：SSA 圖、形狀推導、驗證器、求值器、JSON 序列化；Cranelift CPU JIT（逐元素）、macOS 上 Apple MPS GPU matmul、Linux 上純 C CPU shim（同一組 FFI 符號）、LLVM IR（`.ll`）輸出 | XLA / TVM（精簡） | [`ir/README.md`](ir/README.md) |
| `ai/irnn/` | 建構在 `ir/` 後端上的加速神經網路：tape 自動微分（Cranelift JIT 逐元素 + MPS GPU matmul）；與 `ai/nn/` 範例完全對齊（Sequential/fit/minibatch、dropout、AdamW、MNIST MLP 與 CNN、字元級 GPT 含 checkpoint）——nn 維持純 CPU，不依賴 ir | PyTorch（加速版） | [`ai/irnn/README.md`](ai/irnn/README.md) |
| `util/gui/` | 在 Lean 中建立桌面視窗：Rust/Tauri + 系統 WebView（WebKitGTK / WebKit）、字串與 JSON 協定、`eval`、背景計算 + 主執行緒派送、資源目錄、自訂 `leanaigui://` scheme | Electron / Tauri（精簡） | [`util/gui/README.md`](util/gui/README.md) |
| `ai/agent/` | 純 Lean 的程式助理（類 Claude Code / opencode）：OpenAI 相容 chat completions（NVIDIA、MiniMax）、工具使用（bash／讀寫檔案／列目錄）與確認機制、REPL 與單次模式 | Claude Code / opencode | [`ai/agent/README.tw.md`](ai/agent/README.tw.md) |
| `util/ffmpeg/` | 基於 FFmpeg/libav 的影音處理：探測、剪輯轉檔、畫格 → 張量、音訊 → PCM 與 STFT、編碼、濾鏡、逐畫格 `Movie.mapFrames`、字幕燒錄 | ffmpeg-python + PyAV + moviepy | [`util/ffmpeg/README.tw.md`](util/ffmpeg/README.tw.md) |
| `util/image/` | 純 Lean 影像處理（命令列 `imgtool` + 函式庫）：BMP/PNG/JPEG/PPM 編解碼、濾鏡、Canny、色彩空間 | Pillow / OpenCV（精簡版） | [`util/image/README.md`](util/image/README.md) |
| `ai/expert/` | Lean 專家系統（Datalog 風格）：後向鏈結、回溯、推理追蹤、詢問使用者，以及 `expert` DSL | Prolog／CLIPS（精簡版） | [`ai/expert/README.md`](ai/expert/README.md) |
| `ai/pexpert/` | 機率式專家系統：貝氏網路（noisy-OR）、變數消去、列舉交叉驗證，以及機率 DSL | Hugin／pgmpy（精簡版） | [`ai/pexpert/README.md`](ai/pexpert/README.md) |
| `data/` | 資料層（`Data` lib）：型別化 `DataFrame`（CSV/TSV、groupBy、join、describe）、byte-level BPE `Tokenizer`、MNIST 載入 + `mnist/download.sh`、文字／資料集／前處理／scaler，語料在 `data/corpus/` | pandas + tiktoken | [教學第 2 章](doc/tutorial/02-dataframe.md) |
| `ai/lm/` | 專門學 Lean 的字元級 GPT，以 `irnn` 訓練（獨立 Lake 套件，`lake exe lm`） | nanoGPT（精簡版） | [`ai/lm/README.md`](ai/lm/README.md) |
| `ai/llm/` | LLM 推論：safetensors 載入、HF BPE tokenizer、Llama 架構 forward（RoPE/GQA/KV cache/SwiGLU，bf16 儲存 + f32 運算）、取樣；跑 **SmolLM2-135M** base + instruct、多輪 `--chat` CLI | llama.cpp（精簡版） | [教學第 20 章](doc/tutorial/20-llm.md) |
| `ai/ppo/` | `ai/world/` 環境的 PPO 訓練（`world_ppo` 執行檔） | Stable-Baselines3（精簡版） | — |
| `ai/game/` | 五子棋（AlphaZero 風格對弈，`gomoku` 執行檔；四子棋在 `ai/irnn/`） | — | — |
| `ai/mc/` | Monte Carlo／機率建模 | PyMC（精簡版） | [`ai/mc/README.md`](ai/mc/README.md) |
| `sci/graph/` | 圖演算法：BFS/DFS、Dijkstra、連通分量/SCC、拓撲排序、PageRank、Kruskal MST；BFS 可達性已證明 | networkx | [教學第 10 章](doc/tutorial/10-graph.md) |
| `util/cli/` | 宣告式 CLI 解析（子命令、自動 `--help`/`--version`）+ rich 終端機 UI（表格、進度條、panel、tree、ANSI markup） | typer + rich | [教學第 16 章](doc/tutorial/16-cli.md) |
| `util/office/` | Excel `.xlsx` 讀寫（DEFLATE、sharedStrings、DataFrame 互轉）與 PDF 產生（表格、圖表、JPEG 嵌入） | openpyxl / reportlab | [教學第 17 章](doc/tutorial/17-office.md) |
| `util/notebook/` | Streamlit 風格資料應用：widget 變更即重跑腳本，滑桿／選單／metric／DataFrame 表格／rplot 圖都在瀏覽器（`notebookdemo`） | Streamlit | [教學第 18 章](doc/tutorial/18-notebook.md) |
| `util/packet/` | 封包建構/解析（Ether/VLAN/ARP/IPv4/IPv6/ICMP/UDP/TCP/DNS、`/` 堆疊 DSL、checksum 自動填）、pcap/pcapng 檔案讀寫、libpcap 即時擷取/送出（`sniff`/`sendp`/`sr1`） | scapy + libpcap | [教學第 22 章](doc/tutorial/22-packet.md) |
| `sci/anim/` | 數學動畫：mobject、create/write/fade/morph/indicate、緩動、時間軸；動畫 SVG（SMIL）+ ffmpeg mp4 | manim | [教學第 19 章](doc/tutorial/19-anim.md) |
| `sci/sym/` | 符號數學（運算式、微積分、Gröbner 基、LaTeX 輸出）+ DE/GR/NM/QM 子函式庫 | sympy（精簡版） | [`sci/sym/README.md`](sci/sym/README.md) |
| `sci/ct/` | 可計算性：有限狀態機、文法、lambda calculus、圖靈機 | — | [`sci/ct/README.md`](sci/ct/README.md) |
| `util/tex/` | TeX 排版輔助 | — | [`util/tex/README.md`](util/tex/README.md) |

AI 程式與權重集中在 `ai/`（nn、irnn、ml、expert、pexpert、agent、game、mc、ppo、lm、llm、`weights/`）；資料與資料程式集中在 `data/`。十三項擴充路線圖 [`doc/md/roadmap7_muse.md`](doc/md/roadmap7_muse.md)（DataFrame → 形狀型別 Tensor）已於 2026-12-12 全數完成；設計文件：[LLM 推論](doc/md/design8_llm_inference_muse.md)、[形狀型別 Tensor](doc/md/design11_shape_tensor_muse.md)。初學者教學（第 00–22 章 + 速查附錄）在 [`doc/tutorial/`](doc/tutorial/README.md)。

## 怎麼組合

儲存庫是 monorepo：**單一 Lake 套件 `leanai`**，為每個子領域宣告一個 `lean_lib`
（以 `srcDir` 指向各資料夾），加上總入口模組 `Leanai.lean`——`import Leanai` 一次引入
核心技術棧（Lib、Tensor、NN、RStat、RPlot、ML、World、Web、Agent、Crypto、IR、DB、
Sym、Ct、Data）；較新的函式庫各自引入（`Cli`、`Office`、`Anim`、`Notebook`、`LLM`、
`Graph` 等）。下游專案只需 `require leanai`，不會發生套件名衝突。

```mermaid
graph LR
    crypto["crypto"] --> web
    lib["lib"] --> tensor["tensor"]
    lib --> db["db（Rust/sqlx）"]
    tensor --> nn["nn（也用 lib）"]
    tensor --> rstat["rstat"]
    lib --> rstat
    rstat --> rplot["rplot"]
    rplot --> ml["ml"]
    web["web（Rust TLS）"] --> world["world（瀏覽器動畫）"]
    web --> agent["agent（HTTPS 客戶端）"]
```

依賴：`lib` 與 `crypto` 無依賴可獨立使用；`tensor` 用 `lib`（亂數、複數）；`nn` 用
`tensor`；`rstat` 用 `tensor` 與 `lib`；`rplot` 用 `rstat`；`ml` 用 `lib`、`tensor`、
`rstat`、`rplot`；`web` 與 `db` 經 FFI 呼叫各自的 Rust 後端；`world` 用 `web`；
`agent` 用 `web`。兩個 Rust 後端收錄於本儲存庫、按需建置
（`sh web/tls/build.sh`、`sh util/db/build.sh` —— Rust/cargo 只在連結使用它們的
執行檔時需要）。

## 目錄結構

```
(root)
├── lakefile.lean           # 單一套件 leanai：每個子資料夾一個 lean_lib（srcDir）
├── lean-toolchain          # leanprover/lean4:v4.36.0
├── Leanai.lean             # 總入口：引入核心技術棧
├── README.md / README.tw.md
├── ai/                     # 所有 AI 程式 + 權重
│   ├── nn/  irnn/  ml/     # 神經網路（純 CPU / 加速版）、scikit-learn 風格 ML
│   ├── expert/  pexpert/   # 專家系統、貝氏網路
│   ├── agent/              # LLM 程式助理
│   ├── game/  mc/  ppo/    # 五子棋、Monte Carlo、PPO 訓練
│   ├── world/              # gym 風格 RL 環境（FrozenLake、CartPole）
│   ├── lm/                 # 專學 Lean 的字元級 GPT（獨立套件）
│   ├── llm/                # SmolLM2-135M 推論（weights/ + weights-instruct/，gitignored）
│   └── weights/            # 訓練好的權重（.bin）
├── data/                   # 資料 + 資料程式（Data lib）
│   ├── Data/               # DataFrame、Tokenizer（BPE）、MNIST、Text、Datasets、Preprocess、Scaler
│   ├── mnist/              # MNIST IDX（download.sh；gitignored）
│   └── corpus/             # gpt-zh.txt、lean-pretrain.txt、lean-finetune.txt
├── sci/                    # 科學計算
│   ├── tensor/             # NDArray + 形狀型別 STensor（Tensor/Typed.lean）
│   ├── rstat/  rplot/      # R 風格統計、SVG 繪圖
│   ├── graph/              # 圖演算法（networkx 風格）
│   ├── anim/               # manim 風格數學動畫（SVG/mp4）
│   ├── sym/                # 符號數學（+DE/GR/NM/QM）
│   └── ct/                 # 可計算性（FSM、文法、lambda calculus、圖靈機）
├── util/                   # 通用函式庫與工具
│   ├── lib/                # Rng、Zip、Zlib、Complex、DateTime、Path、Regex、Test（#test）
│   ├── cli/                # Cli.Args + Cli.Rich（typer + rich）
│   ├── office/             # Xlsx + Pdf（openpyxl / reportlab）
│   ├── notebook/           # Streamlit 風格資料應用
│   ├── packet/             # scapy/pcap 風格封包（c/ = libpcap shim）
│   ├── db/                 # SQLAlchemy 風格資料層（rs/ = Rust sqlx 驅動）
│   ├── gui/  ffmpeg/  image/  # Tauri GUI、libav 影音、純 Lean 影像（imgtool）
│   ├── crypto/             # 雜湊/編碼
│   └── tex/                # TeX 輔助
├── web/                    # HTTP 伺服器/客戶端、WebSocket、Web.Html 解析（tls/ = Rust TLS）
├── ir/                     # 張量程式 IR（metal/ = MPS，cpu/ = Linux CPU shim）
└── doc/                    # tutorial/（第 00–22 章）、md/（roadmap、設計文件）、website/
```

## 環境需求

- [elan](https://github.com/leanprover/elan)（Lean 的版本管理器）。
- Lean **4.36.0**，由根目錄的 `lean-toolchain` 自動安裝，不需手動設定。
- 選用：**Rust (cargo)** 建置 `db`／`web` 的 Rust 後端（只在連結使用它們的執行檔時需要）；
  **scipy** 供 rstat 的對照驗證腳本使用。

```bash
# macOS / Linux 安裝 elan
curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh
```

安裝後重新開啟終端機，確認 `lake --version` 有輸出。

## 快速開始

```bash
lake build                        # 在儲存庫根目錄：建置所有函式庫與總入口 Leanai
```

第一次 `lake build` 需要數分鐘；之後只會重新編譯有變動的檔案。

編譯完成後，`import Leanai` 即可使用核心技術棧；也可以只引入單一函式庫：
`Lib`、`Tensor`、`NN`、`RStat`、`RPlot`、`ML`、`World`、`Web`、`Agent`、`DB`、`Crypto`、
`Data`、`Graph`、`Cli`、`Office`、`Anim`、`Notebook`、`LLM`。
第一次接觸建議從[教學](doc/tutorial/README.md)開始（第 00–22 章）。

## 各範例指令一覽

以下指令都在儲存庫根目錄執行。

| 範例 | 指令 | 大約耗時 |
|---|---|---|
| tensor 陣列運算 | `lake env lean --run sci/tensor/Demo.lean` | 數秒 |
| lib 亂數／ZIP／複數示範 | `lake env lean --run util/lib/RngDemo.lean` · `--run util/lib/ZipDemo.lean` · `util/lib/ComplexDemo.lean` | 數秒 |
| nn 自動微分與 XOR | `lake env lean ai/nn/Demo.lean` | 約 20 秒 |
| rstat 描述統計與 t 檢定 | `lake env lean --run sci/rstat/Demo.lean` | 約 20 秒 |
| rplot 繪圖範例 | `lake env lean --run sci/rplot/examples/Demo.lean` | 數秒 |
| rplot 瀏覽器 GUI | `lake env lean --run sci/rplot/examples/GuiDemo.lean`（Ctrl-C 結束） | 數秒 |
| ml 機器學習示範 | `lake env lean --run ai/ml/Demo.lean` | 數秒 |
| ml 繪圖（瀏覽器） | `lake env lean --run ai/ml/PlotDemo.lean`（Ctrl-C 結束） | 數秒 |
| ml 結構性測試（40 項） | `lake env lean --run ai/ml/tests/Check.lean` | 數秒 |
| world 文字環境示範 | `lake env lean ai/world/Demo.lean` | 數秒 |
| world 隨機策略模擬 | `lake exe world --episodes 5` | 數秒 |
| world 瀏覽器動畫 | `sh web/tls/build.sh && lake build frozenlake cartpole && lake exe cartpole --mode human` | 數秒 |
| db 示範（記憶體 SQLite） | `sh util/db/build.sh && lake build dbdemo && ./.lake/build/bin/dbdemo` | 數秒 |
| db 測試（10 項） | `./.lake/build/bin/dbtest` | 數秒 |
| 程式助理（單次，需 API 金鑰） | `lake exe agent "列出 ai/agent/ 目錄"` | 數秒～數分鐘 |
| 程式助理 REPL | `lake exe agent`（需環境變數金鑰） | 互動 |
| 字元級 GPT | `lake exe gpt data/corpus/gpt-zh.txt 4000` | 約 1 分鐘 |
| MNIST（MLP） | `lake exe mnist mlp 1000 60000` | 約 3 分鐘 |
| MNIST（CNN） | `lake exe mnist cnn 1000 10000` | 約 10 分鐘 |
| DataFrame 示範（iris groupBy） | `lake env lean --run data/examples/DataFrameDemo.lean` | 數秒 |
| BPE tokenizer 示範 | `lake env lean --run data/examples/TokenizerDemo.lean` | 數秒 |
| 圖演算法示範（台灣城市） | `lake env lean --run sci/graph/examples/GraphDemo.lean` | 數秒 |
| CLI + rich 示範 | `lake exe clidemo --help` · `lake exe clidemo train data.csv --epochs 3 -v` | 數秒 |
| Excel/PDF 示範 | `lake env lean --run util/office/examples/OfficeDemo.lean` | 數秒 |
| Streamlit 風格 ML 應用 | `sh web/tls/build.sh && lake build notebookdemo && lake exe notebookdemo --port 8501` | 互動 |
| 數學動畫（畢氏定理） | 開 `sci/anim/examples/pythagoras.svg` / `.mp4`；原始碼 `sci/anim/examples/Pythagoras.lean` | — |
| LLM 推論（SmolLM2-135M） | `lake exe llm --prompt "The capital of France is" --max-tokens 32`（先下載權重，見下） | 約 0.6 tok/s |
| LLM instruct / 多輪對話 | `lake exe llm --instruct --prompt "What is 2+2?"` · `lake exe llm --chat` | 互動 |

LLM 權重不在 git 裡。從 Hugging Face 下載 SmolLM2-135M（`--instruct`/`--chat` 用 `-Instruct` 版）：

```bash
mkdir -p ai/llm/weights ai/llm/weights-instruct
curl -L -o ai/llm/weights/model.safetensors https://huggingface.co/HuggingFaceTB/SmolLM2-135M/resolve/main/model.safetensors
curl -L -o ai/llm/weights-instruct/model.safetensors https://huggingface.co/HuggingFaceTB/SmolLM2-135M-Instruct/resolve/main/model.safetensors
# 另需同 repo 的 config.json / tokenizer.json / tokenizer_config.json / generation_config.json / special_tokens_map.json
```

多數執行檔共用 `util/cli/` 的參數解析：到處都有 `--help`/`--version`，訓練與測試輸出有 rich 表格與進度條。

各範例的參數說明、預期輸出與實測訓練結果，請見各套件的 README
（`ai/nn/`、`ai/ml/`、`util/db/`、`ai/agent/`、`ai/world/` 等）。

## 主要結果摘要

- **tensor**：陣列運算結果與手算一致；矩陣功能（det = 10、`inv @ A = I`、`solve` 解為 (0.1, 0.3)、Cholesky 的 LLᵀ 還原、主特徵值 5 與特徵向量 (0.894, 0.447)）皆已驗證。分解功能：QR 的 Q 正交且 QR = A、LU 的 PA = LU、Jacobi 特徵分解還原原矩陣、SVD 的 UΣVᵀ 還原、一般特徵分解得特徵值 [5, 2] 且 A v = λ v；複數特徵分解（Wilkinson 位移 QR）對旋轉矩陣得共軛特徵值 ±i 且 A v = λ v。
- **lib 複數（`Lib.Complex`）**：四則、共軛、模長、幅角、尤拉公式 `exp(iπ) ≈ -1`、負實數主平方根 `sqrt(-1) = i`、極座標互換，結果皆與手算一致。
- **nn 線性迴歸**：學到 `y = 2x + 1`，loss 為 0.000000。
- **nn XOR**：loss 0.000421，預測正確。
- **nn 模型檔**：PyTorch `.pt` 雙向 round-trip 已對 torch 2.12 驗證。
- **字元級 GPT**：4000 步後能生成以換行結束的中文短句，句型取自語料。
- **MNIST**：MLP 200 步測試準確率 86.5%；CNN 300 步測試準確率 89.6%（測試集前 1000 筆）。
- **rplot**：五種圖（散佈、折線、直方圖、長條、箱形）的 SVG 已產生並目視檢查，結構性測試 5 項全部通過。
- **rstat**：`t.test` 的統計量、自由度、p 值與信賴區間，以及 15 種連續與離散分佈的 d/p/q 函數，與 SciPy 比對 117 項全部一致（相對誤差 1e-7 以內）；完整測試套件涵蓋 207 項。
- **ml**：線性迴歸還原 y = 2x + 1（R² 0.9988）；40 項結構性測試全部通過，含 PCA（iris 第一主成分解釋變異 0.9246，與 sklearn 一致）、模型檔與交叉驗證。
- **db**：10 項測試通過（型別往返、參數化查詢與引號跳脫、交易 COMMIT/ROLLBACK、檔案持久化）。
- **web / agent**：agent 可進行真實的 LLM chat completions 與工具使用（已對 NVIDIA API 實測）；world 動畫伺服器以 HTTP + WebSocket 回應。
- **world**：凍湖成功路線到達目標得 1.0 分、失敗路線正確掉進洞；倒立擺固定推力約 9 步結束、平衡策略可撐滿 500 步（累計獎勵 500），數值與 gym CartPole-v1 的 Euler 離散化一致。

- **roadmap7 擴充（2026-12-12，十三項全數完成）**：DataFrame 的 groupBy/describe 與 pandas 差 4.05e-11；HTML 擷取 Hacker News 與 BeautifulSoup 逐字相同；圖演算法與 networkx 隨機圖對照一致（PageRank 最大差 4.08e-12）且 BFS 可達性已證明；regex 與 Python `re` 對照 75/75 一致；BPE merges 與 Python 參照逐一相同（1,397 個）；xlsx 經 openpyxl 往返、PDF 可被 pypdf 解析；形狀型別 MLP/GPT 與動態版逐位元一致、零自訂 axiom；SmolLM2-135M greedy 生成與 Python 逐 token 一致（3 提示 × 32 tokens），純 Lean 約 0.6 tok/s。

以上數字是在 Linux 與 macOS 上以 Lean 4.36.0 實際執行的結果，你的機器會略有不同。

## 已知限制

功能藍圖：tensor 對 NumPy/SciPy（[`doc/md/roadmap1_tensor.md`](doc/md/roadmap1_tensor.md)）、
rstat（[`doc/md/roadmap2_rstat.md`](doc/md/roadmap2_rstat.md)）、
rplot（[`doc/md/roadmap3_rplot.md`](doc/md/roadmap3_rplot.md)）、
ml（[`doc/md/roadmap4_ml.md`](doc/md/roadmap4_ml.md)）；已完成的通用化擴充見 [`doc/md/roadmap7_muse.md`](doc/md/roadmap7_muse.md)。

- 所有陣列運算都是樸素實作，速度遠慢於 PyTorch 或 NumPy，適合學習與小型模型。
- GPT 只有單層、單頭注意力，沒有 LayerNorm、Dropout，也沒有 batch 訓練。
- CNN 只有一層卷積，沒有 batch normalization。
- GPU 加速只有 macOS（經 `ir/` 的 Apple MPS）；Linux 用同一組 FFI 符號的純 C CPU shim。MPS 執行仍需在 Mac 上驗證。
- LLM 推論是純 Lean，約 0.6 tok/s——夠做正確性驗證與短生成，不是互動服務速度；接 `ir/` 後端加速是後續工作。
- PDF 產生不支援 CJK 字型（內建 Helvetica/WinAnsi，中文變 `?`）。
- regex 引擎的 `\w`/`\d`/`\s` 是 ASCII 定義（Python 預設 Unicode）；不支援 lookahead/lookbehind。
- `notebook` 應用是單一全域狀態（單人使用、widget 變更整頁重渲染）。
- `db` 目前支援 SQLite（PostgreSQL 是下一個驅動）；blob 以大小佔位呈現。
- `agent` 每回合一次工具呼叫、每次送出完整對話歷史，且文字型工具協定需要遵循度好的模型。
- ml 的演算法都是樸素實作（決策樹遍歷候選門檻、kNN 全比對、k-means 不含 k-means++），適合學習與小資料集。

## 疑難排解

- **`no configuration file ... lakefile`**：`lake` 必須在儲存庫根目錄（唯一套件）下執行。
- **`lake exe mnist` 找不到檔案**：在根目錄執行；資料路徑 `data/mnist/` 已寫死（IDX 檔不存在時先執行 `sh data/mnist/download.sh`）。
- **連結器錯誤提及 `leanai_db` / `leanweb_tls`**：先建置 Rust 後端（`sh util/db/build.sh`、`sh web/tls/build.sh`）——只有執行檔需要。
- **版本錯誤**：確認 `lean --version` 為 4.36.0。
- **rstat 的 `tests/run_check.sh`**：需要 `pip install scipy`。
- **`ignoring missing manifest` 警告**：不影響編譯，可以忽略。
- **`lake exe llm` 找不到權重**：先下載權重（見範例指令）；`*.safetensors` 與 `ai/llm/weights/` 已 gitignore。

專案網站在 [ccc-lean.github.io/leanai](https://ccc-lean.github.io/leanai/tw/)（原始檔在 `doc/website/`，由 CI 部署到 GitHub Pages；繁中版在 [`tw/`](https://ccc-lean.github.io/leanai/tw/)）。

更多內容請見各套件 README：[`ai/nn/README.tw.md`](ai/nn/README.tw.md)、
[`ai/ml/README.tw.md`](ai/ml/README.tw.md)、[`util/db/README.tw.md`](util/db/README.tw.md)、
[`ai/agent/README.tw.md`](ai/agent/README.tw.md)、[`web/README.tw.md`](web/README.tw.md)、
[`ai/world/README.tw.md`](ai/world/README.tw.md)、[`sci/rstat/README.tw.md`](sci/rstat/README.tw.md)、
[`sci/rplot/README.tw.md`](sci/rplot/README.tw.md)、[`sci/tensor/README.tw.md`](sci/tensor/README.tw.md)、
[`util/lib/README.tw.md`](util/lib/README.tw.md)、[`util/crypto/README.tw.md`](util/crypto/README.tw.md)。
