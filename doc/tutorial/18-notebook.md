# 第 18 章：互動式資料應用（`util/notebook/`）

> **對應 Python 套件**：Streamlit。寫幾行 Lean 就有互動式資料頁面：
> app 是一支由上而下執行的腳本，widget 函式回傳「目前的值」，
> 輸出函式把元素排進頁面；使用者改動 widget，整支腳本重跑、
> 整頁重新渲染——與 Streamlit 相同的心智模型，零 JavaScript 框架，
> HTML/CSS/JS 全部內嵌、零外部 CDN。
>
> **學完能做什麼**：用滑桿/下拉選單/勾選框/文字輸入控制參數，
> 即時顯示 metric、表格、DataFrame、rplot 圖表；
> 把 ML 模型做成不懂 Lean 的人也能玩的網頁。

> **建置**：`util/notebook/` 已接進 `lakefile.lean`（`lean_lib Notebook`，
> 另有執行檔 `notebookdemo`）。`import Leanai` 目前**不含** Notebook，
> 要另外 `import Notebook`。Notebook 相依 Web/Data/RPlot；
> 執行檔連結需要 web TLS 後端，先建置一次：
>
> ```bash
> sh web/tls/build.sh
> lake build Notebook
> lake env lean --run util/notebook/tests/NotebookCheck.lean
> lake exe notebookdemo --port 8501   # 瀏覽器開 http://127.0.0.1:8501/
> ```

## 核心概念：腳本重跑模型

直覺：Streamlit 的魔法是「不用寫 callback」。你寫一支直線腳本，
`st.slider` 回傳滑桿目前的值；使用者一拉滑桿，框架把整支腳本
從頭再跑一次，頁面自然更新。leanai 完全照這個模型：

- **app 型別** `Notebook.App`：由上而下執行的腳本
  （底層是 `ReaderT Params (StateM Builder)`，不用理解也能寫）。
- **widget 回傳值**：`sliderInt "k" "鄰居數 k" 1 25 5` 回傳目前的 k；
  第一個參數是 key（參數表裡的名字，同一頁不可重複），
  之後是標籤、範圍、預設值。
- **輸出排元素**：`title`、`metric`、`table`、`chart` 等把元素
  依呼叫順序排進主區；`sidebar do ...` 裡的元素進側欄，
  而且回傳子腳本的值；`columns #[...]` 並排多欄。
- **重跑機制**：前端一小段 JS 在 widget 變更時自動送出表單
  （不用按送出鈕；`button` 則是按下才送出，且只在觸發它的
  那次重跑回傳 `true`），伺服器更新參數後整支腳本重跑、
  回傳整頁 HTML。

誠實限制：**單一全域狀態**——所有連線共用同一份 widget 參數
（本機單人工具的定位，不是多使用者 session 隔離）；
**整頁重渲染**、無局部更新，重算成本高的 app 每次互動全跑一遍；
markdown 只支援標題、`**粗體**`、`` `code` ``、`- ` 清單與段落。

## 18.1 最小的 app

```lean
import Notebook
open Notebook

def app : Notebook.App := do
  title "我的資料應用"
  let k ← sidebar (sliderInt "k" "鄰居數 k" 1 25 5)
  let name ← textInput "name" "名字" "world"
  metric "k 的平方" (toString (k * k))
  text s!"hello, {name}"

def main : IO Unit := Notebook.serve 8501 app
```

`serve port app` 啟動伺服器（GET/POST `/`，另有 GET `/healthz`
回 `ok`），印出 `leanai notebook: http://127.0.0.1:8501/ (Ctrl-C 結束)`。
拉動側欄滑桿，metric 立刻變成新 k 的平方。

不用開伺服器也能驗證重跑邏輯：`render app params` 用給定參數
跑一次腳本得到 `Page`，`renderPage` 轉成 HTML 字串。
以下實際執行結果模擬兩次渲染（預設參數 vs 使用者把 k 拉到 7）：

```
params=[] htmlChars=3382 has49=false has25=true helloLean=false
params=[(k, 7), (name, Lean)] htmlChars=3380 has49=true has25=false helloLean=true
```

預設 k=5 時頁面含 metric 值 25；參數變成 k=7 後變 49，
名字也跟著換——這就是「整支腳本重跑」的全部魔法。

## 18.2 Widgets 與輸出元素

Widgets（都回傳目前值）：

| Widget | 回傳 | 說明 |
|---|---|---|
| `slider key label lo hi value (step := 0.01)` | `Float` | 浮點滑桿 |
| `sliderInt key label lo hi value` | `Int` | 整數滑桿 |
| `selectbox key label options` | `String` | 下拉選單，`options : Array String` |
| `checkbox key label (default := false)` | `Bool` | 勾選框（取消勾選正確處理） |
| `textInput key label (default := "")` | `String` | 文字輸入 |
| `numberInput key label default (step := 1)` | `Float` | 數字輸入 |
| `button key label` | `Bool` | 按下那次重跑才 `true` |

