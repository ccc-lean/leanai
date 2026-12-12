import Web.App
import Web.Http
import Data.DataFrame
import RPlot.Api
import RPlot.Render
import RPlot.Interactive

/-! # Notebook.App：Streamlit 式資料應用（roadmap7 #7）

寫幾行 Lean 就有互動式資料頁面：

```lean
def app : Notebook.App := do
  Notebook.title "我的資料應用"
  let k ← Notebook.sliderInt "k" "鄰居數 k" 1 25 5
  let name ← Notebook.textInput "name" "名字" "world"
  Notebook.metric "k 的平方" (toString (k * k))
  Notebook.text s!"hello, {name}"

def main : IO Unit := Notebook.serve 8501 app
```

運作方式（與 Streamlit 相同的心智模型）：app 是一支由上而下執行的腳本；
widget 函式（`sliderInt`、`selectbox` 等）回傳「目前的值」，輸出函式
（`metric`、`table`、`chart` 等）把元素排進頁面。使用者改動 widget 時，
瀏覽器把表單 POST 回伺服器，伺服器更新全域參數後**整支腳本重跑**並
回傳重新渲染的整頁（前端一小段 JS 在 widget 變更時自動送出表單，
不需要按送出鈕；button 則是按下才送出）。

限制（誠實版）：
- 單一全域狀態：所有連線共用同一份 widget 參數（本機單人工具的定位，
  不是多使用者 session 隔離）。
- 整頁重渲染，無局部更新（partial update）；重算成本高的 app 每次
  互動都會全跑一遍。
- markdown 只支援標題（`#`/`##`/`###`）、`**粗體**`、`` `code` ``、
  `- ` 清單與段落。
- HTML/CSS/JS 全部內嵌、零外部 CDN。
-/
namespace Notebook

/-- widget 參數表：名稱 → 字串值（表單送出的原始值）。 -/
abbrev Params := List (String × String)

namespace Params

def get? (p : Params) (key : String) : Option String :=
  (p.find? (·.1 == key)).map (·.2)

def getString (p : Params) (key : String) (default : String := "") : String :=
  (p.get? key).getD default

def getFloat (p : Params) (key : String) (default : Float) : Float :=
  ((p.get? key).bind Data.parseFloat?).getD default

def getInt (p : Params) (key : String) (default : Int) : Int :=
  ((p.get? key).bind String.toInt?).getD default

def getBool (p : Params) (key : String) (default : Bool) : Bool :=
  match p.get? key with
  | some "true" => true
  | some "on" => true
  | some "false" => false
  | _ => default

/-- 把一次表單送出併入參數表。
    checkbox 的慣例：渲染時每個 checkbox 旁附一個隱藏欄位
    `name__present=1`；送出時若 marker 在、checkbox 本人不在，
    代表使用者取消勾選，明確寫入 `"false"`（否則會沿用舊值）。
    marker 本身不進參數表。 -/
def applyForm (p : Params) (form : List (String × String)) : Params := Id.run do
  let mut out := p
  let set := fun (acc : Params) (k v : String) =>
    (k, v) :: acc.filter (·.1 != k)
  for (k, v) in form do
    if k.endsWith "__present" then
      let name := (k.dropEnd "__present".length).toString
      if (form.find? (·.1 == name)).isNone then
        out := set out name "false"
    else
      out := set out k v
  return out

end Params

/-- 頁面元素：輸出與 widget 統一成一種型別，渲染成 HTML。 -/
inductive Element where
  | title (s : String)
  | header (s : String)
  | subheader (s : String)
  | text (s : String)
  | markdown (s : String)
  | code (s : String)
  | metric (label value delta : String)
  | table (headers : Array String) (rows : Array (Array String))
  | svg (markup caption : String)
  | divider
  | columns (cols : Array (Array Element))
  | sliderFloat (key label : String) (min max step value : Float)
  | sliderInt (key label : String) (min max value : Int)
  | selectbox (key label : String) (options : Array String) (value : String)
  | checkbox (key label : String) (value : Bool)
  | textInput (key label value : String)
  | numberInput (key label : String) (value : Float) (step : Float)
  | button (key label : String)
deriving Inhabited

