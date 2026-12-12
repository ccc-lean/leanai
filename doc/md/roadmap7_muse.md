# leanai 擴充藍圖（Muse 提案）：Python 能做的，Lean 也能做

接續 [`roadmap1_tensor.md`](roadmap1_tensor.md) 至 [`roadmap6_ir.md`](roadmap6_ir.md)。
前六份藍圖是逐一套件補完（tensor → rstat → rplot → ml → nn → ir）；
本藍圖換一個角度：以 **Python 生態的覆蓋面**為座標，盤點 leanai 還缺什麼、
先補什麼。狀態：**已完成**（2026-12-12 確認 R1–R5，同日十三項全數實作並驗證；收尾進行中：教學補章、exe 遷移 Cli、instruct+多輪 CLI、ir 加速 LLM）。

## 定位

leanai 的目標不是證明數學，而是做一門通用語言的完整工具箱：
**Python 能做的，Lean 也能做**——而且在 Lean 的主場（型別、證明）做得更好。
擴充方向因此分三類：

1. **補 Python 日常主力缺口**：pandas、BeautifulSoup、networkx、datetime/regex 等。
2. **組裝旗艦產品**：零件已有（util/gui/rplot/web/irnn/ffmpeg），缺組裝層（Notebook、LLM 推論、動畫）。
3. **Lean 獨有優勢**：形狀型別 Tensor、可驗證函式庫、編譯期測試——Python 做不到的差異化。

## 現況覆蓋（Python 對應）

| Python | leanai | Python | leanai |
|---|---|---|---|
| NumPy/SciPy | `tensor` | scikit-learn | `ml`（→ `ai/ml`） |
| PyTorch | `nn`、`irnn`（→ `ai/`） | R 統計/SciPy stats | `rstat` |
| matplotlib | `rplot` | SQLAlchemy+sqlite | `db` |
| Flask/requests | `web` | hashlib | `crypto` |
| gym | `world` | XLA/TVM | `ir` |
| Electron/Tauri | `gui` | Claude Code 式 agent | `agent`（→ `ai/agent`） |
| util/ffmpeg/moviepy | `ffmpeg` | Pillow/OpenCV | `image` |
| Prolog/CLIPS | `expert`（→ `ai/expert`） | 貝氏網路 | `pexpert`（→ `ai/pexpert`） |
| sympy | `sym` | PyMC | `mc`（→ `ai/mc`） |

（2026-12-12 重構已執行：模型相關集中 `ai/`、資料與資料程式集中 `data/`、
語料集中 `data/corpus/`。）

已查證的缺口（全樹 grep 無 `dataframe`/`regex`/`datetime` 模組）：
pandas、BeautifulSoup、networkx、datetime、regex、pathlib、typer/rich、
openpyxl/PDF、Notebook/Streamlit、LLM 推論、BPE tokenizer、manim 式動畫。

## 規劃原則

- **API 對齊 Python 慣例**，但保持 Lean 風格：純函數核心、IO 在邊界、
  亂數走 `Lib.Rng`、錯誤用 `Except`/`Option` 而非例外。
- **新項目落在重構後佈局**：資料相關進 `data/`（新 `Data` lib）、
  模型相關進 `ai/`、基礎設施比照現有子套件各自成 lib。
- **每個項目附驗收標準**：demo 或測試可重現地證明「能做 Python 那件事」，
  數值類與 Python/scipy 對照（比照 rstat 的 207 項比對作法）。
- **規模標記**：S（數天）、M（一至兩週）、L（一個月級）。先 S/M 後 L，
  每階段結束都有可展示成果。

## 第一類：補 Python 日常主力缺口

### 1. DataFrame（pandas）— 規模 M，優先級最高 ✅ 已完成（2026-12-12，`data/Data/DataFrame.lean`，45/45 測試、與 pandas 對照）

- **內容**：有欄位名與型別的表格；CSV/TSV 讀寫；選欄、filter、排序；
  groupby 聚合（sum/mean/count）；merge/join；describe 統計摘要；缺值處理。