輸出元素：`title`（同時設瀏覽器分頁標題）、`header`、
`subheader`、`text`、`markdown`（精簡版）、`code`、`divider`、
`metric label value (delta := "")`（delta 紅綠顯示）、
`table headers rows`（字串列）、`dataframe df (maxRows := 20)`
（[第 2 章](02-dataframe.md)的 DataFrame，缺值顯示 `<NA>`）、
`chart plot caption`（[第 3 章](03-rstat-rplot.md)的 rplot 圖，
inline SVG）、`svg markup caption`（任意 SVG 字串）。
版面：`sidebar do ...`（回傳子腳本的值）、`columns #[...]`。

參數值會被夾限在 widget 範圍內，壞值（手改表單）回退預設值；
所有輸出都做 HTML 跳脫。

## 18.3 完整範例：ML 遊樂場

`util/notebook/examples/MlDemo.lean` 是驗收範例：側欄選資料集
（iris/wine/blobs）與模型（kNN/決策樹/GaussianNB），滑桿調
k、樹深、測試比例，勾選標準化、輸入種子；主區即時顯示
準確率 metric、混淆矩陣、各類別 precision/recall/F1 表、
測試集散佈圖（依真實類別上色）。骨架如下（節錄）：

```lean
def app : Notebook.App := do
  title "leanai ML 遊樂場"
  markdown "選資料集與模型、拉滑桿調參數，右邊即時重算。"
  let (dsName, modelName, k, depth, testRatio, standardize, seed) ← sidebar do
    header "設定"
    let ds ← selectbox "dataset" "資料集" #["iris", "wine", "blobs"]
    let mdl ← selectbox "model" "模型" #["kNN", "決策樹", "GaussianNB"]
    let kk ← sliderInt "k" "kNN 的 k" 1 25 5
    let dp ← sliderInt "depth" "決策樹最大深度" 1 10 5
    let tr ← slider "testRatio" "測試集比例" 0.1 0.5 0.25 0.05
    let std ← checkbox "standardize" "特徵標準化" true
    let sd ← numberInput "seed" "隨機種子" 42 1
    pure (ds, mdl, kk, dp, tr, std, sd)
  -- 切分、標準化、訓練、評估（ML 函式庫，見第 4 章），
  -- 結果用 columns + metric + table + chart 顯示；錯誤顯示在頁面上
  ...
```

執行（需先 `sh web/tls/build.sh`）：

```bash
lake exe notebookdemo --port 8501
# 瀏覽器開 http://127.0.0.1:8501/
```

實機驗證過的行為（curl 實測）：預設 iris + kNN(k=5)
準確率 94.7%；POST 換成 wine + 決策樹（depth=2）變 91.1%；
iris + kNN(k=1)、測試比例 0.4、關標準化變 93.3%——
值確實隨 widget 重算。試試看把 k 拉到 25、或關掉標準化
換到 wine，看準確率怎麼變。

## 常用 API 表

| 用途 | API | 說明 |
|---|---|---|
| app 型別 | `Notebook.App` | 由上而下腳本，`do` 區塊 |
| 啟動 | `Notebook.serve port app` | GET/POST `/`、GET `/healthz` |
| 純渲染 | `Notebook.render app params : Page`、`renderPage page : String` | 不開伺服器測試用 |
| 標題/文字 | `title/header/subheader/text/markdown/code/divider` | markdown 精簡版 |
| 指標 | `metric label value (delta := "")` | delta 紅綠 |
| 表格 | `table headers rows`、`dataframe df (maxRows := 20)` | 缺值 `<NA>` |
| 圖表 | `chart rplot caption`、`svg markup caption` | inline SVG |
| 版面 | `sidebar do ...`、`columns #[...]` | sidebar 回傳子腳本值 |
| Widgets | `slider/sliderInt/selectbox/checkbox/textInput/numberInput/button` | 回傳目前值，key 不可重複 |
| 參數表 | `Params`（`List (String × String)`）、`Params.applyForm` | 進階：自訂伺服器行為 |

## 練習

1. **溫度換算器**：一個 slider 輸入攝氏溫度，
   metric 顯示華氏、text 顯示是否結冰。
   提示：`slider "c" "攝氏" (-20) 40 25 0.5`。
2. **DataFrame 頁面**：讀 iris CSV，用 selectbox 選物種、
   slider 控制顯示列數，`dataframe` 顯示篩選結果。
   提示：IO 讀檔放在 `main` 裡、把 df 閉包進 app，
   不要每次重跑都讀檔。
3. **button 語意**：加一個 button 與一個計數 metric，
   觀察 button 只在按下那次為 `true`、拉滑桿時變回 `false`。
   提示：把 `button` 回傳值直接 `text` 印出來看。

## 下一步

- 上一章：[17-office.md](17-office.md)
- 下一章：[19-anim.md](19-anim.md)——數學動畫
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
