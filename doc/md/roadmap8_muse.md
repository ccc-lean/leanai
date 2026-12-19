# leanai 擴充藍圖（二）（Muse 提案）：補缺口、組旗艦、做 Lean 獨有的事

接續 [`roadmap7_muse.md`](roadmap7_muse.md)（十三項已全數完成，2026-12-12）。
roadmap7 把 Python 生態的覆蓋面補齊了；本藍圖換一個角度盤點：
**已交付功能裡的誠實缺口**（做到了、但體驗或效能還差一截）、
**零件已齊、只差組裝的旗艦**，以及 **Lean 獨有、Python 做不到的差異化**。

狀態：**提案，待使用者確認**（確認後依「建議執行順序」推進；
每項完成後在本文件標記 ✅ 與驗證證據，比照 roadmap7 作法）。

現行佈局（2026-12-12 重組後）：`ai/`（nn/irnn/ml/agent/world/lm/llm/prover…）、
`data/`、`sci/`（tensor/rstat/rplot/sym/graph/anim/ct）、
`util/`（lib/cli/db/gui/ffmpeg/image/crypto/tex/office/notebook）、
`web/`、`ir/`（MPS/CPU 後端，未搬移）、`doc/`。module 名稱不因搬移改變，
本藍圖所有落點以此佈局為準。

## 規劃原則

- **先補缺口、再開新戰場**：Phase A 三項都是「功能已存在、但有一個
  明確的痛點」，修完的體感收益大於再加一個新套件。
- **誠實標記未驗證面**：Mac-only（MPS）、需真 API key、需下載權重/字型
  的部分，在每項「驗證方式」明寫誰驗、怎麼驗，不宣稱 VM 驗不到的事。
- **規模標記**：S（1–2 個工作階段）、M（3–6 個）、L（7 個以上或需先寫設計文件）。
  「工作階段」指一次完整的實作+驗證+同步回合，非日曆時間。
- **每項附驗收標準**：可重現的測試/基準/對照，比照 roadmap7
  （數值與 Python 對照、greedy 逐 token 一致、測試計數）。
- **可驗證函式庫（roadmap7 #12）繼續隨項目附帶**：新項目至少附一條
  有意義的定理或 `#print axioms` 乾淨的性質。

## 總覽

| # | 項目 | 階段 | 規模 | 落點 | 一句話理由 |
|---|---|---|---|---|---|
| 1 | MPS persistent MTLBuffer 快取 | A 補缺口 | S–M | `ir/metal/` | LLM 在 Mac 上快不快就看這一步 |
| 2 | Colab 常駐 kernel | A 補缺口 | M | `util/notebook/` | cell 執行即時、狀態保留，才像真的 Colab |
| 3 | PDF 中文字型嵌入 | A 補缺口 | M | `util/office/` | 中文文件目前 CJK 變 `?` |
| 4 | LLM 升級（0.5B–1B + int8 + 批次 prefill；lm BPE） | B 新能力 | L | `ai/llm/`、`ai/lm/` | 從「能跑」到「好用」 |
| 5 | llm_prove 強化（minilib 語料+定理檢索+寫回） | B 新能力 | M–L | `ai/prover/` | leanai 最獨特的組合：LLM × 形式證明 |
| 6 | 互動繪圖（plotly 式 HTML） | B 新能力 | M | `sci/rplot/` | notebook/colab 的圖活起來 |
| 7 | DB ORM / query builder + migration | B 新能力 | M | `util/db/` | 從底層綁定到日常可用 |
| 8 | Web 框架層（路由/模板/session） | B 新能力 | M | `web/` | Flask/FastAPI 對應，notebook 是第一個使用者 |
| 9 | Verifiable ML（形狀型別 + 證明） | C 長期 | L | `sci/tensor/`、`ai/nn/` | Python 做不到的差異化 |
| 10 | 套件 registry + 文件網站 | C 長期 | L | `doc/`、`util/notebook/` | 生態與展示的最後一哩 |

---

## Phase A：補現有缺口

### 1. MPS persistent MTLBuffer 快取 — 規模 S–M ✅ 完成（2026-12-12，Mac irtest/irnntest 11/11 驗證）