/-- 一頁：瀏覽器標題 + 側欄元素 + 主區元素。 -/
structure Page where
  title : String := "leanai notebook"
  sidebar : Array Element := #[]
  main : Array Element := #[]
deriving Inhabited

/-- 建構中的頁面（builder 狀態）。 -/
structure Builder where
  pageTitle : String := "leanai notebook"
  sidebar : Array Element := #[]
  main : Array Element := #[]
  inSidebar : Bool := false
deriving Inhabited

/-- app 腳本的 monad：讀目前參數、累積頁面元素。 -/
abbrev AppM := ReaderT Params (StateM Builder)

/-- 一個 notebook app：由上而下執行的腳本。 -/
abbrev App := AppM Unit

/-- 用給定參數跑一次 app 腳本，得到頁面。 -/
def render (app : App) (params : Params) : Page :=
  let (_, b) := (app.run params).run {}
  { title := b.pageTitle, sidebar := b.sidebar, main := b.main }

private def emit (e : Element) : AppM Unit := do
  let b ← get
  if b.inSidebar then
    set { b with sidebar := b.sidebar.push e }
  else
    set { b with main := b.main.push e }

private def params : AppM Params := read

/-! ## 輸出元素 -/

/-- 大標題（同時設瀏覽器分頁標題）。 -/
def title (s : String) : AppM Unit := do
  modify fun b => { b with pageTitle := s }
  emit (.title s)

def header (s : String) : AppM Unit := emit (.header s)
def subheader (s : String) : AppM Unit := emit (.subheader s)
def text (s : String) : AppM Unit := emit (.text s)
def markdown (s : String) : AppM Unit := emit (.markdown s)
def code (s : String) : AppM Unit := emit (.code s)
def divider : AppM Unit := emit .divider

/-- 指標卡：標籤 + 大數字 + 可選的 delta（以 + 開頭綠色、- 開頭紅色）。 -/
def metric (label value : String) (delta : String := "") : AppM Unit :=
  emit (.metric label value delta)

/-- 一般表格（字串列）。 -/
def table (headers : Array String) (rows : Array (Array String)) : AppM Unit :=
  emit (.table headers rows)

/-- DataFrame 表格（最多顯示 maxRows 列，缺值顯示 `<NA>`）。 -/
def dataframe (df : Data.DataFrame) (maxRows : Nat := 20) : AppM Unit := do
  let n := min maxRows df.nrows
  let rows := (Array.range n).map fun i =>
    df.cols.map fun (name, _) =>
      ((df.row i).get name).map Data.Cell.display |>.getD "<NA>"
  emit (.table df.columns rows)
  if df.nrows > n then
    text s!"（顯示前 {n} 列，共 {df.nrows} 列 × {df.ncols} 欄）"

/-- 內嵌 SVG（例如 rplot 產生的圖）。 -/
def svg (markup : String) (caption : String := "") : AppM Unit :=
  emit (.svg markup caption)

/-- rplot 圖表（互動版：hover tooltip、滾輪/框選 zoom、pan、圖例切換；
    內含靜態 SVG fallback）。注意 Streamlit 整頁重跑會重置縮放狀態。 -/
def chart (p : RPlot.Plot) (caption : String := "") : AppM Unit :=
  emit (.svg p.toHtml caption)

/-- rplot 靜態 SVG 圖表（不需 JS）。 -/
def chartStatic (p : RPlot.Plot) (caption : String := "") : AppM Unit :=
  emit (.svg (RPlot.renderSvg p) caption)

/-- 把子腳本的元素收進側欄，並回傳子腳本的值
    （例如側欄裡 widget 的值）。 -/
def sidebar (body : AppM α) : AppM α := do
  let b ← get
  set { b with inSidebar := true }
  let v ← body
  modify fun b' => { b' with inSidebar := b.inSidebar }
  return v

/-- 多欄排版：每個子腳本的元素成為一欄。 -/
def columns (bodies : Array (AppM Unit)) : AppM Unit := do
  let p ← params
  let cols := bodies.map fun body =>
    let (_, b) := (body.run p).run {}
    b.main ++ b.sidebar
  emit (.columns cols)

/-! ## Widgets（回傳目前的值） -/

