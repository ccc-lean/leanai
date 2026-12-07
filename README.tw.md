# leanai：Lean 數值、統計、矩陣、神經網路、機器學習與繪圖專案

[English](README.md) | [繁體中文](README.tw.md)

[![CI/CD](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml/badge.svg)](https://github.com/ccc-lean/leanai/actions/workflows/ci.yml)

專案名稱為 `leanai`，由九個子專案組成：`lib`（通用工具，含複數）、`tensor`（陣列）、`nn`（神經網路）、`rstat`（機率統計）、`rplot`（繪圖）、`ml`（機器學習）、`world`（強化學習環境）。

全部計算都在 Lean 內完成。本儲存庫採 monorepo 結構：根目錄是**單一** Lake 套件 `leanai`，為每個子領域宣告一個 `lean_lib`（以 `srcDir` 指向各資料夾），並提供總入口模組 `Leanai.lean`（`import Leanai` 即可一次引入全部，含 agent）。下游專案只需 `require leanai`，不會發生套件名衝突。資料夾與命名空間對應如下：

| 套件 | 說明 | 詳細文件 |
|---|---|---|
| `lib/` | 通用工具庫：PCG32 可重現亂數（`Lib.Rng`）、極簡 ZIP 讀寫（`Lib.Zip`，供 nn 的 `.pt` 支援使用）、複數（`Lib.Complex`）；tensor/rstat/ml 共用 | [`lib/README.tw.md`](lib/README.tw.md) |
| `tensor/` | 類似 NumPy 的多維陣列函式庫：廣播、軸向歸約、切片與形狀操作、零拷貝 View、矩陣乘法、行列式、反矩陣、線性方程組、Cholesky、QR/LU/SVD/特徵分解（含複數）、tensordot/einsum、自動微分、稀疏矩陣（CSR）、FFT/摺積/積分/距離/多項式、隨機陣列（`rand`/`randn`/`randPerm`/初始化） | [`tensor/README.tw.md`](tensor/README.tw.md) |
| `nn/` | 類似 PyTorch 的自動微分與神經網路套件，包含 Linear、Adam、小型 GPT、MNIST（MLP 與 CNN）、PyTorch `.pt` 格式模型檔存取（雙向互通） | [`nn/README.tw.md`](nn/README.tw.md) |
| `rstat/` | 類似 R 的機率統計函式庫：15+ 種分佈 d/p/q/r、描述統計、`t.test`、binom/prop/chisq/var/cor/wilcox/ks/anova 檢定、`lm` 統計推論、PCA、馬氏距離、可重現抽樣 | [`rstat/README.tw.md`](rstat/README.tw.md) |
| `rplot/` | 類似 R 基本繪圖的 SVG 繪圖函式庫：plot、lines、points、abline、hist、barplot、boxplot；`showPlots` 可啟動本機 HTTP 伺服器並在瀏覽器顯示（GUI） | [`rplot/README.tw.md`](rplot/README.tw.md) |
| `ml/` | 類似 scikit-learn 的機器學習套件：迴歸、羅吉斯迴歸、kNN、決策樹、k-means、前處理與評分指標；`ML.Plot` 搭配 rplot 把結果畫在瀏覽器 | [`ml/README.tw.md`](ml/README.tw.md) |
| `leanweb/` | 內嵌的 [LeanWeb](https://github.com/ccc-lean/leanweb) 框架：HTTP/1.1 + WebSocket 伺服器，供 world 的瀏覽器動畫使用；MIT 授權納入 leanai | [`leanweb/README.md`](leanweb/README.md) |
| `agent/` | 純 Lean 的程式助理（類 Claude Code / opencode）：OpenAI 相容 chat completions（NVIDIA `z-ai/glm-5.3-flash`、MiniMax `MiniMax-M3`；金鑰用 `NVIDIA_API_KEY`／`MINIMAX_API_KEY`），支援工具使用（bash／讀寫檔案／列目錄）與確認機制，REPL 與單次模式 | [`agent/README.tw.md`](agent/README.tw.md) |
| `db/` | SQLAlchemy 風格的資料庫套件：`Table`／`Column` DSL、參數化查詢、交易；驅動層為 Rust（sqlx + tokio）經 C ABI FFI — 今天支援 SQLite（內嵌），PostgreSQL 接續加入 | [`db/README.tw.md`](db/README.tw.md) |
| `world/` | 類似 Python gym 的強化學習環境：凍湖（FrozenLake）與小車倒立擺（CartPole）各有獨立執行檔，`render_mode` 由命令列決定（`ansi` 終端機文字動畫、`human` 經由內嵌的 `leanweb/` LeanWeb 套件 + WebSocket 在瀏覽器顯示動畫、`none` 只印摘要） | [`world/README.tw.md`](world/README.tw.md) |

`lib` 沒有依賴，可以獨立使用。`nn` 透過 `require tensor from "../tensor"` 依賴 `tensor`；`tensor` 依賴 `lib`（`Tensor.Random` 的亂數核心、`eigC` 所需的複數）；`rstat` 依賴 `tensor`（矩陣運算）與 `lib`（亂數、抽樣）；`rplot` 依賴 `rstat`；`ml` 依賴 `lib`、`tensor`、`rstat` 與 `rplot`；`agent` 依賴 `leanweb`（HTTPS 客戶端；連結 agent 執行檔需要其 Rust TLS 後端）；`db` 依賴其 Rust 後端（`sh db/build.sh` 建置，連結 db 執行檔時需要）；`world` 依賴 `leanweb`（內嵌在 `leanweb/` 的 LeanWeb 框架，MIT；其 Rust TLS 後端只在連結執行檔時需要，以 `sh leanweb/tls/build.sh` 建置），因此這些資料夾必須放在同一層。根目錄的 `lake-manifest.json` 記錄這些本地依賴，需一併提交到 Git。

命名規則：子專案的資料夾、Lake 套件與 Lean 命名空間都不再加 `lean` 後綴，對應如下：

| 子專案 | 資料夾 / 套件 | Lean 命名空間（import 名稱） |
|---|---|---|
| 通用工具 | `lib` | `Lib`（複數在 `Lib.Complex`，仍用 `Complex` 命名空間） |
| 陣列 | `tensor` | `Tensor` |
| 神經網路 | `nn` | `NN` |
| 機率統計 | `rstat` | `RStat` |
| 繪圖 | `rplot` | `RPlot`（繪圖結構型別為 `Plot`） |
| 機器學習 | `ml` | `ML` |
| 強化學習環境 | `world` | `World` |

## 目錄結構

```
(根目錄)
├── lakefile.lean           # 單一套件 leanai：每個子資料夾一個 lean_lib（srcDir）
├── lake-manifest.json      # 根套件的依賴鎖定檔
├── lean-toolchain          # leanprover/lean4:v4.36.0
├── Leanai.lean             # 總入口：import Lib / Tensor / Complex / NN / RStat / RPlot / ML / World
├── README.md               # 本文件（英文版；繁中版為 README.tw.md）
├── lib/                    # 通用工具（PCG32 亂數、ZIP、複數）；原始碼在 Lib/
│   ├── Lib.lean
│   ├── Lib/                # Rng.lean、Zip.lean、Complex.lean（原 complex/ 套件併入）
│   ├── RngDemo.lean
│   ├── ZipDemo.lean
│   └── ComplexDemo.lean
├── tensor/                 # 陣列函式庫
│   ├── lakefile.lean
│   ├── lean-toolchain      # leanprover/lean4:v4.36.0
│   ├── Tensor.lean
│   ├── Tensor/             # Core、Ops、Linalg、Shape、UFunc、Matrix、Decomp、CMatrix、Numerics、AutoDiff、Sparse、View、Random
│   └── Demo.lean
├── nn/                     # 自動微分、神經網路、範例
│   ├── README.md           # nn 的完整說明與訓練結果（README.tw.md 為中文版）
│   ├── NN/                 # 函式庫原始碼
│   ├── Demo.lean           # 線性迴歸、XOR、梯度檢查
│   ├── GptMain.lean        # 執行檔 gpt：字元級 GPT
│   ├── MnistMain.lean      # 執行檔 mnist：MNIST（MLP／CNN）
│   ├── input.txt           # GPT 的訓練語料
│   └── data/               # MNIST 的 IDX 資料檔
├── rstat/                  # 機率統計（R 風格 API，依賴 tensor 與 lib）
│   ├── README.md
│   ├── RStat/              # Special、Descriptive、Format、Htest、Dist、Tests、Lm、Multivar、Scaler
│   ├── tests/              # 與 SciPy 比對的驗證（207 項）
│   └── Demo.lean
├── rplot/                  # SVG 繪圖（R 風格 API，依賴 rstat）
│   ├── README.md
│   ├── RPlot/              # Core、Render、Api、Server（瀏覽器 GUI）
│   ├── examples/           # Demo.lean（SVG 檔）、GuiDemo.lean（GUI）與產生的 SVG 範例
│   └── tests/
├── ml/                     # 機器學習（scikit-learn 風格 API，依賴 lib、tensor、rstat、rplot）
│   ├── README.md
│   ├── ML/                 # Datasets、Metrics、Preprocess、LinearModel、Neighbors、Tree、Cluster、NaiveBayes、Svm、Forest、Plot
│   ├── tests/Check.lean    # 12 項結構性測試
│   ├── Demo.lean           # 終端機示範
│   └── PlotDemo.lean       # 訓練後畫圖並在瀏覽器顯示
└── world/                  # 強化學習環境（gym 風格 API，文字渲染）
    ├── README.md
    ├── World/              # FrozenLake（凍湖）、CartPole（小車倒立擺）、Env（render_mode）、WebAnim（呈現工具）
    ├── Demo.lean           # 文字示範（路線、打滑、平衡策略、render_mode）
    ├── FrozenLakeMain.lean # 執行檔 frozenlake：ansi/human/none（root 需在 lib 外）
    ├── CartPoleMain.lean   # 執行檔 cartpole：ansi/human/none
    └── Main.lean           # 執行檔 world：隨機策略模擬

├── leanweb/                # 內嵌的 LeanWeb 網頁框架（WebSocket 動畫用；MIT）
    ├── LeanWeb/            # HTTP/1.1 + WebSocket 伺服器、Rust 後端 TLS
    ├── lakefile.lean       # （未使用；leanweb 的 lib 由根 lakefile 宣告）
    └── tls/                # Rust TLS 後端（`sh tls/build.sh` 建置；只有執行檔需要）
```

## 環境需求

- [elan](https://github.com/leanprover/elan)（Lean 的版本管理器）。
- Lean **4.36.0**，由根目錄的 `lean-toolchain` 自動安裝，不需要手動設定。

```bash
# macOS / Linux 安裝 elan
curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh
```

安裝後重新開啟終端機，確認 `lake --version` 有輸出。

## 快速開始

```bash
lake build                        # 在儲存庫根目錄編譯全部七個子套件與總入口 Leanai
```

`lake build` 第一次執行大約需要數分鐘。之後的修改只會重新編譯有變動的檔案。

編譯完成後，在 Lean 檔案中寫 `import Leanai` 即可使用全部七個部分；也可以只 `import Lib`、`import Tensor`、`import NN`、`import RStat`、`import RPlot`、`import ML`、`import World` 其中之一。

## 各範例指令一覽

以下指令都在儲存庫根目錄執行（Lake 會自動解析工作區內各子套件的模組與執行檔）；標註 `cd` 的範例因以相對路徑讀寫檔案，需先切換到該子套件目錄。

| 範例 | 指令 | 大約耗時 |
|---|---|---|
| tensor 陣列運算 | `lake env lean --run tensor/Demo.lean` | 數秒 |
| lib 亂數示範 | `lake env lean --run lib/RngDemo.lean` | 數秒 |
| lib ZIP 示範 | `lake env lean --run lib/ZipDemo.lean` | 數秒 |
| lib 複數運算 | `lake env lean lib/ComplexDemo.lean` | 數秒 |
| nn 自動微分與 XOR | `lake env lean nn/Demo.lean` | 約 20 秒 |
| rstat 描述統計與 t 檢定 | `lake env lean --run rstat/Demo.lean` | 約 20 秒 |
| rplot 繪圖範例 | `lake env lean --run rplot/examples/Demo.lean` | 數秒 |
| rplot 瀏覽器 GUI | `lake env lean --run rplot/examples/GuiDemo.lean`（Ctrl-C 結束） | 數秒 |
| ml 機器學習示範 | `lake env lean --run ml/Demo.lean` | 數秒 |
| ml 繪圖（瀏覽器） | `lake env lean --run ml/PlotDemo.lean`（Ctrl-C 結束） | 數秒 |
| ml 結構性測試 | `lake env lean --run ml/tests/Check.lean` | 數秒 |
| world 文字環境示範 | `lake env lean world/Demo.lean` | 數秒 |
| world 隨機策略模擬 | `lake exe world 5` | 數秒 |
| 程式助理（單次，需 API 金鑰） | `lake exe agent "列出 agent/ 目錄"` | 數秒～數分鐘 |
| 程式助理 REPL | `lake exe agent`（需環境變數金鑰） | 互動 |
| db 示範（記憶體 SQLite） | `sh db/build.sh && lake build dbtest dbdemo && ./.lake/build/bin/dbdemo` | 數秒 |
| db 測試（10 項） | `./.lake/build/bin/dbtest` | 數秒 |
| 字元級 GPT | `lake exe gpt nn/input.txt 4000` | 約 1 分鐘 |
| MNIST（MLP） | `lake exe mnist mlp 1000 60000` | 約 3 分鐘 |
| MNIST（CNN） | `lake exe mnist cnn 1000 10000` | 約 10 分鐘 |

每個範例的參數說明、預期輸出與實測的訓練結果，請見 [`nn/README.tw.md`](nn/README.tw.md)。

## 主要結果摘要

- **tensor**：陣列運算結果與手算一致；矩陣功能（det = 10、`inv @ A = I`、`solve` 解為 (0.1, 0.3)、Cholesky 的 LLᵀ 還原、主特徵值 5 與特徵向量 (0.894, 0.447)）皆已驗證。分解功能：QR 的 Q 正交且 QR = A、LU 的 PA = LU、Jacobi 特徵分解還原原矩陣、SVD 的 UΣVᵀ 還原、一般特徵分解得特徵值 [5, 2] 且 A v = λ v；複數特徵分解（Wilkinson 位移 QR）對旋轉矩陣得共軛特徵值 ±i 且 A v = λ v。
- **lib 複數（`Lib.Complex`）**：四則、共軛、模長、幅角、尤拉公式 `exp(iπ) ≈ -1`、負實數主平方根 `sqrt(-1) = i`、極座標互換，結果皆與手算一致。
- **nn 線性迴歸**：學到 `y = 2x + 1`，loss 為 0.000000。
- **nn XOR**：loss 0.000421，預測正確。
- **字元級 GPT**：4000 步後能生成以換行結束的中文短句，句型取自語料。
- **MNIST**：MLP 200 步測試準確率 86.5%；CNN 300 步測試準確率 89.6%（測試集前 1000 筆）。
- **rplot**：五種圖（散佈、折線、直方圖、長條、箱形）的 SVG 已產生並目視檢查，結構性測試 5 項全部通過。
- **rstat**：`t.test` 的 t 統計量、自由度、p 值與信賴區間，以及 15 種連續與離散分佈（常態、t、卡方、F、指數、均勻、伽瑪、Beta、魏伯、洛吉斯、柯西、二項、卜瓦松、幾何、負二項）的 d/p/q 函數，與 SciPy 比對 117 項全部一致（相對誤差 1e-7 以內）；`r*` 亂數函數的抽樣均值與標準差都符合理論值。
- **ml**：線性迴歸還原 y = 2x + 1（R² 0.9988）、羅吉斯迴歸可分資料訓練準確率 100%、k-means 正確分開兩群，12 項結構性測試全部通過。
- **world**：凍湖成功路線到達目標得 1.0 分、失敗路線正確掉進洞；倒立擺固定推力約 9 步結束、平衡策略可撐滿 500 步（累計獎勵 500），數值與 gym CartPole-v1 的 Euler 離散化一致。

以上數字是在 Linux 容器中以 Lean 4.36.0 實際執行的結果，你的機器上會略有不同。

## 已知限制

tensor 相對 NumPy/SciPy 的功能藍圖（已全部完成）見 [`doc/roadmap1_tensor.md`](doc/roadmap1_tensor.md)；rstat 的統計功能藍圖（含 ml 功能搬遷計畫，已全部完成）見 [`doc/roadmap2_rstat.md`](doc/roadmap2_rstat.md)；rplot 的繪圖功能藍圖（第一至四階段完成）見 [`doc/roadmap3_rplot.md`](doc/roadmap3_rplot.md)；ml 的功能藍圖（sklearn 風格資料集與經典方法）見 [`doc/roadmap4_ml.md`](doc/roadmap4_ml.md)。

- 所有陣列運算都是樸素實作，速度遠慢於 PyTorch 或 NumPy，適合學習與小型模型。
- GPT 只有單層、單頭注意力，沒有 LayerNorm、Dropout，也沒有 batch 訓練。
- CNN 只有一層卷積，沒有 batch normalization。
- 沒有 GPU 支援。
- rstat 目前只實作 `t.test`，沒有其他檢定與公式介面；亂數函數用 `IO.rand`，沒有 `set.seed`。
- ml 的演算法都是樸素實作（決策樹遍歷候選門檻、kNN 全比對、k-means 不含 k-means++），適合學習與小資料集。

## 疑難排解

- **`no configuration file ... lakefile`**：`lake` 必須在儲存庫根目錄（唯一套件）下執行。
- **找不到 tensor**：確認 `tensor/` 與 `nn/` 位於同一層，且在根目錄執行過 `lake update` 產生 `lake-manifest.json`。
- **`lake exe mnist` 找不到檔案**：在 `nn/` 目錄下執行，程式以相對路徑 `data/` 讀取資料。
- **版本錯誤**：確認 `lean --version` 為 4.36.0。
- **rstat 的 `tests/run_check.sh`**：需要 `pip install scipy`。
- **`ignoring missing manifest` 警告**：不影響編譯，可以忽略。

更多內容請見 [`nn/README.tw.md`](nn/README.tw.md)（神經網路與訓練結果）與 [`ml/README.tw.md`](ml/README.tw.md)（機器學習）。
