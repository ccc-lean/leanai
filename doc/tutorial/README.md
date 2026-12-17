# leanai 使用教學

> **Python 能做的，Lean 也能做。**
> leanai 是一套「電池全含」的 Lean 工具箱：陣列、表格、統計、繪圖、機器學習、
> 神經網路、資料庫、網頁、圖演算法、強化學習、桌面 GUI、影音處理，甚至一個
> 用 Lean 寫的 LLM 程式助理——全部在同一個 Lake 套件裡，一次 `lake build`、
> 一個 `import Leanai` 就到手。

這份教學寫給**會一點 Lean、熟悉 Python 生態**的讀者。每章先講直覺
（這個工具在 Python 世界對應什麼、解決什麼問題），再給完整可跑的程式，
最後整理常用 API 與練習題。所有範例都對應儲存庫裡真實存在的 API 與 demo，
指令都在**儲存庫根目錄**執行。

## 怎麼讀這份教學

不必從頭讀到尾。依你的興趣選一條路線：

| 路線 | 章節順序 | 適合誰 |
|---|---|---|
| 資料分析 | [00](00-getting-started.md) → [01](01-tensor.md) → [02](02-dataframe.md) → [03](03-rstat-rplot.md) → [04](04-ml.md) | 想用 Lean 做 pandas/sklearn 的事 |
| 深度學習 | [00](00-getting-started.md) → [01](01-tensor.md) → [05](05-nn.md) → [06](06-irnn.md) → [07](07-ai.md) | 想訓練/推論神經網路與小語言模型 |
| 應用開發 | [00](00-getting-started.md) → [08](08-web-html.md) → [09](09-db.md) → [12](12-gui-image-ffmpeg.md) → [13](13-agent.md) | 想寫網頁、資料庫、桌面與影音程式 |
| 演算法與推理 | [10](10-graph.md) → [11](11-world.md) → [14](14-expert-sym.md) → [15](15-ir.md) | 對圖、強化學習、專家系統、編譯器有興趣 |
| 工具與呈現 | [16](16-cli.md) → [17](17-office.md) → [18](18-notebook.md) → [19](19-anim.md) | 想做 CLI、Excel/PDF、互動頁面、數學動畫 |
| 進階 AI | [20](20-llm.md) → [21](21-typed-tensor.md) | 想跑公開 LLM 權重、把形狀寫進型別 |

## 章節總覽

| 章 | 主題 | 對應 Python | 學完能做什麼 |
|---|---|---|---|
| [00 入門](00-getting-started.md) | 安裝、建置、第一支程式 | pip / venv | 建置 leanai、跑執行檔、把 leanai 當相依套件 |
| [01 Tensor](01-tensor.md) | 多維陣列與線性代數 | NumPy / SciPy | 陣列運算、廣播、矩陣分解、隨機陣列 |
| [02 DataFrame](02-dataframe.md) | 型別化表格 | pandas | 讀 CSV、篩選排序、groupBy、join、describe |
| [03 統計與繪圖](03-rstat-rplot.md) | 分佈、檢定、迴歸、SVG 圖 | R / SciPy / matplotlib | t 檢定、線性迴歸、畫散佈/直方/箱形圖 |
| [04 機器學習](04-ml.md) | 古典 ML 模型 | scikit-learn | 迴歸、分類、聚類、交叉驗證 |
| [05 神經網路 nn](05-nn.md) | 純 CPU 深度學習 | PyTorch（精簡） | 自動微分、訓練 MLP/CNN/GPT、`.pt` 存取 |
| [06 加速神經網路 irnn](06-irnn.md) | JIT + GPU matmul | PyTorch（加速） | 用 MPS/CPU 後端加速訓練、AlphaZero |
| [07 模型總覽](07-ai.md) | `ai/` 與權重、lm | Hugging Face（小） | 載入權重生成、訓練學 Lean 的小模型 |
| [08 網頁與 HTML](08-web-html.md) | HTTP 伺服器/客戶端、爬蟲解析 | Flask + requests + BeautifulSoup | 寫 API、抓網頁、用 CSS selector 擷取 |
| [09 資料庫](09-db.md) | SQLite ORM 式存取 | SQLAlchemy + sqlite3 | 建表、參數化查詢、交易 |
| [10 圖演算法](10-graph.md) | BFS/Dijkstra/PageRank/MST | networkx | 最短路徑、連通分量、拓撲排序 |
| [11 強化學習](11-world.md) | gym 環境與 PPO | gym + stable-baselines | 跑 FrozenLake/CartPole、訓練 PPO |
| [12 GUI/影像/影音](12-gui-image-ffmpeg.md) | 桌面視窗、影像、影片 | Tauri / Pillow / moviepy | 開視窗、處理圖片、剪輯影片 |
| [13 程式助理](13-agent.md) | LLM agent | Claude Code / opencode | 設定金鑰、用工具完成程式任務 |
| [14 專家與符號](14-expert-sym.md) | 專家系統、貝氏網路、符號計算 | Prolog / pgmpy / sympy | 規則推理、機率推論、符號微分 |
| [15 IR 後端](15-ir.md) | 張量圖編譯器 | XLA / TVM（精簡） | 理解圖優化與三種後端 |
| [16 CLI 與終端機 UI](16-cli.md) | 宣告式 CLI、表格/進度條 | typer + rich | 子命令、型別化選項、自動 help、終端機排版 |
| [17 Excel 與 PDF](17-office.md) | .xlsx 讀寫、PDF 產生 | openpyxl / reportlab | DataFrame ↔ Excel、含圖表的 PDF 報告 |
| [18 互動式資料應用](18-notebook.md) | Streamlit 式資料頁面 | Streamlit | widget 控制參數、即時重算的 ML 遊樂場 |
| [19 數學動畫](19-anim.md) | 場景、時間軸、動畫 SVG/mp4 | manim | 把數學概念做成動畫 |
| [20 LLM 推論](20-llm.md) | safetensors、tokenizer、KV cache | llama.cpp / transformers | 跑 SmolLM2-135M 公開權重生成文字 |
| [21 形狀型別 Tensor](21-typed-tensor.md) | 形狀寫進型別 | （Lean 獨有） | 維度接錯編譯期就擋下、形狀版 MLP/GPT |
| [22 封包處理](22-packet.md) | 造封包、解析、pcap、即時擷取 | scapy + libpcap | Ether/IP/UDP/DNS 堆疊、sniff/sendp/sr1 |
| [附錄速查](appendix-cheatsheet.md) | 指令、路徑、疑難排解 | — | 忘記指令時查這裡 |