- **落點**：`data/Data/DataFrame.lean`（`Data` lib），與 `data/mnist/`、
  `data/corpus/` 同住；欄位底層用 `tensor` NDArray 或型別化欄位（`Column α`）。
- **接點**：rstat（統計）、ml（特徵輸入）、rplot（直接繪圖）、
  `Data.Datasets`（iris 等；回傳 DataFrame 為後續工作）。
- **驗收**：讀 iris CSV → groupby 物種求平均 → rplot 出圖，全程 Lean；
  結果與 pandas 對照一致。
- **理由**：Python 使用者每天摸的就是它，是目前最大的覆蓋缺口；
  且與 `data/` 重構天然契合。

### 2. HTML 解析（BeautifulSoup）— 規模 M ✅ 已完成（2026-12-12，`web/Web/Html.lean`，55/55 測試、與 BeautifulSoup 對照）

- **內容**：HTML parser（容錯）、DOM 樹、CSS selector（tag/class/id/後代）、
  文字/屬性擷取。
- **落點**：`web/Web/Html.lean`（已完成）。
- **接點**：`web` 爬蟲抓回來直接解析；`agent` 的 web 工具受益。
- **驗收**：抓一個真實網頁、selector 擷取標題列表，與 BeautifulSoup 結果對照。

### 3. 圖演算法（networkx）— 規模 M ✅ 已完成（2026-12-12，`sci/graph/`，50/50 測試、與 networkx 對照、BFS 可達性定理）

- **內容**：鄰接表圖（有向/無向、加權）；BFS/DFS、最短路徑（Dijkstra）、
  連通分量、拓撲排序、PageRank、最小生成樹。
- **落點**：`sci/graph/` 新 lib（基礎設施，不進 ai/data）。
- **接點**：`expert`（知識圖）、`world`（狀態圖）、`rplot`（畫圖）。
- **驗收**：與 networkx 對照隨機圖結果；附一條證明（如 BFS 造訪順序性質）
  展示 Lean 差異化。

### 4. stdlib 日常三件套：datetime / regex / pathlib — 規模 S×3✅ 已完成（2026-12-12）

- **datetime** ✅：日期時間型別、格式化/解析、時區（先 UTC+固定偏移）、
  timedelta 運算。落點 `util/lib/Lib/DateTime.lean`（65/65 測試、與 Python datetime 對照）。
- **regex** ✅：**純 Lean 引擎**（89/89 測試、與 Python `re` 對照 75/75 逐行一致）（R3 已確認，零相依）；
  find/match/replace/split。落點 `util/lib/Lib/Regex.lean`。
- **pathlib** ✅：路徑操作、glob、目錄遍歷、暫存檔。落點 `util/lib/Lib/Path.lean`（61/61 測試、與 Python pathlib 對照）。
- **驗收**：各附 demo 與 Python 對照案例；regex 與 Python `re` 對照一組 pattern。

### 5. CLI + 終端機 UI（typer + rich）— 規模 S+M ✅ 已完成（2026-12-12，`util/cli/`，74/74 測試、與 argparse 對照；既有 exe 遷移收尾中）

- **內容**：型別驅動的命令列解析（子命令、選項、--help 自動產生）；
  終端機表格、進度條、顏色、樹狀輸出。
- **落點**：`util/cli/` 新 lib；leanai 全部 exe 改用它（逐步）。
- **驗收**：`irnntest`、`world` 等 exe 的輸出改用 rich 表格/進度條；
  一個 typer 風格範例程式。
- **理由**：工程量小、展示效果大，每個執行檔都受益。

### 6. Excel / PDF（openpyxl / reportlab）— 規模 M ✅ 已完成（2026-12-12，`util/office/`，32/32 測試、openpyxl/pypdf 對照；PDF 不支援 CJK）

- **內容**：xlsx 讀寫（zip+XML，`Lib.Zip` 已有）；PDF 直接產生
  （文字、表格、嵌入 rplot 圖）。
