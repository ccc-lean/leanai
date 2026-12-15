import Web.App
import Web.Framework
import Web.Http
import Lean.Data.Json
import Notebook.App
import Notebook.Kernel

/-! # Notebook.Colab：Colab 式 literate notebook（cell 模式）

與 `Notebook.App`（Streamlit 模式）同屬 `web/notebook` 套件、共用 web
server，但執行模型不同：這裡是 Jupyter/Colab 的 cell 模型——Markdown
（含 `$...$` / `$$...$$` TeX，KaTeX 渲染）與 Lean code cell 混寫，
逐 cell 或全部執行，輸出顯示在 cell 下方，可匯出/匯入 `.ipynb`
（nbformat 4）。

執行模型（v2，常駐 kernel）：`colabkernel` 子行程（自寫 REPL，
見 `Notebook/Kernel.lean`）在同一 environment 增量 elaboration，
逐 cell 執行、狀態跨 cell 保留（def/namespace/open），不重跑前綴。
Jupyter 語意：改了前面的 cell 不會自動失效後面狀態，重跑已定義的
`def` 會報「already declared」——用「重啟 kernel」或「全部執行」
（重啟後依序重跑）回到乾淨狀態。import 集在 kernel 啟動時決定；
cell 新增 import 時自動以擴充 import 集重啟並重播已執行 cell。
中斷/逾時會殺掉 kernel，下次執行自動重啟+重播恢復狀態。
kernel 無法啟動時退回 v1 prefix-rerun（串接前綴 cell 跑
`lake env lean --json`，`runCells`），並在頁面顯示原因。

安全：這會在本機執行任意 Lean 程式碼，只綁 127.0.0.1，本機單人工具，
不要把 port 對外開放。 -/
namespace Notebook

open Lean

/-- cell 種類。 -/
inductive CellKind where
  | code
  | markdown
deriving Inhabited, DecidableEq, Repr

/-- 一個 cell。`outText` 為 stdout/#eval 資訊輸出，`errText` 為診斷錯誤
    （已換算成 cell 內相對行號）。 -/
structure ColabCell where
  id : Nat
  kind : CellKind
  source : String := ""
  outText : String := ""
  errText : String := ""
  execCount : Option Nat := none
deriving Inhabited

/-- 一份 notebook 文件。 -/
structure ColabDoc where
  cells : Array ColabCell := #[]
  nextId : Nat := 1
  execCounter : Nat := 0
deriving Inhabited

namespace ColabDoc

/-- 預設範例文件。 -/
def demo : ColabDoc :=
  { cells := #[
      { id := 1, kind := .markdown, source :=
        "# Lean literate notebook\n\n" ++
        "Markdown、TeX 與 Lean code 混寫。行內公式 $e^{i\\pi} + 1 = 0$，區塊公式：\n\n" ++
        "$$\\sum_{k=1}^{n} k = \\frac{n(n+1)}{2}$$\n\n" ++
        "- 按 cell 左上的 ▶ 執行\n- **粗體**、*斜體*、`code`、[連結](https://lean-lang.org)" },
      { id := 2, kind := .code, source :=
        "def square (n : Nat) : Nat := n * n\n\n#eval square 12" },
      { id := 3, kind := .markdown, source :=
        "## 使用 leanai 套件\n\ncode cell 可以 `import` leanai 的任何 lib：" },
      { id := 4, kind := .code, source :=
        "import Data.DataFrame\n\n" ++
        "#eval Data.DataFrame.parseCSV \"name,score\\nann,90\\nbob,75\" |>.map (·.nrows)" }
    ], nextId := 5 }

private def fresh (doc : ColabDoc) (kind : CellKind) (source : String := "") :
    ColabDoc × ColabCell :=
  let cell : ColabCell := { id := doc.nextId, kind, source }
  ({ doc with nextId := doc.nextId + 1 }, cell)