## 目錄佈局地圖

leanai 是**單一 Lake 套件**，每個子領域一個 `lean_lib`（`lakefile.lean` 以
`srcDir` 指向資料夾）。記住三個集中區，其餘都是基礎設施：

```
leanai/
├── ai/            # 模型相關程式與權重集中區
│   ├── nn/  irnn/  ml/        # 神經網路 / 加速版 / 古典 ML
│   ├── expert/ pexpert/ mc/   # 專家系統 / 貝氏網路 / 機率建模
│   ├── agent/ game/ ppo/      # 程式助理 / 五子棋 / PPO 訓練
│   ├── lm/               # 學 Lean 的小語言模型（獨立套件）
│   ├── llm/              # LLM 推論（SmolLM2 權重在 llm/weights/，不進 git）
│   └── weights/               # 訓練好的權重 .bin
├── data/             # 資料檔與資料程式集中區（Data 函式庫）
│   ├── Data/                  # DataFrame、MNIST 載入、Text、Datasets…
│   ├── mnist/                 # MNIST IDX（download.sh 下載）
│   └── corpus/                # 語料：gpt-zh.txt、lean-*.txt
├── sci/tensor/ sci/rstat/ sci/rplot/      # 陣列 / 統計 / 繪圖
├── web/ util/db/ util/crypto/ util/lib/      # 網頁 / 資料庫 / 雜湊 / 通用工具
├── sci/graph/ ai/world/ ir/          # 圖演算法 / RL 環境 / 編譯後端
├── util/gui/ util/image/ util/ffmpeg/        # 桌面 / 影像 / 影音
├── util/cli/ util/office/               # 命令列 UI / Excel+PDF
├── util/notebook/ sci/anim/            # Streamlit 式資料應用 / 數學動畫
└── sci/sym/ sci/ct/ util/tex/              # 符號計算 / 計算理論 / TeX
```

模組名不隨資料夾搬移而改變：`import NN`、`import IRNN`、`import ML`、
`import Tensor`、`import Data`、`import Web` 等照常使用；`import Leanai`
一次引入主要函式庫。

## 本教學的約定

- **指令都在儲存庫根目錄執行**（除非特別註明，例如 lm 在它自己的目錄）。
- 程式碼區塊標 `lean` 的是完整檔案內容或片段；標 `bash` 的是終端機指令。
- 「預期輸出」是實際執行結果的節錄；浮點數與計時在你的機器上可能略有不同。
- 隨機一律有種子（`Lib.Rng`，PCG32）：同種子必可重現，這是 leanai 的核心原則之一。
- 原生後端（ir、db、web TLS、gui、ffmpeg）按需建置，第一次用某個執行檔前
  先看該章的「前置步驟」；純 Lean 函式庫不需要任何後端。
- 速度定位：多數實作是樸素版，適合學習與小型模型；要加速訓練看
  [06 irnn](06-irnn.md)（macOS 走 Apple MPS GPU，Linux 走 CPU 後端）。

準備好了就從 [00 入門](00-getting-started.md) 開始。