- **落點**：`util/office/` 新 lib（R2 已確認）。
- **接點**：DataFrame 匯出 Excel、rplot 匯出 PDF 報告。
- **驗收**：DataFrame → xlsx → Python openpyxl 讀回一致；
  產生一份含圖表的 PDF 報告。

## 第二類：組裝旗艦產品

### 7. Notebook / Streamlit 式資料應用 — 規模 L ✅ 已完成（2026-12-12，`util/notebook/`，30/30 測試、ML demo 實機 curl 驗證）

- **內容**：寫幾行 Lean 就有互動式資料頁面：參數滑桿、表格、rplot 圖、
  按鈕觸發重算；瀏覽器開啟（web 後端）或 gui 視窗。
- **接點**：`web`（伺服器）、`rplot`（圖）、`gui`（桌面版）、DataFrame（資料）。
- **驗收**：一個 ML demo 頁面（選資料集、調參數、即時看準確率與圖），
  不懂 Lean 的人打開瀏覽器就能玩。
- **理由**：leanai 最好的展示窗口——零件都有，缺組裝層。

### 8. LLM 推論（llama.cpp 式）— 規模 L ✅ 已完成（2026-12-12，`ai/llm/` SmolLM2-135M，greedy 與 Python 逐 token 一致，純 Lean 約 0.6 tok/s；設計見 design8，instruct+多輪 CLI 與 ir 加速收尾中）

- **內容**：safetensors 讀取；Transformer 推論（KV cache、取樣策略）；
  載入 0.1B 級公開權重（R4 已確認）生成文字。
- **落點**：`ai/` 下新子套件（與 lm 相鄰：lm 訓練、它推論）。
- **接點**：`irnn` 加速後端（MPS/CPU）、`nn` 的 `.pt` 存取經驗、BPE tokenizer（下項）。
- **驗收**：載入公開小模型權重，給提示生成連貫文字；與 Python transformers
  同權重輸出對照（greedy 解碼應一致）。

### 9. BPE tokenizer + NLP 工具 — 規模 M ✅ 已完成（2026-12-12，`data/Data/Tokenizer.lean`，46/46 測試、1397 merges 與 Python 逐一相同）

- **內容**：BPE 訓練與編解碼、詞彙表存取、簡單斷詞/停用詞工具。
- **落點**：`data/Data/Tokenizer.lean`（語料在 `data/corpus/`）。
- **接點**：lm 從字元級升級子詞級；LLM 推論的前置。
- **驗收**：在 `data/corpus/` 語料上訓練 BPE，編解碼往返一致，
  壓縮率報告。

### 10. 數學動畫（manim 式）— 規模 M ✅ 已完成（2026-12-12，`sci/anim/`，36/36 測試、畢氏定理動畫 SVG+mp4）

- **內容**：場景、物件變換（移動/縮放/淡入）、函數圖形動畫、公式逐步呈現；
  輸出 mp4/gif。
- **接點**：`rplot`（繪圖）、`ffmpeg`（編碼）、`tex`（公式）、`sym`（符號）。
- **驗收**：一支 30 秒動畫講畢氏定理或梯度下降，Lean 程式產生。
- **理由**：與 Lean 氣質最合的展示——證明過程動畫化。

## 第三類：Lean 獨有優勢

### 11. 形狀型別 Tensor — 規模 L ✅ 已完成（2026-12-12，`sci/tensor/Tensor/Typed.lean`，零自訂 axiom、形狀版 MLP/GPT 與動態版逐位元一致；設計見 design11）

- **內容**：`Tensor (n × m)` 把維度寫進型別；matmul、transpose、broadcast
  只有維度相容才編譯得過；執行期仍走現有 NDArray/ir 後端。
- **落點**：`sci/tensor/Tensor/Typed.lean`（Shape.lean 已被 NDArray 形狀操作占用），與現有無型別 NDArray 並存、互轉。
- **驗收**：nn 的 MLP/GPT 用形狀型別重寫一版；故意寫錯維度示範編譯期報錯
  （NumPy/PyTorch 只能執行期報錯）。