/-- 浮點滑桿。值會夾在 [lo, hi] 內。 -/
def slider (key label : String) (lo hi value : Float) (step : Float := 0.01) :
    AppM Float := do
  let p ← params
  let v := max lo (min hi (p.getFloat key value))
  emit (.sliderFloat key label lo hi step v)
  return v

/-- 整數滑桿。 -/
def sliderInt (key label : String) (lo hi value : Int) : AppM Int := do
  let p ← params
  let v := max lo (min hi (p.getInt key value))
  emit (.sliderInt key label lo hi v)
  return v

/-- 下拉選單；目前值不在選項中時回退到第一個選項。 -/
def selectbox (key label : String) (options : Array String)
    (default : String := "") : AppM String := do
  let p ← params
  let want := p.getString key (if default.isEmpty then options[0]?.getD "" else default)
  let v := if options.contains want then want else options[0]?.getD ""
  emit (.selectbox key label options v)
  return v

def checkbox (key label : String) (default : Bool := false) : AppM Bool := do
  let p ← params
  let v := p.getBool key default
  emit (.checkbox key label v)
  return v

def textInput (key label : String) (default : String := "") : AppM String := do
  let p ← params
  let v := p.getString key default
  emit (.textInput key label v)
  return v

def numberInput (key label : String) (default : Float) (step : Float := 1) :
    AppM Float := do
  let p ← params
  let v := p.getFloat key default
  emit (.numberInput key label v step)
  return v

/-- 按鈕：這次送出是由它觸發時回傳 true（Streamlit 語意）。
    注意：按鈕值會留在參數表裡，直到下一次任何 widget 送出時
    被表單覆寫為缺席——本實作在每次 POST 時清除舊的 button 標記
    （見 serve），所以只有觸發的那一次重跑是 true。 -/
def button (key label : String) : AppM Bool := do
  let p ← params
  emit (.button key label)
  return p.getString key "" == "1"

/-! ## HTML 渲染 -/

def escapeHtml (s : String) : String :=
  s.replace "&" "&amp;" |>.replace "<" "&lt;" |>.replace ">" "&gt;"
   |>.replace "\"" "&quot;"

/-- markdown-lite 的行內格式：`**粗體**` 與 `` `code` ``（先跳脫再套用）。 -/
private def inlineMd (s : String) : String := Id.run do
  let esc := escapeHtml s
  -- **bold**
  let parts := esc.splitOn "**"
  let mut out := ""
  for i in [0:parts.length] do
    let part := parts[i]!
    if i % 2 == 1 && i + 1 < parts.length then
      out := out ++ "<strong>" ++ part ++ "</strong>"
    else if i % 2 == 1 then
      out := out ++ "**" ++ part
    else
      out := out ++ part
  -- `code`
  let parts2 := out.splitOn "`"
  let mut out2 := ""
  for i in [0:parts2.length] do
    let part := parts2[i]!
    if i % 2 == 1 && i + 1 < parts2.length then
      out2 := out2 ++ "<code>" ++ part ++ "</code>"
    else if i % 2 == 1 then
      out2 := out2 ++ "`" ++ part
    else
      out2 := out2 ++ part
  return out2

/-- markdown-lite：`#`/`##`/`###` 標題、`- ` 清單、段落。 -/
def renderMarkdown (s : String) : String := Id.run do
  let mut out := ""
  let mut inList := false
  for line in s.splitOn "\n" do
    let t : String := String.ofList
      ((line.toList.dropWhile Char.isWhitespace).reverse.dropWhile Char.isWhitespace |>.reverse)
    if t.startsWith "- " then
      if !inList then out := out ++ "<ul>"; inList := true
      out := out ++ "<li>" ++ inlineMd (t.drop 2).toString ++ "</li>"
    else
      if inList then out := out ++ "</ul>"; inList := false
      if t.isEmpty then
        pure ()
      else if t.startsWith "### " then
        out := out ++ "<h3>" ++ inlineMd (t.drop 4).toString ++ "</h3>"
      else if t.startsWith "## " then
        out := out ++ "<h2>" ++ inlineMd (t.drop 3).toString ++ "</h2>"
      else if t.startsWith "# " then
        out := out ++ "<h1>" ++ inlineMd (t.drop 2).toString ++ "</h1>"
      else
        out := out ++ "<p>" ++ inlineMd t ++ "</p>"
  if inList then out := out ++ "</ul>"
  return out

