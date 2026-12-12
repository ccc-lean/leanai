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
  整個技術棧到手。這不是數學函式庫，而是通用工具箱。

如果你熟悉 Python，對應關係一目了然：

| Python 世界 | leanai |
|---|---|
| NumPy | `tensor` |
| pandas / R | `rstat` |
| scikit-learn | `ml` |
| PyTorch（精簡版） | `nn` |
| matplotlib | `rplot` |
| SQLAlchemy + sqlite3 | `db` |
| Flask / FastAPI + requests / httpx | `web` |
| gym | `world` |
| hashlib | `crypto` |
| Claude Code / opencode | `agent` |
| batteries / stdlib 額外工具 | `lib` |

全部以 Lean 本身實作、端到端、可重現（隨機處處有種子）。只有兩個小而清楚隔離的
原生後端透過 FFI 使用：資料庫的 Rust **sqlx** 驅動，與 TLS 的 Rust **rustls** 後端——
兩者都收錄在本儲存庫中，按需建置。

## 十個子套件

| 套件 | 說明 | 對應 | 詳細文件 |
|---|---|---|---|
| `lib/` | 通用工具：PCG32 可重現亂數、極簡 ZIP 讀寫、複數 | stdlib 額外工具 | [`lib/README.tw.md`](lib/README.tw.md) |
| `tensor/` | NumPy 風格多維陣列：廣播、歸約、切片與形狀操作、零拷貝 View、線性代數（det/inv/solve/Cholesky/QR/LU/SVD/eig）、tensordot/einsum、自動微分、CSR 稀疏、FFT/摺積/積分、隨機陣列 | NumPy / SciPy | [`tensor/README.tw.md`](tensor/README.tw.md) |
| `model/nn/` | 神經網路：tape 自動微分、Linear/Adam/AdamW、dropout、minibatch 訓練、小型 GPT、MNIST（MLP 與 CNN）、PyTorch `.pt` 模型檔雙向存取 | PyTorch（精簡） | [`model/nn/README.tw.md`](model/nn/README.tw.md) |
| `rstat/` | R 風格統計：15+ 種分佈 d/p/q/r、描述統計、`t.test`、binom/prop/chisq/var/cor/wilcox/ks/anova 檢定、`lm` 推論、PCA、馬氏距離、可重現抽樣 | R / SciPy | [`rstat/README.tw.md`](rstat/README.tw.md) |
| `rplot/` | R base graphics 風格 SVG 繪圖：plot、lines、points、abline、hist、barplot、boxplot；瀏覽器 GUI | matplotlib / R 繪圖 | [`rplot/README.tw.md`](rplot/README.tw.md) |
| `model/ml/` | scikit-learn 風格機器學習：Linear/Ridge/Lasso/Logistic、kNN、決策樹、森林、單純貝氏、k-means、PCA、交叉驗證與網格搜尋、資料集經 `Data.Datasets` | scikit-learn | [`model/ml/README.tw.md`](model/ml/README.tw.md) |
| `db/` | SQLAlchemy 風格資料庫層：`Table`／`Column` DSL、參數化查詢、交易；今天支援 SQLite（Rust/sqlx 驅動），PostgreSQL 接續 | SQLAlchemy + sqlite3 | [`db/README.tw.md`](db/README.tw.md) |
| `web/` | 網頁框架：HTTP/1.1 伺服器（路由、中介層、靜態檔、session、CORS、SSE）、WebSocket、HTTPS 客戶端與爬蟲 | Flask/FastAPI + requests | [`web/README.tw.md`](web/README.tw.md) |
| `crypto/` | 純 Lean 雜湊與編碼：SHA-1、SHA-256/HMAC、Base64 | hashlib / base64 | [`crypto/README.tw.md`](crypto/README.tw.md) |
| `world/` | gym 風格強化學習環境：FrozenLake 與 CartPole，`render_mode` 由命令列決定（`ansi` 文字動畫／`human` 瀏覽器動畫／`none`） | gym | [`world/README.tw.md`](world/README.tw.md) |
| `ir/` | 可編譯的張量程式圖（含加速後端）：SSA 圖、形狀推導、驗證器、求值器、JSON 序列化；Cranelift CPU JIT（逐元素）、Apple MPS GPU matmul、LLVM IR（`.ll`）輸出 | XLA / TVM（精簡） | [`ir/README.md`](ir/README.md) |
| `model/irnn/` | 建構在 `ir/` 後端上的加速神經網路：tape 自動微分（Cranelift JIT 逐元素 + MPS GPU matmul）；與 `model/nn/` 範例完全對齊（Sequential/fit/minibatch、dropout、AdamW、MNIST MLP 與 CNN、字元級 GPT 含 checkpoint）——nn 維持純 CPU，不依賴 ir | PyTorch（加速版） | [`model/irnn/README.md`](model/irnn/README.md) |
| `gui/` | 在 Lean 中建立桌面視窗：Rust/Tauri + 系統 WebView（WebKitGTK / WebKit）、字串與 JSON 協定、`eval`、背景計算 + 主執行緒派送、資源目錄、自訂 `leanaigui://` scheme | Electron / Tauri（精簡） | [`gui/README.md`](gui/README.md) |
| `model/agent/` | 純 Lean 的程式助理（類 Claude Code / opencode）：OpenAI 相容 chat completions（NVIDIA、MiniMax）、工具使用（bash／讀寫檔案／列目錄）與確認機制、REPL 與單次模式 | Claude Code / opencode | [`model/agent/README.tw.md`](model/agent/README.tw.md) |
| `ffmpeg/` | 基於 FFmpeg/libav 的影音處理：探測、剪輯轉檔、畫格 → 張量、音訊 → PCM 與 STFT、編碼、濾鏡、逐畫格 `Movie.mapFrames`、字幕燒錄 | ffmpeg-python + PyAV + moviepy | [`ffmpeg/README.tw.md`](ffmpeg/README.tw.md) |
| `image/` | 純 Lean 影像處理（命令列 `imgtool` + 函式庫）：BMP/PNG/JPEG/PPM 編解碼、濾鏡、Canny、色彩空間 | Pillow / OpenCV（精簡版） | [`image/README.md`](image/README.md) |
| `model/expert/` | Lean 專家系統（Datalog 風格）：後向鏈結、回溯、推理追蹤、詢問使用者，以及 `expert` DSL | Prolog／CLIPS（精簡版） | [`model/expert/README.md`](model/expert/README.md) |
| `model/pexpert/` | 機率式專家系統：貝氏網路（noisy-OR）、變數消去、列舉交叉驗證，以及機率 DSL | Hugin／pgmpy（精簡版） | [`model/pexpert/README.md`](model/pexpert/README.md) |