- **動機/現況缺口**：`ai/llm` 的 `--backend ir` 已完成且正確性全過
  （greedy 32 tokens 與 pure 逐一相同、logits 差 4e-5），但 VM 的 CPU shim
  只快約 5–10%，預設仍是 pure。Mac MPS 那側未量測，且已知結構性問題：
  `ir/metal/mps_matmul.mm` 每次 matmul 都以 `newBufferWithBytes` 把整個
  權重矩陣複製進新 MTLBuffer——LLM 每 token 約 211 次 dispatch、
  合計複製約 536 MB f32 權重（`Model.toIr` 的 dequantized 權重總量），
  記憶體頻寬 bound，GPU 算力用不上。
- **範圍**：
  - In：`ir/metal/mps_matmul.mm` 加 buffer 快取（以指標+長度為 key，
    或由 Lean 端傳入穩定的 buffer handle）；權重矩陣只上傳一次，
    每 token 只傳 activation 向量；快取失效/釋放策略（程序結束即釋放可接受，
    但要有上限避免 irnn 訓練場景無限成長）；Mac 上量測 llm pure vs ir
    （tok/s、首 token 延遲、RSS），依結果決定 `--backend` 預設。
  - Out：Metal kernel 自寫（仍用 MPS）、CUDA、批次 prefill（屬 #4）、
    改 Lean 端 FFI 簽名到不相容（irnn/agent 等既有使用者不能破）。
- **設計草案**：兩案擇一（決策 D1）：
  (a) shim 內部快取：`mps_matmul.mm` 以 `(ptr, bytes)` 查表，
  Lean 端零改動，但權重 ByteArray 若被 GC 搬移/重用位址有 stale 風險，
  需以內容無關的 generation 標記或要求呼叫端保證位址穩定；
  (b) 明確 handle API：新增 `irBufferCreate/irBufferFree` FFI，
  `Model.toIr` 時建立、模型釋放時銷毀，CPU shim 做對應的 no-op/直通，
  介面乾淨但要動 `ir/IR/Mps.lean` 與 llm 的 matvec 路徑。
  傾向 (b)：位址重用問題在 (a) 是真實的正確性風險。
- **驗證方式**：VM 驗 CPU shim 路徑不回歸（irtest/irnntest 11/11、
  llm greedy token 一致）；**Mac-only**：使用者跑
  `sh ir/build.sh && lake build llm` 後 pure/ir 各量 64 tokens，
  附 irtest（MPS）結果。MPS 保留是硬需求：macOS 連結結構不變。
- **工作量**：S–M（1–3 階段；含一輪 Mac 量測往返）。
- **風險/依賴**：MPS 行為 VM 無法驗證，量測結果可能不如預期
  （dispatch overhead、統一記憶體下複製成本本來就低）；
  若量測顯示收益小，本項降級為「量測報告 + 維持 pure 預設」結案，
  不硬改。

### 2. Colab 常駐 kernel — 規模 M ✅ 完成（2026-12-12，ColabCheck 49/49）

- **動機/現況缺口**：`util/notebook` 的 cell 模式（Colab.lean）已交付：
  Lean/markdown+TeX cell、ipynb 匯入匯出、捲動還原。但執行模型是
  v1 誠實版——**沒有常駐 kernel**，每次執行把該 cell 與之前所有 code cell
  串接、import hoist 後跑 `lake env lean --json`。後果：cell 越多越慢、
  有副作用的 `#eval` 重複執行、無法中斷後保留狀態、執行單一 cell
  也要付全部前綴的 elaboration 成本。
- **範圍**：
  - In：常駐 Lean 進程管理（啟動、健康檢查、重啟、結束）；
    逐 cell 送入、增量 elaboration、輸出/錯誤即時回傳並映射 cell 行號；
    interrupt（中斷目前 cell 不殺 kernel）、restart kernel（清狀態重跑）；
    與現有 ipynb 匯入匯出、捲動還原相容；kernel 崩潰時自動提示重啟。
  - Out：多使用者/遠端 kernel、Jupyter wire protocol 相容
    （除非決策 D2 選它）、cell 內 widget 互動（屬 #6 之後）。