- **理由**：「Python 能做的 Lean 也能做，而且更安全」最有說服力的範例。

### 12. 可驗證函式庫（逐步）— 規模：隨項目附帶 🔄 累積中（圖 BFS 可達性、regex \d 類別等定理已附，`#print axioms` 僅標準公理）

- 不是證明數學定理，而是證明程式正確：排序真的排好、DataFrame join 不掉列、
  圖演算法性質、crypto 符合規格向量。
- 作法：每個新項目至少附一條有意義的定理；舊項目回頭補關鍵性質。
- **驗收**：定理清單隨版本成長，`#print axioms` 無 `sorryAx`。

### 13. 編譯期測試（pytest 的 Lean 版）— 規模 S ✅ 已完成（2026-12-12，`util/lib/Lib/Test.lean` `#test`，ml 遷移 27 項）

- **內容**：`#test` 指令/屬性：編譯時跑測試、失敗即編譯錯誤；
  參數化案例、與現有 tests/Check.lean 並存。
- **驗收**：ai/ml/nn 測試遷移一組示範；故意改錯一處示範編譯失敗。

## 階段規劃（建議順序）

| 階段 | 內容 | 理由 |
|---|---|---|
| 0 | `ai/`+`data/` 重構 ✅ 已完成 | 新項目落點先就緒 |
| 1 | DataFrame（#1）+ datetime/pathlib（#4 部分） | 補最大缺口；配合 data/ |
| 2 | 形狀型別 Tensor 完整版（#11，先出完整設計）+ 編譯期測試（#13） | 建立差異化 |
| 3 | CLI+rich（#5）、HTML 解析（#2）、圖演算法（#3） | 日常工具補齊 |
| 4 | BPE tokenizer（#9）→ LLM 推論（#8） | lm 升級路線 |
| 5 | Notebook/Streamlit（#7）、數學動畫（#10）、Excel/PDF（#6）、regex（#4） | 旗艦展示與辦公室自動化 |
| 全程 | 可驗證函式庫（#12）隨項目附帶 | 差異化累積 |

## 已確認決策（2026-12-12）

- **R1**：階段順序照上表。
- **R2**：HTML 解析放 `web/` 內（`Web.Html`，已完成）；Excel/PDF 放新 `util/office/` lib。
- **R3**：regex 用**純 Lean 引擎**（零相依，不用 Rust 後端）。
- **R4**：LLM 推論目標 **0.1B 級**（約 100M 參數，如 SmolLM2-135M 級距）。
- **R5**：形狀型別 Tensor **直接規劃完整版**（不做僅概念驗證；先出完整設計再實作）。

進度（2026-12-12 全數完成）：#1 DataFrame ✅（45/45、pandas 對照差 4.05e-11）、
#2 HTML ✅（55/55、與 BeautifulSoup 逐字相同）、#3 圖 ✅（50/50、networkx 對照）、
#4 datetime/regex/pathlib ✅（65/65+89/89+61/61、Python 對照）、
#5 CLI+rich ✅（74/74）、#6 Excel/PDF ✅（32/32、openpyxl/pypdf 對照）、
#7 Notebook ✅（30/30、實機 curl）、#8 LLM 推論 ✅（SmolLM2-135M greedy 逐 token 一致）、
#9 BPE ✅（46/46、merges 與 Python 相同）、#10 數學動畫 ✅（36/36、SVG+mp4）、
#11 形狀型別 Tensor ✅（零自訂 axiom、逐位元一致）、#12 可驗證函式庫 🔄 累積中、
#13 編譯期測試 ✅（ml 遷移 27 項）。`ai/`+`data/` 重構 ✅（階段 0）。
收尾（依序）：教學補新章節 → 既有 exe 遷移 Cli → instruct 權重+多輪 CLI → ir 後端加速 LLM。