private def fmtNum (x : Float) : String := Data.fmtSig x

partial def renderElement : Element → String
  | .title s => s!"<h1 class=\"nb-title\">{escapeHtml s}</h1>"
  | .header s => s!"<h2>{escapeHtml s}</h2>"
  | .subheader s => s!"<h3>{escapeHtml s}</h3>"
  | .text s => s!"<p>{escapeHtml s}</p>"
  | .markdown s => renderMarkdown s
  | .code s => s!"<pre class=\"nb-code\">{escapeHtml s}</pre>"
  | .divider => "<hr>"
  | .metric label value delta =>
    let d := if delta.isEmpty then ""
      else
        let cls := if delta.startsWith "-" then "nb-delta-down" else "nb-delta-up"
        s!"<div class=\"nb-delta {cls}\">{escapeHtml delta}</div>"
    s!"<div class=\"nb-metric\"><div class=\"nb-metric-label\">{escapeHtml label}</div>" ++
    s!"<div class=\"nb-metric-value\">{escapeHtml value}</div>{d}</div>"
  | .table headers rows =>
    let head := "".intercalate (headers.map fun h =>
      s!"<th>{escapeHtml h}</th>").toList
    let body := "".intercalate (rows.map fun row =>
      "<tr>" ++ "".intercalate (row.map fun c =>
        s!"<td>{escapeHtml c}</td>").toList ++ "</tr>").toList
    s!"<div class=\"nb-table-wrap\"><table class=\"nb-table\"><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table></div>"
  | .svg markup caption =>
    let cap := if caption.isEmpty then ""
      else s!"<figcaption>{escapeHtml caption}</figcaption>"
    s!"<figure class=\"nb-chart\">{markup}{cap}</figure>"
  | .columns cols =>
    "<div class=\"nb-columns\">" ++ "".intercalate (cols.map fun col =>
      "<div class=\"nb-col\">" ++
      "".intercalate (col.map renderElement).toList ++ "</div>").toList ++ "</div>"
  | .sliderFloat key label min max step value =>
    s!"<div class=\"nb-widget\"><label for=\"{escapeHtml key}\">{escapeHtml label}: " ++
    s!"<output id=\"{escapeHtml key}-out\">{fmtNum value}</output></label>" ++
    s!"<input type=\"range\" id=\"{escapeHtml key}\" name=\"{escapeHtml key}\" " ++
    s!"min=\"{fmtNum min}\" max=\"{fmtNum max}\" step=\"{fmtNum step}\" value=\"{fmtNum value}\" " ++
    s!"oninput=\"document.getElementById('{escapeHtml key}-out').textContent=this.value\" " ++
    "onchange=\"nbSubmit(this)\"></div>"
  | .sliderInt key label min max value =>
    s!"<div class=\"nb-widget\"><label for=\"{escapeHtml key}\">{escapeHtml label}: " ++
    s!"<output id=\"{escapeHtml key}-out\">{value}</output></label>" ++
    s!"<input type=\"range\" id=\"{escapeHtml key}\" name=\"{escapeHtml key}\" " ++
    s!"min=\"{min}\" max=\"{max}\" step=\"1\" value=\"{value}\" " ++
    s!"oninput=\"document.getElementById('{escapeHtml key}-out').textContent=this.value\" " ++
    "onchange=\"nbSubmit(this)\"></div>"
  | .selectbox key label options value =>
    let opts := "".intercalate (options.map fun o =>
      let sel := if o == value then " selected" else ""
      s!"<option value=\"{escapeHtml o}\"{sel}>{escapeHtml o}</option>").toList
    s!"<div class=\"nb-widget\"><label for=\"{escapeHtml key}\">{escapeHtml label}</label>" ++
    s!"<select id=\"{escapeHtml key}\" name=\"{escapeHtml key}\" onchange=\"nbSubmit(this)\">{opts}</select></div>"
  | .checkbox key label value =>
    let chk := if value then " checked" else ""
    s!"<div class=\"nb-widget nb-check\">" ++
    s!"<input type=\"hidden\" name=\"{escapeHtml key}__present\" value=\"1\">" ++
    s!"<label><input type=\"checkbox\" id=\"{escapeHtml key}\" name=\"{escapeHtml key}\" " ++
    s!"value=\"true\"{chk} onchange=\"nbSubmit(this)\"> {escapeHtml label}</label></div>"
  | .textInput key label value =>
    s!"<div class=\"nb-widget\"><label for=\"{escapeHtml key}\">{escapeHtml label}</label>" ++
    s!"<input type=\"text\" id=\"{escapeHtml key}\" name=\"{escapeHtml key}\" " ++
    s!"value=\"{escapeHtml value}\" onchange=\"nbSubmit(this)\"></div>"
  | .numberInput key label value step =>
    s!"<div class=\"nb-widget\"><label for=\"{escapeHtml key}\">{escapeHtml label}</label>" ++
    s!"<input type=\"number\" id=\"{escapeHtml key}\" name=\"{escapeHtml key}\" " ++
    s!"value=\"{fmtNum value}\" step=\"{fmtNum step}\" onchange=\"nbSubmit(this)\"></div>"
  | .button key label =>
    s!"<div class=\"nb-widget\"><button type=\"submit\" name=\"{escapeHtml key}\" " ++
    s!"value=\"1\" class=\"nb-button\">{escapeHtml label}</button></div>"