- **設計草案**：三案（決策 D2）：
  (a) 自寫 REPL 進程：一個 Lean exe 以 stdin/stdout 行協定收 cell 原始碼，
  用 `Lean.Elab` 在同一 environment 增量執行（狀態天然保留；
  需處理 namespace/open/section 跨 cell、錯誤後 environment 一致性）；
  (b) `lean --server`（LSP 式）：官方協定、診斷完整，但語意是
  「檔案」不是「cell 序列」，狀態模型要自己疊；
  (c) Jupyter kernel protocol（ZeroMQ）：能接真 Jupyter/Colab 前端，
  但要引入 ZMQ 相依、工程量最大。
  傾向 (a)：與現有 Colab.lean 的 marker/行號映射經驗最接近，
  且零新相依。執行隔離：kernel 進程獨立，timeout/kill 不拖垮 web server。
- **驗證方式**：ColabCheck 擴充——跨 cell 狀態（cell1 定義、cell3 使用）、
  錯誤 cell 不污染後續、interrupt 長迴圈、restart 後狀態清空、
  執行延遲基準（10 cell 文件改最後一 cell 的重跑時間，舊 vs 新）。
  exe 連結在 VM 受 TLS shim 限制，Mac 實機驗證同 notebookdemo 路徑。
- **工作量**：M（3–5 階段；(a) 的 environment 一致性是最不確定的一段）。
- **風險/依賴**：Lean elaborator 增量執行的邊界（macro 定義跨 cell、
  `import` 中途加入——可能限制為 kernel 啟動時決定 import 集，
  文件中明示）；與 #6 互動繪圖共用輸出通道，先做本項較順。

### 3. PDF 中文字型嵌入/子集化 — 規模 M ✅ 完成（2026-12-12，OfficeCheck 34/34）

- **動機/現況缺口**：`util/office/Office/Pdf.lean` 是從零寫的 PDF 產生器
  （xref、Flate、表格、圖表、JPEG 嵌入），但字型只有內建
  Helvetica/Helvetica-Bold + WinAnsi 編碼，**CJK 字元一律變 `?`**
  （檔頭明示）。中文報告/文件是使用者最可能的實際用途，這是 office
  套件目前最大的實用缺口。
- **範圍**：
  - In：TrueType/OpenType 字型解析（cmap、glyf/CFF 輪廓、hmtx 寬度）、
    Type0/CIDFont 嵌入、**子集化**（只嵌入文件用到的 glyph，
    避免整包數 MB 字型塞進每份 PDF）、ToUnicode CMap（可複製/搜尋文字）、
    中文寬度量測與斷行（無空格語言的換行規則）。
  - Out：複雜文字排版（直書、ruby、連字 shaping）、
    字型編輯、加密/簽章 PDF。
- **設計草案**：`util/office/Office/Font.lean`（TTF 解析+子集化）
  + Pdf.lean 加 CIDFont 路徑；字型來源三案（決策 D3）：
  (a) 使用者提供字型檔路徑（API 參數，leanai 不附字型）；
  (b) 附一款開源字型（如 Noto Sans TC，OFL 授權）進 repo
  （體積數 MB–十餘 MB，git 與同步成本）；
  (c) 執行期從系統字型目錄找（macOS 系統字型授權不可再散布，
  嵌入子集的授權邊界要查）。
  傾向 (a)+(b) 混合：API 吃路徑，repo 附下載腳本抓 Noto Sans TC
  （比照 MNIST/LLM 權重的 gitignore+下載作法）。
- **驗證方式**：產生含中文標題/表格/圖表的 PDF，
  以 pypdf 抽文字驗證可搜尋、pdftoppm 或瀏覽器渲染截圖目視、
  子集化後檔案大小報告；office 測試 32/32 不回歸、新增加 CJK 案例。
- **工作量**：M（3–6 階段；TTF 子集化是主要工程，CFF 型 OTF 可先不支援、
  只吃 glyf 型 TTF 並明示）。
- **風險/依賴**：字型格式細節多（複合 glyph、hinting 可丟棄但要正確處理
  loca/glyf 重寫）；授權（決策 D3 需使用者拍板）。

---

## Phase B：新能力

### 4. LLM 升級 — 規模 L ✅ 完成改版範圍（2026-12-12：維持 135M，int8 per-group 量化 143MB、批次 prefill 2.5-3.6x、LlmCheck 54/54；lm BPE 未做）