/-- 在指定 cell 之後插入新 cell（`afterId = none` 插到最前）。 -/
def addAfter (doc : ColabDoc) (afterId : Option Nat) (kind : CellKind)
    (source : String := "") : ColabDoc :=
  let (doc, cell) := doc.fresh kind source
  match afterId with
  | none => { doc with cells := #[cell] ++ doc.cells }
  | some aid =>
    match doc.cells.findIdx? (·.id == aid) with
    | some i => { doc with cells := (doc.cells.extract 0 (i + 1) ++ #[cell] ++
        doc.cells.extract (i + 1) doc.cells.size) }
    | none => { doc with cells := doc.cells.push cell }

def delete (doc : ColabDoc) (id : Nat) : ColabDoc :=
  { doc with cells := doc.cells.filter (·.id != id) }

/-- 上移（dir = -1）或下移（dir = 1）。 -/
def move (doc : ColabDoc) (id : Nat) (dir : Int) : ColabDoc :=
  match doc.cells.findIdx? (·.id == id) with
  | none => doc
  | some i =>
    let j := (i : Int) + dir
    if j < 0 || j ≥ doc.cells.size then doc
    else
      let j := j.toNat
      { doc with cells := doc.cells.set! i doc.cells[j]! |>.set! j doc.cells[i]! }

def updateSource (doc : ColabDoc) (id : Nat) (source : String) : ColabDoc :=
  { doc with cells := doc.cells.map fun c =>
      if c.id == id then { c with source } else c }

def clearOutputs (doc : ColabDoc) : ColabDoc :=
  { doc with cells := doc.cells.map fun c =>
      { c with outText := "", errText := "", execCount := none } }

end ColabDoc

/-! ## Markdown + TeX 渲染

支援子集：標題、粗/斜體、code span、fenced code block、清單
（`-` 與 `1.`）、連結、表格、引用、分隔線、段落；TeX 行內
`$...$` 與區塊 `$$...$$` 輸出為 KaTeX auto-render 的 `\(...\)` /
`\[...\]`（CDN 載入失敗時顯示原始 TeX）。 -/

private def trimS (s : String) : String :=
  String.ofList ((s.toList.dropWhile Char.isWhitespace).reverse
    |>.dropWhile Char.isWhitespace |>.reverse)

/-- 以字元切分字元串列（保留空段）。 -/
private def splitChar (cs : List Char) (sep : Char) : List (List Char) :=
  go cs []
where
  go : List Char → List Char → List (List Char)
    | [], acc => [acc.reverse]
    | c :: rest, acc =>
      if c == sep then acc.reverse :: go rest [] else go rest (c :: acc)

private def joinChar (parts : List (List Char)) (sep : Char) : List Char :=
  match parts with
  | [] => []
  | [p] => p
  | p :: rest => p ++ sep :: joinChar rest sep

/-- 行內格式掃描（在原始文字上掃，片段各自跳脫）。 -/
partial def inlineTex (chars : List Char) : String :=
  match chars with
  | [] => ""
  | '`' :: rest =>
    match splitChar rest '`' with
    | code :: after =>
      if after.isEmpty then "`" ++ inlineTex rest
      else "<code>" ++ escapeHtml (String.ofList code) ++ "</code>" ++
        inlineTex (joinChar after '`')
    | [] => "`" ++ inlineTex rest
  | '*' :: '*' :: rest =>
    match splitOnce rest ['*', '*'] with
    | some (inner, after) =>
      "<strong>" ++ inlineTex inner ++ "</strong>" ++ inlineTex after
    | none => "**" ++ inlineTex rest
  | '*' :: rest =>
    match splitChar rest '*' with
    | inner :: after =>
      if after.isEmpty then "*" ++ inlineTex rest
      else "<em>" ++ inlineTex inner ++ "</em>" ++ inlineTex (joinChar after '*')
    | [] => "*" ++ inlineTex rest
  | '$' :: rest =>
    match splitChar rest '$' with
    | inner :: after =>
      if after.isEmpty then "$" ++ inlineTex rest
      else "<span class=\"math inline\">\\(" ++
        escapeHtml (String.ofList inner) ++ "\\)</span>" ++
        inlineTex (joinChar after '$')
    | [] => "$" ++ inlineTex rest
  | '[' :: rest =>
    match splitOnce rest [']', '('] with
    | some (text, after) =>
      match splitChar after ')' with
      | url :: rest2 =>
        if rest2.isEmpty then "[" ++ inlineTex rest
        else "<a href=\"" ++ escapeHtml (String.ofList url) ++ "\">" ++
          inlineTex text ++ "</a>" ++ inlineTex (joinChar rest2 ')')
      | [] => "[" ++ inlineTex rest
    | none => "[" ++ inlineTex rest
  | c :: rest => escapeHtml (String.ofList [c]) ++ inlineTex rest
where
  /-- 在字元串列中找第一個分隔序列。 -/
  splitOnce : List Char → List Char → Option (List Char × List Char)
    | [], _ => none
    | cs@(c :: rest), sep =>
      if cs.take sep.length == sep then some ([], cs.drop sep.length)
      else (splitOnce rest sep).map fun (a, b) => (c :: a, b)

private def isTableSep (line : String) : Bool :=
  let t := trimS line
  t.startsWith "|" && t.toList.all (fun c => c == '|' || c == '-' ||
    c == ':' || c == ' ')

private def tableCells (line : String) : List String :=
  let t := trimS line
  let t := if t.startsWith "|" then (t.drop 1).toString else t
  let t := if t.endsWith "|" then (t.dropEnd 1).toString else t
  (t.splitOn "|").map trimS

/-- Markdown + TeX → HTML。 -/
partial def renderMarkdownTex (src : String) : String :=
  go (src.splitOn "\n") "" false
where
  go : List String → String → Bool → String
    | [], acc, inList => acc ++ (if inList then "</ul>" else "")
    | line :: rest, acc, inList =>
      let t := trimS line
      if t.startsWith "```" then
        let (code, rest') := collectFence rest []
        go rest' (acc ++ closeList inList ++
          "<pre class=\"nb-code\">" ++ escapeHtml code ++ "</pre>") false
      else if t.startsWith "$$" then
        if t.length > 4 && t.endsWith "$$" then
          go rest (acc ++ closeList inList ++ mathBlock
            (trimS ((t.drop 2).dropEnd 2).toString)) false
        else
          let (tex, rest') := collectTex rest []
          go rest' (acc ++ closeList inList ++ mathBlock tex) false
      else if t.startsWith "- " || t.startsWith "* " then
        go rest (acc ++ (if inList then "" else "<ul>") ++
          "<li>" ++ inlineTex (t.drop 2).toString.toList ++ "</li>") true
      else if isNumbered t then
        go rest (acc ++ (if inList then "" else "<ul>") ++
          "<li>" ++ inlineTex (dropNumber t).toList ++ "</li>") true
      else if t.startsWith "|" then
        match rest with
        | sep :: rest' =>
          if isTableSep sep then
            let (rows, rest'') := collectRows rest' []
            go rest'' (acc ++ closeList inList ++ renderTable t rows) false
          else para line rest acc inList
        | [] => para line rest acc inList
      else if t.isEmpty then
        go rest (acc ++ closeList inList) false
      else if t == "---" || t == "***" then
        go rest (acc ++ closeList inList ++ "<hr>") false
      else if t.startsWith "### " then
        go rest (acc ++ closeList inList ++ "<h3>" ++
          inlineTex (t.drop 4).toString.toList ++ "</h3>") false
      else if t.startsWith "## " then
        go rest (acc ++ closeList inList ++ "<h2>" ++
          inlineTex (t.drop 3).toString.toList ++ "</h2>") false
      else if t.startsWith "# " then
        go rest (acc ++ closeList inList ++ "<h1>" ++
          inlineTex (t.drop 2).toString.toList ++ "</h1>") false
      else if t.startsWith "> " then
        go rest (acc ++ closeList inList ++ "<blockquote>" ++
          inlineTex (t.drop 2).toString.toList ++ "</blockquote>") false
      else para line rest acc inList
  closeList (inList : Bool) : String := if inList then "</ul>" else ""
  mathBlock (tex : String) : String :=
    "<div class=\"math display\">\\[" ++ escapeHtml tex ++ "\\]</div>"
  para (line : String) (rest : List String) (acc : String)
      (inList : Bool) : String :=
    go rest (acc ++ closeList inList ++ "<p>" ++
      inlineTex (trimS line).toList ++ "</p>") false
  collectFence : List String → List String → String × List String
    | [], acc => ("\n".intercalate acc.reverse, [])
    | line :: rest, acc =>
      if (trimS line).startsWith "```" then
        ("\n".intercalate acc.reverse, rest)
      else collectFence rest (line :: acc)
  collectTex : List String → List String → String × List String
    | [], acc => ("\n".intercalate acc.reverse, [])
    | line :: rest, acc =>
      if (trimS line).startsWith "$$" then
        ("\n".intercalate acc.reverse, rest)
      else collectTex rest (line :: acc)
  collectRows : List String → List String → List String × List String
    | [], acc => (acc.reverse, [])
    | line :: rest, acc =>
      if (trimS line).startsWith "|" then collectRows rest (line :: acc)
      else (acc.reverse, line :: rest)
  isNumbered (t : String) : Bool :=
    match t.splitOn ". " with
    | n :: _ :: _ => !n.isEmpty && n.toList.all Char.isDigit
    | _ => false
  dropNumber (t : String) : String :=
    match t.splitOn ". " with
    | _ :: rest => ". ".intercalate rest
    | [] => t
  renderTable (header : String) (rows : List String) : String :=
    let th := "".intercalate ((tableCells header).map fun c =>
      "<th>" ++ inlineTex c.toList ++ "</th>")
    let trs := "".intercalate (rows.map fun r =>
      "<tr>" ++ "".intercalate ((tableCells r).map fun c =>
        "<td>" ++ inlineTex c.toList ++ "</td>") ++ "</tr>")
    "<div class=\"nb-table-wrap\"><table class=\"nb-table\"><thead><tr>" ++
      th ++ "</tr></thead><tbody>" ++ trs ++ "</tbody></table></div>"

/-! ## .ipynb（nbformat 4）匯出 / 匯入 -/

/-- source 字串 → ipynb 的行陣列（每行保留 `\n`，最後一行除外）。 -/
def sourceLines (s : String) : Json :=
  if s.isEmpty then Json.arr #[]
  else
    let lines := s.splitOn "\n"
    Json.arr (lines.toArray.mapIdx fun i l =>
      Json.str (if i + 1 < lines.length then l ++ "\n" else l))

/-- 抽出 `<!--rplot-i:start-->...<!--rplot-i:end-->` 互動圖區塊
    （`RPlot.Plot.toHtml` 的標記），回傳（前文, 區塊含標記, 後文）。 -/
def extractRplotHtml (s : String) : Option (String × String × String) :=
  match s.splitOn "<!--rplot-i:start-->" with
  | before :: rest =>
    if rest.isEmpty then none
    else
      let joined := "<!--rplot-i:start-->".intercalate rest
      match joined.splitOn "<!--rplot-i:end-->" with
      | body :: after =>
        if after.isEmpty then none
        else some (before,
          "<!--rplot-i:start-->" ++ body ++ "<!--rplot-i:end-->",
          "<!--rplot-i:end-->".intercalate after)
      | [] => none
  | [] => none

private def cellOutputsJson (c : ColabCell) : Json := Id.run do
  let mut outs : Array Json := #[]
  if !c.outText.isEmpty then
    -- 輸出含互動圖/SVG 時以 display_data 匯出（text/html）。
    -- 注意：Jupyter 可能剝除 script，屆時只剩片段內的靜態 SVG fallback。
    match extractRplotHtml c.outText with
    | some (before, block, after) =>
      if !(trimS before).isEmpty then
        outs := outs.push (streamJson before)
      outs := outs.push (Json.mkObj [
        ("output_type", Json.str "display_data"),
        ("data", Json.mkObj [("text/html", Json.str block),
                              ("text/plain", Json.str "<interactive plot>")]),
        ("metadata", Json.mkObj [])])
      if !(trimS after).isEmpty then
        outs := outs.push (streamJson after)
    | none =>
    match extractSvg c.outText with
    | some (before, svg, after) =>
      if !(trimS before).isEmpty then
        outs := outs.push (streamJson before)
      outs := outs.push (Json.mkObj [
        ("output_type", Json.str "display_data"),
        ("data", Json.mkObj [("text/html", Json.str svg),
                              ("text/plain", Json.str "<svg>")]),
        ("metadata", Json.mkObj [])])
      if !(trimS after).isEmpty then
        outs := outs.push (streamJson after)
    | none => outs := outs.push (streamJson c.outText)
  if !c.errText.isEmpty then
    outs := outs.push (Json.mkObj [
      ("output_type", Json.str "error"),
      ("ename", Json.str "LeanError"),
      ("evalue", Json.str ((c.errText.splitOn "\n").head?.getD "")),
      ("traceback", Json.arr ((c.errText.splitOn "\n").map Json.str).toArray)])
  Json.arr outs
where
  streamJson (t : String) : Json := Json.mkObj [
    ("output_type", Json.str "stream"),
    ("name", Json.str "stdout"),
    ("text", sourceLines t)]
  extractSvg (s : String) : Option (String × String × String) :=
    match s.splitOn "<svg" with
    | before :: rest =>
      if rest.isEmpty then none
      else
        let joined := "<svg".intercalate rest
        match joined.splitOn "</svg>" with
        | svgBody :: after =>
          if after.isEmpty then none
          else some (before, "<svg" ++ svgBody ++ "</svg>",
            "</svg>".intercalate after)
        | [] => none
    | [] => none

/-- 文件 → nbformat 4 JSON 字串。 -/
def exportIpynb (doc : ColabDoc) : String :=
  let cells := doc.cells.map fun c =>
    match c.kind with
    | .markdown => Json.mkObj [
        ("cell_type", Json.str "markdown"),
        ("id", Json.str s!"cell-{c.id}"),
        ("metadata", Json.mkObj []),
        ("source", sourceLines c.source)]
    | .code => Json.mkObj [
        ("cell_type", Json.str "code"),
        ("id", Json.str s!"cell-{c.id}"),
        ("metadata", Json.mkObj []),
        ("execution_count", (match c.execCount with
          | some n => toJson n | none => Json.null)),
        ("source", sourceLines c.source),
        ("outputs", cellOutputsJson c)]
  (Json.mkObj [
    ("cells", Json.arr cells),
    ("metadata", Json.mkObj [
      ("kernelspec", Json.mkObj [
        ("display_name", Json.str "Lean 4"),
        ("language", Json.str "lean"),
        ("name", Json.str "lean4")]),
      ("language_info", Json.mkObj [
        ("name", Json.str "lean"),
        ("file_extension", Json.str ".lean"),
        ("mimetype", Json.str "text/x-lean")])]),
    ("nbformat", Json.num 4),
    ("nbformat_minor", Json.num 5)]).pretty

private partial def jsonText (j : Json) : String :=
  match j with
  | .str s => s
  | .arr xs => "".intercalate (xs.toList.map jsonText)
  | _ => ""

private def outputsFromJson (j : Json) : String × String := Id.run do
  let mut out := ""
  let mut err := ""
  match j with
  | .arr outs =>
    for o in outs do
      match (o.getObjVal? "output_type").toOption with
      | some (.str "stream") =>
        out := out ++ jsonText ((o.getObjVal? "text").toOption.getD .null)
      | some (.str "error") =>
        err := err ++ jsonText ((o.getObjVal? "traceback").toOption.getD .null)
      | some (.str "display_data") | some (.str "execute_result") =>
        let data := (o.getObjVal? "data").toOption.getD .null
        let html := jsonText ((data.getObjVal? "text/html").toOption.getD .null)
        let plain := jsonText ((data.getObjVal? "text/plain").toOption.getD .null)
        out := out ++ (if html.isEmpty then plain else html)
      | _ => pure ()
  | _ => pure ()
  return (out, err)

/-- nbformat JSON 字串 → 文件（匯入；未知 cell_type 視為 markdown）。 -/
def importIpynb (s : String) : Except String ColabDoc := do
  let j ← Json.parse s
  let cellsJson ← j.getObjVal? "cells"
  let arr ← cellsJson.getArr?
  let mut cells : Array ColabCell := #[]
  let mut id := 1
  for cj in arr do
    let ctype := match (cj.getObjVal? "cell_type").toOption with
      | some (.str t) => t | _ => "markdown"
    let source := jsonText ((cj.getObjVal? "source").toOption.getD .null)
    if ctype == "code" then
      let (outS, err) := outputsFromJson
        ((cj.getObjVal? "outputs").toOption.getD .null)
      let count := (cj.getObjVal? "execution_count").toOption.bind (fun j => j.getNat?.toOption)
      cells := cells.push ({ id := id, kind := .code, source := source, outText := outS, errText := err, execCount := count } : ColabCell)
    else
      cells := cells.push ({ id := id, kind := .markdown, source := source } : ColabCell)
    id := id + 1
  return { cells := cells, nextId := id }

/-! ## 執行：串接前綴 cell → `lake env lean --json` -/

/-- 組裝結果：暫存檔內容 + 每個 code cell 在檔中的行範圍
    （cellId, 起始行, 結束行），行號 1-based。 -/
structure Assembled where
  text : String
  ranges : Array (Nat × Nat × Nat)
deriving Inhabited

/-- 把 `uptoIdx`（含）之前的 code cell 串成一個 Lean 檔：
    `import` 行 hoist 到檔頭去重（原位置留空行），每 cell 前插 marker。 -/
def assemble (doc : ColabDoc) (uptoIdx : Nat) : Assembled := Id.run do
  let included := doc.cells.toList.take (uptoIdx + 1)
    |>.filter (·.kind == .code)
  let mut imports : List String := []
  for c in included do
    for line in c.source.splitOn "\n" do
      let t := trimS line
      if t.startsWith "import " && !imports.contains t then
        imports := imports ++ [t]
  let mut lines : List String := imports
  let mut ranges : Array (Nat × Nat × Nat) := #[]
  for c in included do
    lines := lines ++ [s!"#eval IO.println \"%%COLAB_CELL_{c.id}%%\""]
    let startLine := lines.length + 1
    let body := (c.source.splitOn "\n").map fun line =>
      if (trimS line).startsWith "import " then "" else line
    lines := lines ++ body
    ranges := ranges.push (c.id, startLine, lines.length)
  return { text := "\n".intercalate lines ++ "\n", ranges }

/-- 檔中行號 → (cellId, cell 內相對行號)。 -/
def locateLine (a : Assembled) (line : Nat) : Option (Nat × Nat) :=
  (a.ranges.find? fun (_, s, e) => s ≤ line && line ≤ e).map
    fun (id, s, _) => (id, line - s + 1)

/-- 一次執行分配回各 cell 的結果。 -/
structure RunResult where
  outputs : Array (Nat × String) := #[]  -- cellId → 輸出
  errors : Array (Nat × String) := #[]   -- cellId → 錯誤
deriving Inhabited

/-- 解析 `lean --json` 輸出（每行一個訊息 JSON），依 marker 與行號分配。 -/
def parseLeanJson (a : Assembled) (stdout : String) : RunResult := Id.run do
  let mut outputs : Array (Nat × String) := #[]
  let mut errors : Array (Nat × String) := #[]
  let mut current : Option Nat := none
  let appendTo (arr : Array (Nat × String)) (id : Nat) (text : String) :
      Array (Nat × String) :=
    match arr.findIdx? (·.1 == id) with
    | some i => arr.set! i (id, arr[i]!.2 ++ text)
    | none => arr.push (id, text)
  for line in stdout.splitOn "\n" do
    if (trimS line).isEmpty then continue
    match Json.parse line with
    | .error _ =>
      -- 非 JSON 行（例如編譯期直接印出的文字）：歸給目前 cell。
      match current with
      | some id => outputs := appendTo outputs id (line ++ "\n")
      | none => pure ()
    | .ok j =>
      let data := jsonText ((j.getObjVal? "data").toOption.getD .null)
      let severity := match (j.getObjVal? "severity").toOption with
        | some (.str s) => s | _ => "information"
      let posLine := (((j.getObjVal? "pos").toOption.bind
          fun p => (p.getObjVal? "line").toOption).bind (fun j => j.getNat?.toOption)).getD 0
      if data.startsWith "%%COLAB_CELL_" then
        let idStr := (((data.drop "%%COLAB_CELL_".length).toString).splitOn "%%").head?.getD ""
        current := (trimS idStr).toNat?
      else if severity == "error" then
        match locateLine a posLine with
        | some (id, rel) =>
          errors := appendTo errors id s!"{rel} 行：{data}\n"
        | none =>
          match current with
          | some id => errors := appendTo errors id (data ++ "\n")
          | none => pure ()
      else
        let text := if severity == "warning" then s!"warning：{data}\n"
          else if data.endsWith "\n" then data else data ++ "\n"
        match locateLine a posLine with
        | some (id, _) => outputs := appendTo outputs id text
        | none =>
          match current with
          | some id => outputs := appendTo outputs id text
          | none => pure ()
  return { outputs, errors }

/-- 執行到第 `uptoIdx` 個 cell 為止，把輸出/錯誤寫回文件。
    `root` 為 leanai 根目錄（`lake env` 的工作目錄）。 -/
def runCells (doc : ColabDoc) (uptoIdx : Nat) (root : String := ".")
    (timeoutSec : Nat := 120) : IO ColabDoc := do
  let a := assemble doc uptoIdx
  let dir := root ++ "/.lake/colab"
  IO.FS.createDirAll dir
  let stamp ← IO.monoMsNow
  let file := s!"{dir}/run-{stamp}.lean"
  IO.FS.writeFile file a.text
  let child ← IO.Process.spawn {
    cmd := "lake", args := #["env", "lean", "--json", file],
    cwd := root, stdout := .piped, stderr := .piped }
  let outTask ← IO.asTask child.stdout.readToEnd
  let errTask ← IO.asTask child.stderr.readToEnd
  let deadline := stamp + timeoutSec * 1000
  let mut timedOut := false
  repeat
    match ← child.tryWait with
    | some _ => break
    | none =>
      if (← IO.monoMsNow) > deadline then
        child.kill
        timedOut := true
        break
      IO.sleep 100
  let stdout := match ← IO.wait outTask with
    | .ok s => s | .error e => s!"（讀取輸出失敗：{e}）"
  let stderr := match ← IO.wait errTask with
    | .ok s => s | .error _ => ""
  try IO.FS.removeFile file catch _ => pure ()
  let result := parseLeanJson a stdout
  let counter := doc.execCounter + 1
  let includedIds := (a.ranges.map (·.1)).toList
  let cells := doc.cells.map fun c =>
    if includedIds.contains c.id then
      { c with
        outText := (result.outputs.find? (·.1 == c.id)).map (·.2) |>.getD "",
        errText := ((((result.errors.find? (·.1 == c.id)).map (·.2)).getD "")
          ++ (if timedOut then s!"（執行逾時 {timeoutSec} 秒，已中止）\n" else "")
          ++ (if (trimS stderr).isEmpty then "" else stderr)),
        execCount := some counter }
    else c
  return { doc with cells, execCounter := counter }

/-! ## HTML 頁面與伺服器 -/

private def colabCss : String := "
:root{--fg:#1a1a2e;--muted:#6b7280;--accent:#4C72B0;--border:#e5e7eb;--bg:#fff;--side:#f7f8fa;--err:#b91c1c;--errbg:#fef2f2}
*{box-sizing:border-box}body{margin:0;font-family:-apple-system,'Segoe UI','Noto Sans TC',sans-serif;color:var(--fg);background:var(--bg)}
.nb-wrap{max-width:920px;margin:0 auto;padding:20px 24px 80px}
.nb-toolbar{position:sticky;top:0;background:var(--bg);border-bottom:1px solid var(--border);padding:10px 0;display:flex;gap:8px;flex-wrap:wrap;align-items:center;z-index:10}
.nb-toolbar .sp{flex:1}
button,.nb-btn{background:var(--accent);color:#fff;border:none;border-radius:6px;padding:7px 14px;font-size:.92rem;cursor:pointer;text-decoration:none}
button.ghost{background:#fff;color:var(--fg);border:1px solid var(--border)}
button:hover,.nb-btn:hover{filter:brightness(1.1)}
.nb-toolbar input[type=text]{padding:7px 10px;border:1px solid var(--border);border-radius:6px;font-size:.92rem;width:260px}
.cell{border:1px solid var(--border);border-radius:8px;margin:16px 0;overflow:hidden}
.cell-head{display:flex;gap:6px;align-items:center;background:var(--side);padding:6px 10px;border-bottom:1px solid var(--border)}
.cell-head .kind{font-size:.82rem;color:var(--muted);font-weight:600;margin-right:auto}
.cell-head button{padding:3px 10px;font-size:.85rem}
.cell textarea{width:100%;border:none;outline:none;resize:vertical;padding:12px 14px;font-size:.95rem;line-height:1.55}
.cell textarea.code{font-family:ui-monospace,'SF Mono',Menlo,Consolas,monospace;background:#fbfbfc}
.cell .preview{padding:6px 18px;cursor:text}
.cell .preview:empty::after{content:'（空白 markdown，點「編輯」撰寫）';color:var(--muted)}
.out{border-top:1px dashed var(--border);padding:10px 14px;background:#fff}
.out pre{margin:0;white-space:pre-wrap;font-family:ui-monospace,Menlo,Consolas,monospace;font-size:.9rem}
.out.err{background:var(--errbg);color:var(--err)}
.out svg{max-width:100%;height:auto}
.math.display{text-align:center;margin:14px 0;overflow-x:auto}
.nb-code{background:#f3f4f6;border-radius:8px;padding:12px 14px;overflow-x:auto}
.nb-table-wrap{overflow-x:auto}.nb-table{border-collapse:collapse}
.nb-table th,.nb-table td{border:1px solid var(--border);padding:6px 12px}
code{background:#f3f4f6;padding:1px 5px;border-radius:4px}
blockquote{border-left:3px solid var(--border);margin:10px 0;padding:2px 14px;color:var(--muted)}
.msg{background:#ecfdf5;border:1px solid #a7f3d0;border-radius:6px;padding:8px 12px;margin:12px 0}
"

private def colabJs : String := "
function colabSaveScroll(submitter){
  try{
    sessionStorage.setItem('colab-scroll',window.scrollY);
    var a=document.activeElement;
    if(a&&a.id)sessionStorage.setItem('colab-focus',a.id);
    else sessionStorage.removeItem('colab-focus');
    if(submitter&&submitter.value)
      sessionStorage.setItem('colab-action',submitter.value);
    else sessionStorage.removeItem('colab-action');
    var editing=[];
    document.querySelectorAll('textarea[id^=src-]').forEach(function(ta){
      var pv=document.getElementById('pv-'+ta.id.slice(4));
      if(pv&&ta.style.display!=='none')editing.push(ta.id.slice(4));
    });
    sessionStorage.setItem('colab-editing',editing.join(','));
  }catch(e){}
}
function colabRestoreScroll(){
  try{
    var ed=sessionStorage.getItem('colab-editing');
    if(ed){ed.split(',').forEach(function(id){
      if(!id)return;
      var ta=document.getElementById('src-'+id),pv=document.getElementById('pv-'+id);
      if(ta&&pv){ta.style.display='block';pv.style.display='none';}
    });}
    var y=sessionStorage.getItem('colab-scroll');
    if(y!==null)window.scrollTo(0,parseFloat(y));
    var fid=sessionStorage.getItem('colab-focus'),el=null;
    if(fid)el=document.getElementById(fid);
    if(!el){
      var act=sessionStorage.getItem('colab-action');
      if(act)el=document.querySelector(
        'button[name=action][value=\"'+act.replace(/\"/g,'')+'\"]');
    }
    if(el&&el.focus)el.focus({preventScroll:true});
  }catch(e){}
}
document.addEventListener('submit',function(e){
  colabSaveScroll(e.submitter);
},true);
function toggleEdit(id){
  var ta=document.getElementById('src-'+id),pv=document.getElementById('pv-'+id);
  if(!ta||!pv)return;
  var editing=ta.style.display!=='none';
  ta.style.display=editing?'none':'block';
  pv.style.display=editing?'block':'none';
  if(!editing)ta.focus();
}
function importFile(input){
  var f=input.files[0];if(!f)return;
  var r=new FileReader();
  r.onload=function(){
    document.getElementById('import-data').value=r.result;
    document.getElementById('import-name').value=f.name;
    input.form.requestSubmit(document.getElementById('import-btn'));
  };
  r.readAsText(f);
}
colabRestoreScroll();
requestAnimationFrame(colabRestoreScroll);
document.addEventListener('DOMContentLoaded',function(){
  if(window.renderMathInElement){
    renderMathInElement(document.body,{delimiters:[
      {left:'\\\\[',right:'\\\\]',display:true},
      {left:'\\\\(',right:'\\\\)',display:false}],throwOnError:false});
    colabRestoreScroll();
  }
});
"

/-- cell 輸出渲染：互動圖（rplot 標記區塊）與靜態 SVG 以 HTML 原樣嵌入，
    其餘文字跳脫後以 `<pre>` 顯示（圖前後的文字不再被當 HTML）。 -/
private def renderOutput (c : ColabCell) : String :=
  let pre (t : String) : String :=
    if (trimS t).isEmpty then ""
    else "<pre>" ++ escapeHtml t ++ "</pre>"
  -- 多張互動圖：逐段切出標記區塊原樣嵌入，段間文字跳脫
  let renderMixed : String → String := fun t0 => Id.run do
    let mut rest := t0
    let mut acc := ""
    let mut fuel := 64
    while fuel > 0 do
      fuel := fuel - 1
      match extractRplotHtml rest with
      | some (before, block, after) =>
        acc := acc ++ pre before ++ block
        rest := after
      | none =>
        acc := acc ++ pre rest
        rest := ""
        fuel := 0
    return acc
  let outHtml :=
    if c.outText.isEmpty then ""
    else if (extractRplotHtml c.outText).isSome then
      "<div class=\"out\">" ++ renderMixed c.outText ++ "</div>"
    else if (c.outText.splitOn "<svg").length > 1 then
      "<div class=\"out\">" ++ c.outText ++ "</div>"
    else
      "<div class=\"out\"><pre>" ++ escapeHtml c.outText ++ "</pre></div>"
  let errHtml :=
    if c.errText.isEmpty then ""
    else "<div class=\"out err\"><pre>" ++ escapeHtml c.errText ++ "</pre></div>"
  outHtml ++ errHtml

private def renderCell (c : ColabCell) : String :=
  let rows := max 3 ((c.source.splitOn "\n").length + 1)
  let head := "<div class=\"cell-head\"><span class=\"kind\">" ++
    (match c.kind with
     | .code => "Lean" ++ (match c.execCount with
         | some n => s!" [{n}]" | none => "")
     | .markdown => "Markdown / TeX") ++ "</span>" ++
    (match c.kind with
     | .code => s!"<button name=\"action\" value=\"run:{c.id}\" title=\"執行到此 cell\">▶ 執行</button>"
     | .markdown =>
       s!"<button type=\"button\" class=\"ghost\" onclick=\"toggleEdit({c.id})\">編輯/預覽</button>" ++
       "<button name=\"action\" value=\"preview\" class=\"ghost\">更新預覽</button>") ++
    s!"<button name=\"action\" value=\"up:{c.id}\" class=\"ghost\" title=\"上移\">↑</button>" ++
    s!"<button name=\"action\" value=\"down:{c.id}\" class=\"ghost\" title=\"下移\">↓</button>" ++
    s!"<button name=\"action\" value=\"addcode:{c.id}\" class=\"ghost\">+ Code</button>" ++
    s!"<button name=\"action\" value=\"addmd:{c.id}\" class=\"ghost\">+ Markdown</button>" ++
    s!"<button name=\"action\" value=\"del:{c.id}\" class=\"ghost\" title=\"刪除\">✕</button></div>"
  let body := match c.kind with
    | .code =>
      s!"<textarea class=\"code\" id=\"src-{c.id}\" name=\"src_{c.id}\" rows=\"{rows}\" spellcheck=\"false\">{escapeHtml c.source}</textarea>"
    | .markdown =>
      s!"<div class=\"preview\" id=\"pv-{c.id}\" ondblclick=\"toggleEdit({c.id})\">{renderMarkdownTex c.source}</div>" ++
      s!"<textarea id=\"src-{c.id}\" name=\"src_{c.id}\" rows=\"{rows}\" style=\"display:none\" spellcheck=\"false\">{escapeHtml c.source}</textarea>"
  "<section class=\"cell\">" ++ head ++ body ++ renderOutput c ++ "</section>"

/-- 整頁 HTML（KaTeX 經 CDN，離線時顯示原始 TeX）。 -/
def renderColabPage (doc : ColabDoc) (path : String) (msg : String := "")
    (kernelStatus : String := "") (browseBase : Option String := none) : String :=
  let msgHtml := if msg.isEmpty then ""
    else "<div class=\"msg\">" ++ escapeHtml msg ++ "</div>"
  "<!DOCTYPE html>\n<html lang=\"zh-Hant\"><head><meta charset=\"utf-8\">" ++
  "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" ++
  "<title>leanai colab</title>" ++
  "<link rel=\"stylesheet\" href=\"https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css\">" ++
  "<script defer src=\"https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js\"></script>" ++
  "<script defer src=\"https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js\"></script>" ++
  s!"<style>{colabCss}</style></head><body><div class=\"nb-wrap\">" ++
  "<form method=\"post\" action=\"/\">" ++
  "<div class=\"nb-toolbar\"><strong>leanai colab</strong>" ++
  (if browseBase.isSome then
    "<a class=\"nb-btn\" href=\"/browse\" style=\"text-decoration:none\">目錄</a>"
  else "") ++
  "<button name=\"action\" value=\"runall\">▶▶ 全部執行</button>" ++
  "<button name=\"action\" value=\"addcode:0\" class=\"ghost\">+ Code</button>" ++
  "<button name=\"action\" value=\"addmd:0\" class=\"ghost\">+ Markdown</button>" ++
  "<button name=\"action\" value=\"clear\" class=\"ghost\">清除輸出</button>" ++
  "<button name=\"action\" value=\"restart\" class=\"ghost\" title=\"狀態清空\">重啟 kernel</button>" ++
  "<button name=\"action\" value=\"interrupt\" class=\"ghost\" title=\"中斷目前執行（下次執行自動恢復狀態）\">中斷</button>" ++
  (if kernelStatus.isEmpty then "" else
    "<span style=\"color:var(--muted);font-size:.85rem\">" ++
    escapeHtml kernelStatus ++ "</span>") ++
  "<span class=\"sp\"></span>" ++
  s!"<input type=\"text\" name=\"path\" value=\"{escapeHtml path}\" placeholder=\"檔案路徑 .ipynb\">" ++
  "<button name=\"action\" value=\"save\" class=\"ghost\">儲存</button>" ++
  "<button name=\"action\" value=\"open\" class=\"ghost\">開啟</button>" ++
  "<a class=\"nb-btn\" href=\"/export.ipynb\">匯出 .ipynb</a>" ++
  "<label class=\"nb-btn\">匯入<input type=\"file\" accept=\".ipynb\" style=\"display:none\" onchange=\"importFile(this)\"></label>" ++
  "<input type=\"hidden\" id=\"import-data\" name=\"import_data\" value=\"\">" ++
  "<input type=\"hidden\" id=\"import-name\" name=\"import_name\" value=\"\">" ++
  "<button id=\"import-btn\" name=\"action\" value=\"import\" style=\"display:none\"></button>" ++
  "</div>" ++ msgHtml ++
  "".intercalate (doc.cells.map renderCell).toList ++
  "</form></div>" ++
  s!"<script>{colabJs}</script></body></html>"

/-- 從表單同步所有 cell 原始碼回文件。 -/
def syncSources (doc : ColabDoc) (form : List (String × String)) : ColabDoc :=
  form.foldl (init := doc) fun d (k, v) =>
    if k.startsWith "src_" then
      match (k.drop 4).toString.toNat? with
      | some id => d.updateSource id v
      | none => d
    else d


/-- 文件所有 code cell 的 import 聯集（含 Init）。 -/
def docImports (doc : ColabDoc) : Array String := Id.run do
  let mut mods : Array String := #["Init"]
  for c in doc.cells do
    if c.kind == .code then
      for m in KernelSession.importsOf c.source do
        if !mods.contains m then mods := mods.push m
  return mods

private def applyKernelResult (doc : ColabDoc) (idx : Nat)
    (r : KernelResult) : ColabDoc :=
  let counter := doc.execCounter + 1
  let cells := doc.cells.modify idx fun c =>
    { c with outText := r.outText, errText := r.errText, execCount := some counter }
  { doc with cells := cells, execCounter := counter }

/-- 以常駐 kernel 執行單一 cell；kernel 不可用時退回 prefix-rerun。
    回傳 (文件, 訊息)。 -/
def runCellKernel (session : KernelSession) (doc : ColabDoc) (idx : Nat)
    (root : String := ".") : IO (ColabDoc × String) := do
  match doc.cells[idx]? with
  | none => return (doc, "")
  | some cell =>
    if cell.kind != .code then return (doc, "")
    match ← session.execCell cell.source with
    | .ok r => return (applyKernelResult doc idx r, "")
    | .error e =>
      let doc' ← runCells doc idx root
      return (doc', s!"kernel 不可用（{e}），已退回 prefix-rerun 模式")

/-- 全部執行：重啟 kernel 後依序執行每個 code cell（乾淨狀態）；
    kernel 不可用時退回 prefix-rerun。 -/
def runAllKernel (session : KernelSession) (doc : ColabDoc)
    (root : String := ".") : IO (ColabDoc × String) := do
  match ← session.restart (docImports doc) with
  | .error e =>
    let doc' ← runCells doc (doc.cells.size - 1) root
    return (doc', s!"kernel 不可用（{e}），已退回 prefix-rerun 模式")
  | .ok () =>
    let mut d := doc
    for i in [0:doc.cells.size] do
      if d.cells[i]!.kind == .code then
        match ← session.execCell d.cells[i]!.source with
        | .ok r => d := applyKernelResult d i r
        | .error e =>
          let doc' ← runCells doc (doc.cells.size - 1) root
          return (doc', s!"kernel 中途失敗（{e}），已退回 prefix-rerun 模式")
    return (d, "")

/-- 啟動 colab 伺服器（只綁 127.0.0.1 由 web 層預設；本機單人）。
    `root` 為 leanai 根目錄，cell 執行與相對路徑存檔以此為準。 -/
private def urlEncode (s : String) : String := Id.run do
  let safe (c : Char) : Bool := c.isAlpha || c.isDigit || "._-~/".contains c
  let mut out := ""
  for b in s.toUTF8 do
    if b < 0x80 && safe (Char.ofNat b.toNat) then
      out := out.push (Char.ofNat b.toNat)
    else
      let hex := String.mk (Nat.toDigits 16 b.toNat)
      out := out ++ "%" ++ (if hex.length < 2 then "0" else "") ++ hex
  return out

/-- 目錄瀏覽頁：列出子目錄與 `.ipynb`，點擊即開啟。`dir` 必須在 `base` 之下。 -/
private def renderBrowsePage (base : String) (dir : String) (msg : String := "") :
    IO String := do
  let fp : System.FilePath := ⟨dir⟩
  let entries : Array IO.FS.DirEntry :=
    match ← fp.readDir.toBaseIO with
    | .ok es => es
    | .error _ => #[]
  let mut rows := #[]
  -- 上一層（不到 base 為止）
  if dir != base then
    let parent := (⟨dir⟩ : System.FilePath).parent.getD ⟨base⟩
    rows := rows.push s!"<tr><td>📁</td><td><a href=\"/browse?dir={urlEncode parent.toString}\">..</a></td><td></td></tr>"
  for e in entries.qsort fun a b => a.fileName < b.fileName do
    let p := fp / e.fileName
    unless ← p.pathExists do continue
    if (← p.metadata).type == .dir then
      rows := rows.push s!"<tr><td>📁</td><td><a href=\"/browse?dir={urlEncode p.toString}\">{escapeHtml e.fileName}/</a></td><td></td></tr>"
    else if e.fileName.endsWith ".ipynb" then
      rows := rows.push s!"<tr><td>📓</td><td><a href=\"/open?path={urlEncode p.toString}\">{escapeHtml e.fileName}</a></td><td></td></tr>"
  let msgHtml := if msg.isEmpty then ""
    else "<div class=\"msg\">" ++ escapeHtml msg ++ "</div>"
  let browseCss : String :=
    ".dirlist{border-collapse:collapse;width:100%;max-width:56rem;margin:1rem auto}" ++
    ".dirlist td{padding:.4rem .6rem;border-bottom:1px solid var(--border)}" ++
    ".dirlist a{color:var(--accent);text-decoration:none}" ++
    ".dirwrap{max-width:56rem;margin:1rem auto}" ++
    ".crumb{color:var(--muted);font-size:.85rem;word-break:break-all}"
  return "<!DOCTYPE html>\n<html lang=\"zh-Hant\"><head><meta charset=\"utf-8\">" ++
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" ++
    "<title>leanai colab — 目錄</title>" ++
    ("<style>" ++ colabCss ++ browseCss ++ "</style>") ++
    "</head><body><div class=\"dirwrap\"><strong>leanai colab</strong> " ++
    "<span class=\"crumb\">" ++ escapeHtml dir ++ "</span>" ++ msgHtml ++ "</div>" ++
    "<table class=\"dirlist\"><tbody>" ++ String.intercalate "\n" rows.toList ++
    "</tbody></table></body></html>"

def serveColab (port : Nat) (root : String := ".")
    (initial : ColabDoc := ColabDoc.demo) (path : String := "")
    (browse : Option String := none) : IO Unit := do
  -- browse = Some base：一開始顯示目錄瀏覽頁，點選 .ipynb 才載入（base 限制在哪些目錄可逛）
  let initialOpt : Option ColabDoc := if browse.isSome then none else some initial
  let state ← IO.mkRef (initialOpt, path)
  let browseDir ← IO.mkRef browse
  let session ← KernelSession.create root
  let inBase (base : String) (p : String) : Bool :=
    p == base || p.startsWith (if base.endsWith "/" then base else base ++ "/")
  let page (msg : String := "") : IO Web.Response := do
    let (doc, p) ← state.get
    match doc with
    | some d =>
      return Web.Response.html (renderColabPage d p msg (← session.status) (← browseDir.get))
    | none =>
      let base := (← browseDir.get).getD "."
      return Web.Response.html (← renderBrowsePage base base msg)
  let postHandler : Web.Handler := fun ctx => do
    let form := ctx.req.formParams
    let (doc0, path0) ← state.get
    let doc := match doc0 with
      | some d => syncSources d form
      | none => ColabDoc.demo
    let path := (form.find? (·.1 == "path")).map (·.2) |>.getD path0
    let action := (form.find? (·.1 == "action")).map (·.2) |>.getD ""
    let parts := action.splitOn ":"
    let verb := parts.head?.getD ""
    let argId := (parts[1]?).bind String.toNat? |>.getD 0
    let idxOf (d : ColabDoc) (id : Nat) : Nat :=
      (d.cells.findIdx? (·.id == id)).getD 0
    match verb with
    | "run" =>
      let (doc', msg) ← runCellKernel session doc (idxOf doc argId) root
      state.set (some doc', path); page msg
    | "runall" =>
      let (doc', msg) ← runAllKernel session doc root
      state.set (some doc', path); page msg
    | "restart" =>
      match ← session.restart (docImports doc) with
      | .ok () =>
        state.set (some doc, path); page "kernel 已重啟，狀態清空"
      | .error e =>
        state.set (some doc, path)
        page s!"kernel 重啟失敗（{e}）；執行時將退回 prefix-rerun"
    | "interrupt" =>
      session.interrupt
      state.set (some doc, path)
      page "已中斷 kernel；下次執行將自動重啟並重播已執行 cell 恢復狀態"
    | "addcode" =>
      state.set (some (doc.addAfter (if argId == 0 then none else some argId) .code), path)
      page
    | "addmd" =>
      state.set (some (doc.addAfter (if argId == 0 then none else some argId) .markdown), path)
      page
    | "del" => state.set (some (doc.delete argId), path); page
    | "up" => state.set (some (doc.move argId (-1)), path); page
    | "down" => state.set (some (doc.move argId 1), path); page
    | "clear" => state.set (some (doc.clearOutputs), path); page
    | "preview" => state.set (some doc, path); page
    | "save" =>
      if path.isEmpty then
        state.set (some doc, path); page "請先填檔案路徑再儲存"
      else
        try
          IO.FS.writeFile path (exportIpynb doc)
          state.set (some doc, path); page s!"已儲存到 {path}"
        catch e =>
          state.set (some doc, path); page s!"儲存失敗：{e}"
    | "open" =>
      try
        let content ← IO.FS.readFile path
        match importIpynb content with
        | .ok doc' => state.set (some doc', path); page s!"已開啟 {path}"
        | .error e => state.set (some doc, path); page s!"解析失敗：{e}"
      catch e =>
        state.set (some doc, path); page s!"開啟失敗：{e}"
    | "import" =>
      let data := (form.find? (·.1 == "import_data")).map (·.2) |>.getD ""
      let name := (form.find? (·.1 == "import_name")).map (·.2) |>.getD ""
      match importIpynb data with
      | .ok doc' => state.set (some doc', name); page s!"已匯入 {name}"
      | .error e => state.set (some doc, path); page s!"匯入解析失敗：{e}"
    | _ => state.set (some doc, path); page
  -- 路由走 Web.Framework 門面（roadmap8 #8 的第一個使用者）
  let webApp := (Web.Framework.new "leanai colab" "1.0.0")
    |>.get "/" (fun _ => page)
    |>.post "/" postHandler
    |>.get "/browse" (fun ctx => do
        let base? ← browseDir.get
        let some base := base? | page
        let dir := match ctx.req.queryParam? "dir" with
          | some d => d
          | none => base
        -- 只允許瀏覽起點目錄之下（normalize 掉 ..）
        if inBase base (System.FilePath.normalize ⟨dir⟩).toString then
          return Web.Response.html (← renderBrowsePage base (System.FilePath.normalize ⟨dir⟩).toString)
        else page s!"只能瀏覽 {base} 之下")
    |>.get "/open" (fun ctx => do
        let base? ← browseDir.get
        let some base := base? | page
        match ctx.req.queryParam? "path" with
        | some p =>
          let p := (System.FilePath.normalize ⟨p⟩).toString
          if !(inBase base p) then
            page s!"只能開啟 {base} 之下的檔案"
          else do
            try
              let content ← IO.FS.readFile p
              match importIpynb content with
              | .ok doc' => state.set (some doc', p); page s!"已開啟 {p}"
              | .error e => page s!"解析失敗：{e}"
            catch e =>
              page s!"開啟失敗：{e}"
        | none => page)
    |>.get "/export.ipynb" (fun _ => do
        let (doc, _) ← state.get
        let data := match doc with
          | some d => exportIpynb d
          | none => exportIpynb ColabDoc.demo
        return (Web.Response.bytes data.toUTF8
          "application/x-ipynb+json")
          |>.withHeader "content-disposition"
            "attachment; filename=\"notebook.ipynb\"")
    |>.get "/healthz" (fun _ => pure (Web.Response.text "ok"))
  IO.println s!"leanai colab: http://127.0.0.1:{port}/  (Ctrl-C 結束)"
  webApp.run port.toUInt16

end Notebook