private def pageCss : String := "
:root{--fg:#1a1a2e;--muted:#6b7280;--accent:#4C72B0;--border:#e5e7eb;--bg:#ffffff;--side:#f7f8fa}
*{box-sizing:border-box}html,body{height:100%}body{margin:0;overflow:hidden;font-family:-apple-system,'Segoe UI','Noto Sans TC',sans-serif;color:var(--fg);background:var(--bg)}
.nb-layout{display:flex;height:100vh;height:100dvh}
.nb-sidebar{width:300px;flex:0 0 300px;height:100%;overflow-y:auto;overscroll-behavior:contain;background:var(--side);border-right:1px solid var(--border);padding:24px 20px}
.nb-main{flex:1;min-width:0;height:100%;overflow-y:auto;overscroll-behavior:contain;max-width:900px;margin:0 auto;padding:32px 40px}
.nb-title{font-size:2rem;margin:0 0 16px}h2{margin:28px 0 10px}h3{margin:20px 0 8px}
p{line-height:1.6}hr{border:none;border-top:1px solid var(--border);margin:24px 0}
.nb-widget{margin:14px 0}.nb-widget label{display:block;font-size:.9rem;color:var(--muted);margin-bottom:6px}
.nb-widget output{color:var(--fg);font-weight:600}
.nb-widget input[type=range]{width:100%;accent-color:var(--accent)}
.nb-widget select,.nb-widget input[type=text],.nb-widget input[type=number]{width:100%;padding:8px 10px;border:1px solid var(--border);border-radius:6px;font-size:1rem;background:#fff}
.nb-check label{color:var(--fg);font-size:1rem}
.nb-button{background:var(--accent);color:#fff;border:none;border-radius:6px;padding:9px 20px;font-size:1rem;cursor:pointer}
.nb-button:hover{filter:brightness(1.1)}
.nb-metric{display:inline-block;border:1px solid var(--border);border-radius:8px;padding:14px 20px;margin:8px 12px 8px 0;min-width:150px}
.nb-metric-label{font-size:.85rem;color:var(--muted)}
.nb-metric-value{font-size:1.9rem;font-weight:700;line-height:1.2}
.nb-delta{font-size:.9rem}.nb-delta-up{color:#1a9850}.nb-delta-down{color:#d73027}
.nb-table-wrap{overflow-x:auto;margin:12px 0}
.nb-table{border-collapse:collapse;font-size:.92rem}
.nb-table th,.nb-table td{border:1px solid var(--border);padding:6px 12px;text-align:right}
.nb-table th{background:var(--side);text-align:center}
.nb-table td:first-child{text-align:left;font-weight:600}
.nb-chart{margin:16px 0}.nb-chart svg{max-width:100%;height:auto}
.nb-chart figcaption{color:var(--muted);font-size:.88rem;text-align:center;margin-top:6px}
.nb-code{background:#f3f4f6;border-radius:8px;padding:14px 16px;overflow-x:auto;font-size:.9rem}
.nb-columns{display:flex;gap:24px}.nb-col{flex:1;min-width:0}
code{background:#f3f4f6;padding:1px 5px;border-radius:4px}
@media(max-width:760px){body{overflow:auto}.nb-layout{flex-direction:column;height:auto}.nb-sidebar{width:auto;flex:none;height:auto;overflow-y:visible;border-right:none;border-bottom:1px solid var(--border)}.nb-main{height:auto;overflow-y:visible}}
"

private def pageJs : String := "
function nbSaveScroll(){
  try{
    var s=document.querySelector('.nb-sidebar'),m=document.querySelector('.nb-main');
    if(s)sessionStorage.setItem('nb-scroll-sidebar',s.scrollTop);
    if(m)sessionStorage.setItem('nb-scroll-main',m.scrollTop);
    var a=document.activeElement;
    if(a&&a.id)sessionStorage.setItem('nb-focus',a.id);
  }catch(e){}
}
function nbRestoreScroll(){
  try{
    var s=document.querySelector('.nb-sidebar'),m=document.querySelector('.nb-main');
    var sv=sessionStorage.getItem('nb-scroll-sidebar'),mv=sessionStorage.getItem('nb-scroll-main');
    if(s&&sv!==null)s.scrollTop=parseFloat(sv);
    if(m&&mv!==null)m.scrollTop=parseFloat(mv);
    var fid=sessionStorage.getItem('nb-focus');
    if(fid){var el=document.getElementById(fid);
      if(el&&el.type==='range')el.focus({preventScroll:true});}
  }catch(e){}
}
function nbSubmit(el){nbSaveScroll();var f=el.form;if(f){f.requestSubmit();}}
document.addEventListener('submit',nbSaveScroll,true);
nbRestoreScroll();
requestAnimationFrame(nbRestoreScroll);
"

/-- 整頁 HTML（自包含，零外部資源）。 -/
def renderPage (page : Page) : String :=
  let sidebarHtml :=
    if page.sidebar.isEmpty then ""
    else "<aside class=\"nb-sidebar\">" ++
      "".intercalate (page.sidebar.map renderElement).toList ++ "</aside>"
  let mainHtml := "".intercalate (page.main.map renderElement).toList
  "<!DOCTYPE html>\n<html lang=\"zh-Hant\"><head><meta charset=\"utf-8\">" ++
  "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" ++
  s!"<title>{escapeHtml page.title}</title><style>{pageCss}</style></head><body>" ++
  "<form method=\"post\" action=\"/\">" ++
  s!"<div class=\"nb-layout\">{sidebarHtml}<main class=\"nb-main\">{mainHtml}</main></div>" ++
  "</form>" ++
  s!"<script>{pageJs}</script></body></html>"

/-- 啟動伺服器：GET / 渲染目前參數；POST / 以表單更新參數後整頁重渲染。
    狀態是單一全域參數表（本機單人工具）。 -/
def serve (port : Nat) (app : App) : IO Unit := do
  let state ← IO.mkRef ([] : Params)
  let handler : Web.Handler := fun _ctx => do
    let params ← state.get
    return Web.Response.html (renderPage (render app params))
  let postHandler : Web.Handler := fun ctx => do
    let form := ctx.req.formParams
    let old ← state.get
    -- 清除上一輪的 button 標記：button 只在觸發它的那次重跑為 true。
    -- 判斷方式：舊參數中值為 "1" 且這次表單沒送的鍵，視為舊 button 標記移除。
    -- （副作用：值恰為 "1" 的一般 widget 若不在表單中也會被清掉；
    --   正常瀏覽器送出時所有 widget 都在表單裡，不受影響。）
    let cleaned := old.filter fun (k, v) =>
      !(v == "1" && (form.find? (·.1 == k)).isNone)
    let params := Params.applyForm cleaned form
    state.set params
    return Web.Response.html (renderPage (render app params))
  let webApp := Web.App.empty
    |>.get "/" handler
    |>.post "/" postHandler
    |>.get "/healthz" (fun _ => pure (Web.Response.text "ok"))
  IO.println s!"leanai notebook: http://127.0.0.1:{port}/  (Ctrl-C 結束)"
  webApp.run port.toUInt16

end Notebook