- **動機/現況缺口**：`ai/llm` 是 SmolLM2-135M、bf16 儲存+f32 計算、
  純 Lean 約 0.6–1.1 tok/s、prefill 逐 token；`ai/lm` 是字元級
  2.5 萬參數小模型（lean/python/text profile），生成「像但常錯」。
  兩條線都停在「證明能跑」，離「日常好用」差：模型太小、
  權重記憶體大（f32 化 536 MB）、長 prompt prefill 慢。
- **範圍**（可拆三個子項獨立交付）：
  - 4a 批次 prefill：prompt 一次 matmul 進 KV cache（ir 後端），
    取代逐 token；chat 多輪的增量 prefill 一併受益。
  - 4b int8 量化：權重 int8 儲存+反量化計算（或 ir 端 int8 matvec），
    記憶體約 bf16 的一半、頻寬 bound 場景直接加速；
    量化誤差對 greedy 一致性的影響要量測並明示（不再保證與 Python 逐 token 一致，
    改以困惑度/樣本品質驗收）。
  - 4c 更大模型：0.5B–1B 級（如 SmolLM2-360M/1.7B、Qwen2.5-0.5B 級距，
    決策 D4）；架構若與 Llama 系相同，Model.lean 主要是 config 泛化
    （head_dim、RoPE theta、vocab、tie embeddings 差異）；
    權重下載比照現行 curl+md5 作法。
  - 4d `ai/lm` BPE 化：用 `data/Data/Tokenizer.lean`（已完成，46/46）
    把 lm 從字元級升級子詞級，語料與 checkpoint 格式版本化。
- **設計草案**：順序 4a → 4b → 4c（先讓現有模型快、再換大模型，
  否則大模型只會更慢）；4d 獨立可平行。設計文件比照 design8 先行
  （量化格式、誤差預算、驗收指標先寫再實作）。
- **驗證方式**：tok/s（prefill/decode 分開）、RSS、greedy 對照
  （4a 應維持逐 token 一致；4b/4c 改品質指標+樣本）、
  chat 多輪 smoke；Mac MPS 量測與 #1 合併進行。
- **工作量**：L（4a M、4b M、4c S–M 若架構相同、4d M）。
- **風險/依賴**：依賴 #1 的量測結果決定 ir 路徑投入程度；
  大權重同步限制（>~2 MB 二進位同步失敗）維持 curl 下載；
  int8 在 MPS/CPU shim 的支援路徑要先確認（可能先做 Lean 端反量化版）。

### 5. llm_prove 強化 — 規模 M–L ✅ 已完成（2026-12-12：環境遍歷檢索 top-k、寫回 .bak、minilib 獨立範例 package；benchmark/成功率統計未做）

- **動機/現況缺口**：`ai/prover` 的 `llm_prove` 已交付（多輪回饋、
  狀態回溯、16 個 provider preset+custom、mock 離線測試全過），
  但 prompt 只有 goal 本身——LLM 不知道 leanai/lean-minilib 裡
  有哪些定理可用，成功證明也只印在 log、要人手抄回檔案。
  真實 API 路徑（elaborator 內 HTTPS/TLS）Mac 上尚未實測。
- **範圍**：
  - In：定理檢索——對 lean-minilib（240 模組、5,201 宣告）與
    leanai 本身建索引（宣告名、型別、docstring），依 goal 的
    符號/關鍵字檢索 top-k 相關定理塞進 prompt；
    成功證明寫回（tactic 區塊自動替換進原始檔或產出 patch，
    決策 D5）；證明嘗試紀錄（成功率、輪數、provider/model 統計）；
    以 minilib 既有定理為題庫的 benchmark（抽 N 題把證明挖空、
    量 llm_prove 成功率，作為迴歸指標）。
  - Out：訓練/微調專用證明模型、取代人類寫定理陳述、
    無人監督的大規模自動證明掃描（成本與正確性把關）。
- **設計草案**：`ai/prover/Prover/Retrieve.lean`（索引建置走
  Lean environment 遍歷或 theorems.md 解析，決策 D5）；
  prompt 組裝加「可用定理」段；寫回走 tactic 選項
  （`llm_prove (write := true)` 類語法，預設不寫、只印）。
  安全面維持現行明示：禁止字檢查不是沙箱。
