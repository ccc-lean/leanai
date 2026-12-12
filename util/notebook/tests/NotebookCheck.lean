import Notebook
import Data.DataFrame

/-! # NotebookCheck：Notebook 單元測試
執行：`lake env lean --run notebook/tests/NotebookCheck.lean`
（Notebook lib 接線後；接線前用 LEAN_PATH 指向手動編譯的 olean。） -/

open Notebook

/-- 測試用 app：涵蓋主要 widget 與輸出。 -/
def testApp : Notebook.App := do
  title "測試 <標題>"
  let k ← sidebar do
    header "設定"
    sliderInt "k" "鄰居數" 1 25 5
  let ratio ← slider "ratio" "比例" 0.0 1.0 0.25 0.05
  let ds ← selectbox "dataset" "資料集" #["iris", "wine"]
  let flag ← checkbox "flag" "啟用" true
  let name ← textInput "name" "名字" "預設"
  let n ← numberInput "n" "數量" 42
  let clicked ← button "go" "執行"
  metric "k 平方" (toString (k * k)) "+3"
  text s!"ds={ds} flag={flag} name={name} n={n} ratio={ratio} clicked={clicked}"
  markdown "## 小節\n- 項目 **粗**\n- 項目 `code`\n一般段落"
  table #["a", "b"] #[#["1", "<x>"], #["2", "3"]]
  columns #[metric "左" "1", metric "右" "2"]

def contains (hay needle : String) : Bool :=
  (hay.splitOn needle).length > 1

def main : IO Unit := do
  let passedRef ← IO.mkRef 0
  let failedRef ← IO.mkRef 0
  let check : String → Bool → IO Unit := fun name ok => do
    if ok then
      passedRef.modify (· + 1)
      IO.println s!"PASS {name}"
    else
      failedRef.modify (· + 1)
      IO.println s!"FAIL {name}"
  -- 預設參數渲染
  let html0 := renderPage (render testApp [])
  check "title 渲染且跳脫" (contains html0 "測試 &lt;標題&gt;")
  check "sliderInt markup" (contains html0 "type=\"range\"" && contains html0 "name=\"k\"")
  check "slider 預設值 5" (contains html0 "value=\"5\"")
  check "selectbox 選項" (contains html0 "<option value=\"iris\" selected>iris</option>")
  check "checkbox 預設勾選 + marker"
    (contains html0 "name=\"flag__present\"" && contains html0 "checked")
  check "textInput 預設值" (contains html0 "value=\"預設\"")
  check "metric 渲染" (contains html0 "nb-metric-value\">25<")
  check "metric delta" (contains html0 "nb-delta-up\">+3<")
  check "markdown 標題/清單/粗體/code"
    (contains html0 "<h2>小節</h2>" && contains html0 "<strong>粗</strong>"
      && contains html0 "<code>code</code>" && contains html0 "<li>")
  check "table 跳脫" (contains html0 "<td>&lt;x&gt;</td>")
  check "sidebar 存在" (contains html0 "nb-sidebar")
  check "雙欄獨立捲動 CSS"
    (contains html0 ".nb-layout{display:flex;height:100vh"
      && contains html0 "overflow-y:auto;overscroll-behavior:contain;background:var(--side)"
      && contains html0 ".nb-main{flex:1;min-width:0;height:100%;overflow-y:auto"
      && contains html0 "body{margin:0;overflow:hidden")
  check "rerun 後還原捲動位置 JS"
    (contains html0 "nb-scroll-sidebar" && contains html0 "nb-scroll-main"
      && contains html0 "nbRestoreScroll()")
  check "columns 存在" (contains html0 "nb-columns")
  check "button markup" (contains html0 "name=\"go\"")
  check "預設值進 text" (contains html0 "ds=iris flag=true name=預設")
  check "button 預設未觸發" (contains html0 "clicked=false")
  check "零外部資源" (!contains html0 "http://" && !contains html0 "https://")
  -- 表單送出後狀態更新
  let form : List (String × String) :=
    [("k", "9"), ("ratio", "0.5"), ("dataset", "wine"),
     ("flag__present", "1"),  -- checkbox 未勾選：只有 marker
     ("name", "小明"), ("n", "7"), ("go", "1")]
  let params := Params.applyForm [] form
  let html1 := renderPage (render testApp params)
  check "slider 更新後 metric 重算" (contains html1 "nb-metric-value\">81<")
  check "selectbox 更新" (contains html1 "<option value=\"wine\" selected>wine</option>")
  check "checkbox 取消勾選生效" (contains html1 "flag=false")
  check "textInput 更新" (contains html1 "name=小明")
  check "button 觸發" (contains html1 "clicked=true")
  check "marker 不進參數表" (params.get? "flag__present").isNone
  -- checkbox 勾選送出
  let params2 := Params.applyForm params [("flag", "true"), ("flag__present", "1")]
  check "checkbox 重新勾選" (params2.getBool "flag" false)
  -- 參數解析邊界
  check "getFloat 壞值回退預設"
    (Params.getFloat [("x", "abc")] "x" 1.5 == 1.5)
  check "getInt 負數" (Params.getInt [("x", "-3")] "x" 0 == -3)
  let htmlClamp := renderPage (render testApp [("k", "999")])
  check "slider 值夾在上限" (contains htmlClamp "nb-metric-value\">625<")
  let htmlBadSel := renderPage (render testApp [("dataset", "不存在")])
  check "selectbox 壞值回退第一項" (contains htmlBadSel "ds=iris")
  -- escapeHtml
  check "escapeHtml" (escapeHtml "<a href=\"x\">&" == "&lt;a href=&quot;x&quot;&gt;&amp;")
  -- DataFrame 表格
  let df := (Data.DataFrame.ofColumns #[
    ("name", .string #[some "a", some "b"]),
    ("score", .float #[some 1.5, none])]).toOption.get!
  let dfApp : Notebook.App := dataframe df
  let dfHtml := renderPage (render dfApp [])
  check "dataframe 表頭與缺值"
    (contains dfHtml "<th>name</th>" && contains dfHtml "<td>&lt;NA&gt;</td>")
  -- markdown 未閉合粗體不吃掉文字
  check "markdown 未閉合 ** 保留原文"
    (contains (renderMarkdown "a **b") "**b")
  let passed ← passedRef.get
  let failed ← failedRef.get
  IO.println s!"{passed}/{passed + failed} checks passed"
  if failed > 0 then IO.Process.exit 1