## 怎麼組合

儲存庫是 monorepo：**單一 Lake 套件 `leanai`**，為每個子領域宣告一個 `lean_lib`
（以 `srcDir` 指向各資料夾），加上總入口模組 `Leanai.lean`——`import Leanai` 一次引入
全部。下游專案只需 `require leanai`，不會發生套件名衝突。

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
（`sh web/tls/build.sh`、`sh db/build.sh` —— Rust/cargo 只在連結使用它們的
執行檔時需要）。

## 目錄結構

```
(root)
├── lakefile.lean           # 單一套件 leanai：每個子資料夾一個 lean_lib（srcDir）
├── lean-toolchain          # leanprover/lean4:v4.36.0
├── Leanai.lean             # 總入口：引入所有函式庫
├── README.md               # 本文件（英文版）
├── lib/                    # 通用工具；原始碼在 Lib/
│   ├── Lib.lean
│   ├── Lib/                # Rng.lean、Zip.lean、Complex.lean
│   ├── RngDemo.lean
│   ├── ZipDemo.lean
│   └── ComplexDemo.lean
├── tensor/                 # 陣列函式庫
│   ├── Tensor.lean
│   ├── Tensor/             # Core、Ops、Linalg、Shape、UFunc、Matrix、Decomp、CMatrix、Numerics、AutoDiff、Sparse、View、Random
│   └── Demo.lean
├── model/nn/                     # 自動微分、神經網路、範例
│   ├── README.md
│   ├── NN/                 # Autograd、Layers、Optim、Adam、Transformer、Text、MNIST、PT
│   ├── Demo.lean           # 線性迴歸、XOR、minibatch、dropout 檢查
│   ├── GptMain.lean        # gpt 執行檔：字元級 GPT
│   ├── MnistMain.lean      # mnist 執行檔：MNIST（MLP/CNN）
│   ├── tests/              # .pt 模型檔測試
├── rstat/                  # 機率統計（R 風格 API）
│   ├── RStat/              # Special、Descriptive、Format、Htest、Dist、Tests、Lm、Multivar、Scaler
│   ├── tests/              # 與 SciPy 比對的驗證（207 項）
│   └── Demo.lean
├── rplot/                  # SVG 繪圖（R 風格 API）
│   ├── RPlot/              # Core、Render、Api、Server（瀏覽器 GUI）
│   ├── examples/           # Demo.lean（SVG 檔）、GuiDemo.lean（GUI）
│   └── tests/
├── model/ml/                     # 機器學習（scikit-learn 風格 API）
│   ├── ML/                 # Datasets、Metrics、Preprocess、LinearModel、Neighbors、Tree、Cluster、NaiveBayes、Svm、Forest、ModelSelect、Decompose、Plot
│   ├── tests/Check.lean    # 40 項結構性測試
│   ├── Demo.lean
│   └── PlotDemo.lean
├── db/                     # SQLAlchemy 風格資料庫層（Rust/sqlx 驅動經 FFI）
│   ├── DB/                 # Value、Conn（FFI + 交易）、Core（Table/Column DSL）
│   ├── rs/                 # Rust crate：sqlx + tokio 驅動（SQLite；PostgreSQL 接續）
│   ├── c/leanai_db.c       # Lean FFI 薄包裝
│   ├── build.sh            # 建置 Rust 靜態函式庫
│   ├── DbMain.lean         # dbdemo 執行檔
│   └── DbTestMain.lean     # dbtest 執行檔（10 項測試）
├── web/                    # 網頁框架：HTTP/1.1 伺服器、WebSocket、HTTPS 客戶端（Rust TLS）
│   ├── Web/                # App、Http、Net、WebSocket、Hub、Client、Session、Tls.Ffi 等
│   ├── examples/           # Demo.lean（路由/SSE/WS 回顯）、WebApp.lean（留言板）
│   └── tls/                # Rust TLS 後端（`sh web/tls/build.sh` 建置；只有執行檔需要）
├── crypto/                 # SHA-1、SHA-256/HMAC、Base64（純 Lean）
├── world/                  # 強化學習環境（gym 風格 API）
│   ├── World/              # FrozenLake、CartPole、Env（render_mode）、WebAnim（瀏覽器動畫）
│   ├── Demo.lean
│   ├── FrozenLakeMain.lean # frozenlake 執行檔：ansi/human/none
│   ├── CartPoleMain.lean   # cartpole 執行檔：ansi/human/none
│   └── Main.lean           # world 執行檔：隨機策略模擬
├── model/agent/                  # 程式助理（LLM 對話＋工具）
│   ├── Agent/              # LLM.lean（供應商）、Tools.lean、Cli.lean（代理迴圈）
│   ├── AgentMain.lean      # agent 執行檔：REPL／單次模式
│   └── tests/              # 離線測試（不需要 API 金鑰）
├── model/weights/          # trained weights (.bin)
├── model/ppo/              # PPO training (world_ppo)
├── model/lm/          # Lean language model (standalone package)
└── data/                   # datasets, corpora, data code (Data lib)
    ├── mnist/              # MNIST IDX (download.sh; gitignored)
    ├── corpus/             # gpt-zh.txt, lean-pretrain.txt, lean-finetune.txt
    └── Data/               # DataFrame, MNIST, Text, Datasets, Preprocess, Scaler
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

編譯完成後，`import Leanai` 即可使用整個技術棧；也可以只引入單一函式庫：
`Lib`、`Tensor`、`NN`、`RStat`、`RPlot`、`ML`、`World`、`Web`、`Agent`、`DB`、`Crypto`。

## 各範例指令一覽

以下指令都在儲存庫根目錄執行。

| 範例 | 指令 | 大約耗時 |
|---|---|---|
| tensor 陣列運算 | `lake env lean --run tensor/Demo.lean` | 數秒 |
| lib 亂數／ZIP／複數示範 | `lake env lean --run lib/RngDemo.lean` · `--run lib/ZipDemo.lean` · `lib/ComplexDemo.lean` | 數秒 |
| nn 自動微分與 XOR | `lake env lean model/nn/Demo.lean` | 約 20 秒 |
| rstat 描述統計與 t 檢定 | `lake env lean --run rstat/Demo.lean` | 約 20 秒 |
| rplot 繪圖範例 | `lake env lean --run rplot/examples/Demo.lean` | 數秒 |
| rplot 瀏覽器 GUI | `lake env lean --run rplot/examples/GuiDemo.lean`（Ctrl-C 結束） | 數秒 |
| ml 機器學習示範 | `lake env lean --run model/ml/Demo.lean` | 數秒 |
| ml 繪圖（瀏覽器） | `lake env lean --run model/ml/PlotDemo.lean`（Ctrl-C 結束） | 數秒 |
| ml 結構性測試（40 項） | `lake env lean --run model/ml/tests/Check.lean` | 數秒 |
| world 文字環境示範 | `lake env lean world/Demo.lean` | 數秒 |
| world 隨機策略模擬 | `lake exe world --episodes 5` | 數秒 |
| world 瀏覽器動畫 | `sh web/tls/build.sh && lake build frozenlake cartpole && lake exe cartpole human` | 數秒 |
| db 示範（記憶體 SQLite） | `sh db/build.sh && lake build dbdemo && ./.lake/build/bin/dbdemo` | 數秒 |
| db 測試（10 項） | `./.lake/build/bin/dbtest` | 數秒 |
| 程式助理（單次，需 API 金鑰） | `lake exe agent "列出 model/agent/ 目錄"` | 數秒～數分鐘 |
| 程式助理 REPL | `lake exe agent`（需環境變數金鑰） | 互動 |
| 字元級 GPT | `lake exe gpt data/corpus/gpt-zh.txt 4000` | 約 1 分鐘 |
| MNIST（MLP） | `lake exe mnist mlp 1000 60000` | 約 3 分鐘 |
| MNIST（CNN） | `lake exe mnist cnn 1000 10000` | 約 10 分鐘 |

各範例的參數說明、預期輸出與實測訓練結果，請見各套件的 README
（`model/nn/`、`model/ml/`、`db/`、`model/agent/`、`world/` 等）。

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

以上數字是在 Linux 與 macOS 上以 Lean 4.36.0 實際執行的結果，你的機器會略有不同。

## 已知限制

功能藍圖：tensor 對 NumPy/SciPy（[`doc/md/roadmap1_tensor.md`](doc/md/roadmap1_tensor.md)）、
rstat（[`doc/md/roadmap2_rstat.md`](doc/md/roadmap2_rstat.md)）、
rplot（[`doc/md/roadmap3_rplot.md`](doc/md/roadmap3_rplot.md)）、
ml（[`doc/md/roadmap4_ml.md`](doc/md/roadmap4_ml.md)）。

- 所有陣列運算都是樸素實作，速度遠慢於 PyTorch 或 NumPy，適合學習與小型模型。
- GPT 只有單層、單頭注意力，沒有 LayerNorm、Dropout，也沒有 batch 訓練。
- CNN 只有一層卷積，沒有 batch normalization。
- 沒有 GPU 支援。
- `db` 目前支援 SQLite（PostgreSQL 是下一個驅動）；blob 以大小佔位呈現。
- `agent` 每回合一次工具呼叫、每次送出完整對話歷史，且文字型工具協定需要遵循度好的模型。
- ml 的演算法都是樸素實作（決策樹遍歷候選門檻、kNN 全比對、k-means 不含 k-means++），適合學習與小資料集。

## 疑難排解

- **`no configuration file ... lakefile`**：`lake` 必須在儲存庫根目錄（唯一套件）下執行。
- **`lake exe mnist` 找不到檔案**：在根目錄執行；資料路徑 `data/mnist/` 已寫死（IDX 檔不存在時先執行 `sh data/mnist/download.sh`）。
- **連結器錯誤提及 `leanai_db` / `leanweb_tls`**：先建置 Rust 後端（`sh db/build.sh`、`sh web/tls/build.sh`）——只有執行檔需要。
- **版本錯誤**：確認 `lean --version` 為 4.36.0。
- **rstat 的 `tests/run_check.sh`**：需要 `pip install scipy`。
- **`ignoring missing manifest` 警告**：不影響編譯，可以忽略。

專案網站在 [ccc-lean.github.io/leanai](https://ccc-lean.github.io/leanai/tw/)（原始檔在 `doc/website/`，由 CI 部署到 GitHub Pages；繁中版在 [`tw/`](https://ccc-lean.github.io/leanai/tw/)）。

更多內容請見各套件 README：[`model/nn/README.tw.md`](model/nn/README.tw.md)、
[`model/ml/README.tw.md`](model/ml/README.tw.md)、[`db/README.tw.md`](db/README.tw.md)、
[`model/agent/README.tw.md`](model/agent/README.tw.md)、[`web/README.tw.md`](web/README.tw.md)、
[`world/README.tw.md`](world/README.tw.md)、[`rstat/README.tw.md`](rstat/README.tw.md)、
[`rplot/README.tw.md`](rplot/README.tw.md)、[`tensor/README.tw.md`](tensor/README.tw.md)、
[`lib/README.tw.md`](lib/README.tw.md)、[`crypto/README.tw.md`](crypto/README.tw.md)。