- **驗證方式**：mock 測試擴充（檢索結果進 prompt 的形狀、寫回正確性）；
  真 API benchmark 需使用者 key 與 Mac TLS 實測先行——
  成功率數字以實測為準，不預先宣稱。
- **工作量**：M–L（檢索 M、寫回 S、benchmark 設置 S、實測往返另計）。
- **風險/依賴**：API 成本與速率限制；檢索品質決定收益，
  先做符號精確匹配版、向量檢索列後續；
  minilib 在另一個 repo（`muse/lean/lean-minilib/`），
  索引建置的路徑/版本對齊要約定。

### 6. 互動繪圖（plotly 式）— 規模 M ✅ 完成（2026-12-12）

- **動機/現況缺口**：`sci/rplot` 是靜態 SVG（matplotlib 對應，
  28/28 測試、與 scipy 對照），notebook/colab 裡的圖不能 hover 看值、
  不能 zoom/pan、不能點選圖例切換 series。資料探索場景這是主要摩擦。
- **範圍**：
  - In：rplot 加 HTML 輸出後端（自包含 HTML+JS，無外部 CDN 依賴
    或 pin 版 CDN 二選一，決策 D6）：hover tooltip、zoom/pan、
    圖例切換、多 series；notebook app 模式與 colab cell 輸出直接嵌入；
    靜態 SVG 路徑不變（PDF/anim 繼續用）。
  - Out：3D 繪圖、即時串流圖表、完整 plotly API 相容。
- **設計草案**：`sci/rplot/RPlot/Interactive.lean`——資料序列化為 JSON、
  前端以 vanilla JS+SVG/canvas 渲染（不引入大型圖表庫，
  或評估 uPlot/ECharts 的授權與體積）；API 與現有 Api.lean 對齊
  （同一份圖規格、兩種 render 目標）。
- **驗證方式**：rplot 測試擴充（HTML 結構、資料序列化往返）；
  notebook/colab demo 實機操作（Mac 瀏覽器）；離線可用性檢查。
- **工作量**：M（3–5 階段；前端互動細節占一半）。
- **風險/依賴**：與 #2 共用 colab 輸出通道，順序上 #2 先；
  JS 品質在 VM 只能做結構驗證，體感需 Mac 實測回饋一輪。

### 7. DB ORM / query builder + migration — 規模 M ✅ 完成（2026-12-12，OrmCheck 38/38 + 真實 SQLite 10/10）

- **動機/現況缺口**：`util/db` 是底層綁定（Conn/Core/Value，
  Rust shim），寫 SQL 字串、手動對映列。日常應用缺：
  型別安全的查詢組裝、record 對映、schema migration。
- **範圍**：
  - In：query builder（select/where/join/order/limit，參數化防注入）、
    Lean structure ↔ 列的對映（derive 式或手寫 codec 先行）、
    migration（版本化 up/down、schema 版本表）、交易輔助。
  - Out：多資料庫後端抽象（先只做現有後端）、
    完整 SQLAlchemy 式 session/identity map。
- **設計草案**：`util/db/DB/Query.lean` + `DB/Migrate.lean`；
  查詢以型別化 AST 組裝、編譯為參數化 SQL；
  對映先做手寫 codec 組合子，derive macro 列後續（決策 D7）。
- **驗證方式**：db 測試擴充（需 cargo 的部分 Mac 驗證，
  VM 驗 SQL 生成的純函數部分）；demo：DataFrame ↔ DB 往返、
  migration up/down 往返。
- **工作量**：M（3–5 階段）。
- **風險/依賴**：VM 無 cargo，連結層驗證靠 Mac；
  API 設計一旦被 notebook/web 框架採用就難改，先小步。

### 8. Web 框架層 — 規模 M ✅ 完成（2026-12-12，FrameworkCheck 32/32，colab 已遷移）

- **動機/現況缺口**：`web/` 有 server/client/websocket/TLS/Html 解析，
  但寫一個 web app 仍要手刻路由、參數解析、session、模板。
  notebook/colab 是目前唯一的「應用」，它們的手刻部分正是框架該抽的。
- **範圍**：
  - In：路由（路徑參數、方法分派）、request/response 輔助
    （form/JSON 解析、狀態碼）、session（cookie 簽章）、
    HTML 模板（型別安全 builder 或字串模板，決策 D8）、
    靜態檔案、中介層（log/auth 骨架）。
  - Out：ORM 整合（與 #7 各自獨立、之後再接）、
    前端框架、部署工具鏈。
- **設計草案**：`web/Web/Framework.lean`（或 `web/Web/App.lean` 擴充，
  先盤點現有 App.lean 已有什麼避免重複）；風格二選一（決策 D8）：
  Flask 式（函數+裝飾器感、輕量）或 FastAPI 式（型別驅動參數驗證、
  自動 OpenAPI——`Web/OpenApi.lean` 已存在，後者有現成接點）。
  傾向 FastAPI 式：與 Lean 型別優勢及既有 OpenApi 模組契合。
- **驗證方式**：框架測試（路由匹配、參數驗證錯誤形狀、session 往返）；
  demo app（小型 CRUD + HTML 頁面）實機 curl；
  notebook/colab 是否遷移到框架上列為後續評估，不在本項範圍。
- **工作量**：M（3–6 階段）。
- **風險/依賴**：與 #7 無硬依賴可平行；API 品味決策（D8）影響後續所有 web 使用者，
  值得先確認再寫。

---

## Phase C：長期

### 9. Verifiable ML — 規模 L ✅ 完成（2026-12-12：Tensor/Verified.lean 116 定理，精確算術 Int/Rat，axiom 僅標準三件）

- **動機/現況缺口**：形狀型別 Tensor（roadmap7 #11，零自訂 axiom、
  與動態版逐位元一致）證明了「維度正確」；下一步是「模型性質正確」：
  輸出範圍、單調性、量化誤差界、訓練一步的 loss 下降條件——
  這是 Python 生態結構上做不到、Lean 獨有的賣點，
  也是 roadmap7 #12（可驗證函式庫）的旗艦延伸。
- **範圍**：
  - In（選一到兩個旗艦案例做深）：量化誤差界證明（與 #4b int8 連動：
    證明反量化誤差 ≤ 界）、小型網路的輸出範圍/魯棒性
    （輸入擾動 ε → 輸出變化 ≤ L·ε，Lipschitz 界）、
    形狀型別版訓練迴圈的型別安全全程化。
  - Out：證明大型模型正確性、形式化驗證工具鏈產品化。
- **設計草案**：先寫設計文件（比照 design11）：選定案例、
  需要的實數/矩陣範數基礎（lean-minilib 已有譜定理、Gram–Schmidt、
  秩–零化度等可借力，但跨 repo 依賴方式要先定，決策 D9）。
- **驗證方式**：定理 `#print axioms` 僅標準公理；
  案例模型與未驗證版輸出對照；文件說明證明覆蓋與未覆蓋的範圍（誠實邊界）。
- **工作量**：L（設計先行，7 階段以上；適合與其他項目交錯推進）。
- **風險/依賴**：證明工程的不確定性最高；與 #4b 連動時序要排好；
  minilib 依賴方式（複製子集 vs path require）影響維護成本。

### 10. 套件 registry + 文件網站 — 規模 L ✅ 已完成（2026-12-12：docsite Lean 產生器、registry.json 36 套件驗證、73 頁文件站、6042 連結 0 壞、Pages workflow 範例；部署待使用者啟用）

- **動機/現況缺口**：leanai 現在是單一 repo、教學在 `doc/tutorial/`、
  README 表格維護。缺：對外可瀏覽的文件站（搜尋、版本）、
  第三方套件的發現/安裝方式（registry）。colab notebook 已能
  寫 literate 文件並匯出 ipynb，文件站可直接以它為撰寫工具。
- **範圍**：
  - In：文件站產生器（tutorial+API 文件+範例 notebook → 靜態站，
    可部署 GitHub Pages）、全文搜尋（靜態索引）；
    registry 最小版（套件清單格式、版本、git 來源、
    `lake` 相容的安裝說明或輔助指令）。
  - Out：代管服務、帳號系統、二進位分發。
- **設計草案**：`doc/` 下產生器（Lean 寫，dogfooding web/Html 模組）；
  registry 先做「清單即文件」：一份 JSON/YAML 清單 + 驗證工具，
  不做伺服器（決策 D10）。
- **驗證方式**：文件站本機產生+連結檢查（比照 tutorial 204 連結 0 壞）；
  Pages 部署後 CDN/渲染實測（比照 geometry 電子書的待驗項作法）。
- **工作量**：L（文件站 M、registry M，可分開交付）。
- **風險/依賴**：維護承諾（文件站要跟版本走）；
  建議在 Phase A/B 有成果後再做，屆時內容更豐富。

---

## 建議執行順序與平行化

| 順序 | 內容 | 理由 |
|---|---|---|
| 1 | #1 MPS buffer 快取 + Mac 量測 | 決定 LLM 路線投入；小而關鍵 |
| 2 | #2 Colab kernel ∥ #3 PDF CJK | 兩者落點不重疊（util/notebook vs util/office），可平行 |
| 3 | #5 llm_prove 強化（先 Mac TLS 實測）∥ #6 互動繪圖 | prover 與 rplot 不重疊；#6 受益於 #2 先完成 |
| 4 | #4 LLM 升級（4a→4b→4c；4d 平行） | 依 #1 量測結果調整 ir 投入 |
| 5 | #7 DB ORM ∥ #8 Web 框架 | 落點不重疊（util/db vs web/） |
| 6 | #9 Verifiable ML（設計先行）→ #10 文件站/registry | 長期項，交錯推進 |

平行化注意（共享檔案衝突點）：

- **`lakefile.lean`**：#2（kernel exe）、#4、#7、#8 都可能加 lib/exe stanza——
  平行時由主代理統一接線，子任務只改自己套件目錄。
- **主 README 套件表**：每項完成後由主代理更新一行，不平行改。
- **`ai/llm/`**：#1（量測/預設）與 #4（prefill/量化）同區，必須串行。
- **`util/notebook/`**：#2 與 #6 的 colab 整合段串行（#6 的 rplot 端可先平行）。
- **Mac 驗證佇列**：#1 量測、#3 渲染目視、#5 TLS 實測、#7 cargo 連結
  都需要使用者在 Mac 跑指令——排程上集中成少數幾次往返，
  每項交付時附精確指令與預期輸出。

## 待使用者決策清單

確認本藍圖時一併決定（未決者依推薦選項先行，實作前再確認亦可）：

- **D1**（#1）：buffer 快取作法——(a) shim 內部以位址查表（Lean 零改動、
  位址重用風險）或 **(b) 明確 handle API（推薦）**。
- **D2**（#2）：kernel 協定——**(a) 自寫 REPL 進程（推薦）**、
  (b) `lean --server`、(c) Jupyter wire protocol。
- **D3**（#3）：字型來源——(a) 使用者提供路徑、
  **(b) 下載腳本抓 Noto Sans TC（推薦，與 (a) 並行）**、
  (c) 系統字型（授權風險，不推薦）。
- **D4**（#4）：目標模型級距——360M / **0.5B 級（推薦，速度與品質平衡）** / 1B+；
  以及量化格式 int8（推薦先行）vs int4。
- **D5**（#5）：檢索索引來源——**(a) Lean environment 遍歷（推薦，型別資訊完整）**
  vs (b) 解析 theorems.md；成功證明寫回預設——**只印不寫（推薦）** vs 自動寫回。
- **D6**（#6）：前端相依——**自寫 vanilla JS（推薦，離線可用）**
  vs pin 版 CDN 圖表庫（功能強、需網路）。
- **D7**（#7）：record 對映——**手寫 codec 先行（推薦）** vs 直接做 derive macro。
- **D8**（#8）：框架風格——Flask 式輕量 vs **FastAPI 式型別驅動（推薦，
  接既有 OpenApi 模組）**。
- **D9**（#9）：minilib 基礎的取用方式——複製子集進 leanai
  vs **path require 跨 repo（推薦，單一真相來源）** vs 只借概念重寫。
- **D10**（#10）：registry 形態——**清單即文件（推薦先行）** vs 自架服務。

## 不在本藍圖範圍（明確排除，避免範圍蔓延）

- CUDA 後端（VM 無 GPU 可驗證，MPS/CPU 已覆蓋現有硬體）。
- ruolean 加速/量測（既有停止線，不重啟）。
- 取代 Lake/elan 的工具鏈工作。
- 雲端代管（notebook/registry 的 hosted 版）——本地優先是 leanai 的定位。
