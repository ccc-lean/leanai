/- # docsite：leanai 套件 registry + 文件網站產生器（roadmap8 #10，D10「清單即文件」）

只用 core Lean（不 import leanai 任何 lib，建置快、無循環相依）。

用法（在儲存庫根目錄）：
  lake build docsite
  ./.lake/build/bin/docsite            -- 重新產生 doc/registry.json + doc/site/
  ./.lake/build/bin/docsite --check    -- 不改 registry.json；驗證 registry 與站台連結，
                                       -- registry 與 lakefile 不一致或有壞連結時 exit 1
  ./.lake/build/bin/docsite --out DIR  -- 站台輸出到 DIR（預設 doc/site）

registry：由 lakefile.lean 的 lean_lib 宣告 + 各套件 README 首段產生
doc/registry.json（進 git，是「清單即文件」的單一真相）；驗證涵蓋
路徑存在、entry module 存在、deps 可解析、與 lakefile 同步。

文件站：doc/tutorial/*.md（+ *.ipynb）、各套件 README、doc/md/*.md、
notebook 範例 → 靜態 HTML（側邊欄、全文搜尋索引、KaTeX CDN 選用），
輸出 doc/site/（gitignored，由 GitHub Pages workflow 建置部署，
見 doc/github-pages.yml.example）。-/

import Lean.Data.Json

namespace DocSite

/-- 產生器版本（寫入 registry.json）。 -/
def generatorVersion : String := "1.0.0"

/-- GitHub repo（站外連結改寫目標）。 -/
def repoUrl : String := "https://github.com/ccc-lean/leanai"

/-! ## 小工具 -/

def esc (s : String) : String :=
  s.replace "&" "&amp;" |>.replace "<" "&lt;" |>.replace ">" "&gt;"
    |>.replace "\"" "&quot;"

def trim (s : String) : String := s.trimAscii.toString

/-- 單字元跳脫（避免逐字呼叫 esc 的多次 replace）。 -/
def escChar (c : Char) : String :=
  match c with
  | '&' => "&amp;"
  | '<' => "&lt;"
  | '>' => "&gt;"
  | '"' => "&quot;"
  | _ => String.ofList [c]

def startsWith (s p : String) : Bool := s.startsWith p

/-- 路徑正規化：處理 `.` / `..`，輸入輸出皆為 `/` 分隔的相對路徑。 -/
def normalizePath (p : String) : String :=
  let parts := p.splitOn "/" |>.filter (fun x => x != "" && x != ".")
  let rec go : List String → List String → List String
    | [], acc => acc.reverse
    | ".." :: rest, _ :: acc => go rest acc
    | ".." :: rest, [] => go rest []
    | x :: rest, acc => go rest (x :: acc)
  String.intercalate "/" (go parts [])

/-- 由輸出目錄 `fromDir`（站台相對）到目標 `to`（站台相對）的相對連結。 -/
def relLink (fromDir to : String) : String :=
  let fromParts := if fromDir == "" then [] else fromDir.splitOn "/"
  let toParts := to.splitOn "/"
  let rec common : List String → List String → Nat
    | a :: as, b :: bs => if a == b then 1 + common as bs else 0
    | _, _ => 0
  let c := common fromParts toParts
  let ups := List.replicate (fromParts.length - c) ".."
  String.intercalate "/" (ups ++ toParts.drop c)

def slugify (s : String) : String :=
  let cs := s.toList.map (fun c =>
    if c.isAlphanum || c == '-' || c == '_' || c.toNat ≥ 0x2e80 then c.toLower
    else if c == ' ' then '-' else ' ')
  trim (String.ofList (cs.filter (· != ' '))) |>.replace "--" "-"

def stripMd (s : String) : String :=
  s.replace "**" "" |>.replace "`" "" |>.replace "*" "" |>.replace "#" ""

/-! ## Markdown → HTML（子集：標題/段落/清單/表格/引言/程式碼/連結/粗斜體） -/

/-- 連結改寫上下文：來源檔所在目錄（repo 相對）、目前頁面輸出目錄（站台相對）、
    repo 路徑 → 站台路徑對照表。 -/
structure LinkCtx where
  srcDir : String
  outDir : String
  pageMap : List (String × String)

def rewriteLink (ctx : LinkCtx) (url : String) : String :=
  if url.startsWith "http://" || url.startsWith "https://" ||
     url.startsWith "mailto:" || url.startsWith "#" || url.startsWith "data:" then url
  else
    let (path, anchor) := match url.splitOn "#" with
      | p :: rest => (p, if rest.isEmpty then "" else "#" ++ String.intercalate "#" rest)
      | [] => (url, "")
    if path == "" then url
    else
      let repoPath := normalizePath (if ctx.srcDir == "" then path else ctx.srcDir ++ "/" ++ path)
      match ctx.pageMap.lookup repoPath with
      | some sitePath => relLink ctx.outDir sitePath ++ anchor
      | none => s!"{repoUrl}/blob/main/{repoPath}{anchor}"

/-- 行內 markdown。尾遞迴掃描字元（累加器避免長段落 stack overflow），
    code span 優先且不解析內容。 -/
partial def inlineAcc (ctx : LinkCtx) (acc : List String) : List Char → String
  | [] => String.join acc.reverse
  | '`' :: '`' :: rest =>
      match takeUntil2 '`' '`' rest with
      | some (code, rest') =>
          inlineAcc ctx (s!"<code>{esc (String.ofList code)}</code>" :: acc) rest'
      | none => inlineAcc ctx ("`" :: acc) ('`' :: rest)
  | '`' :: rest =>
      match takeUntil '`' rest with
      | some (code, rest') =>
          inlineAcc ctx (s!"<code>{esc (String.ofList code)}</code>" :: acc) rest'
      | none => inlineAcc ctx ("`" :: acc) rest
  | '*' :: '*' :: rest =>
      match takeUntil2 '*' '*' rest with
      | some (inner, rest') =>
          if inner.isEmpty then inlineAcc ctx ("**" :: acc) rest
          else inlineAcc ctx (("<strong>" ++ inlineAcc ctx [] inner ++ "</strong>") :: acc) rest'
      | none => inlineAcc ctx ("**" :: acc) rest
  | '*' :: rest =>
      match takeUntil '*' rest with
      | some (inner, rest') =>
          if inner.isEmpty || inner.contains '\n' then inlineAcc ctx ("*" :: acc) rest
          else inlineAcc ctx (("<em>" ++ inlineAcc ctx [] inner ++ "</em>") :: acc) rest'
      | none => inlineAcc ctx ("*" :: acc) rest
  | '!' :: '[' :: rest =>
      match parseLink rest with
      | some (text, url, rest') =>
          inlineAcc ctx (s!"<img alt=\"{esc (String.ofList text)}\" src=\"{esc (rewriteLink ctx (String.ofList url))}\">" :: acc) rest'
      | none => inlineAcc ctx ("!" :: acc) ('[' :: rest)
  | '[' :: rest =>
      match parseLink rest with
      | some (text, url, rest') =>
          inlineAcc ctx (("<a href=\"" ++ esc (rewriteLink ctx (String.ofList url))
            ++ "\">" ++ inlineAcc ctx [] text ++ "</a>") :: acc) rest'
      | none => inlineAcc ctx ("[" :: acc) rest
  | '<' :: rest =>
      match takeUntil '>' rest with
      | some (inner, rest') =>
          let u := String.ofList inner
          if u.startsWith "http" then
            inlineAcc ctx (s!"<a href=\"{esc u}\">{esc u}</a>" :: acc) rest'
          else inlineAcc ctx ("&lt;" :: acc) rest
      | none => inlineAcc ctx ("&lt;" :: acc) rest
  | c :: rest =>
      if c == '&' || c == '<' || c == '>' || c == '"' then
        inlineAcc ctx (escChar c :: acc) rest
      else
        let (run, rest') := (c :: rest).span (fun x =>
          x != '`' && x != '*' && x != '[' && x != '<' && x != '&' &&
          x != '>' && x != '"' && x != '!')
        inlineAcc ctx (String.ofList run :: acc) rest'
where
  takeUntil (ch : Char) : List Char → Option (List Char × List Char)
    | [] => none
    | c :: rest => if c == ch then some ([], rest)
        else (takeUntil ch rest).map (fun (a, b) => (c :: a, b))
  takeUntil2 (a b : Char) : List Char → Option (List Char × List Char)
    | [] => none
    | [_] => none
    | c :: d :: rest =>
        if c == a && d == b then some ([], rest)
        else (takeUntil2 a b (d :: rest)).map (fun (x, y) => (c :: x, y))
  parseLink (cs : List Char) : Option (List Char × List Char × List Char) := do
    let (text, rest) ← takeUntil ']' cs
    match rest with
    | '(' :: rest' =>
        let (url, rest'') ← takeUntil ')' rest'
        let url := (String.ofList url).splitOn " " |>.headD "" |>.toList
        return (text, url, rest'')
    | _ => none

def inlineStr (ctx : LinkCtx) (s : String) : String := inlineAcc ctx [] s.toList

/-! ### 程式碼基本高亮（Lean 關鍵字/註解/字串/數字；其他語言純跳脫） -/

def leanKeywords : List String :=
  ["def", "theorem", "lemma", "example", "import", "open", "namespace", "end",
   "structure", "inductive", "class", "instance", "where", "let", "fun", "match",
   "with", "if", "then", "else", "do", "return", "by", "have", "show", "from",
   "in", "for", "while", "mutual", "partial", "private", "protected", "abbrev",
   "axiom", "variable", "universe", "section", "deriving", "extends", "set_option",
   "IO", "Nat", "Int", "String", "Bool", "List", "Array", "Option", "Float"]

partial def highlightAcc (acc : List String) : List Char → String
  | [] => String.join acc.reverse
  | '-' :: '-' :: rest =>
      let (comment, rest') := rest.span (· != '\n')
      highlightAcc (s!"<span class=\"tok-c\">{esc ("--" ++ String.ofList comment)}</span>" :: acc) rest'
  | '/' :: '-' :: rest =>
      let rec go : List Char → List Char → (List Char × List Char)
        | acc, '-' :: '/' :: r => (acc.reverse, r)
        | acc, c :: r => go (c :: acc) r
        | acc, [] => (acc.reverse, [])
      let (comment, rest') := go [] rest
      highlightAcc (s!"<span class=\"tok-c\">{esc ("/-" ++ String.ofList comment ++ "-/")}</span>" :: acc) rest'
  | '"' :: rest =>
      let rec goStr : List Char → List Char → (List Char × List Char)
        | acc, '"' :: r => (acc.reverse, r)
        | acc, '\\' :: c :: r => goStr (c :: '\\' :: acc) r
        | acc, c :: r => goStr (c :: acc) r
        | acc, [] => (acc.reverse, [])
      let (str, rest') := goStr [] rest
      highlightAcc (s!"<span class=\"tok-s\">{esc ("\"" ++ String.ofList str ++ "\"")}</span>" :: acc) rest'
  | c :: rest =>
      if c.isAlpha || c == '_' || c == '#' then
        let (word, rest') := (c :: rest).span (fun x => x.isAlphanum || x == '_' || x == '\'' || x == '.' || x == '#')
        let w := String.ofList word
        if leanKeywords.contains w then
          highlightAcc (s!"<span class=\"tok-k\">{esc w}</span>" :: acc) rest'
        else highlightAcc (esc w :: acc) rest'
      else if c.isDigit then
        let (num, rest') := (c :: rest).span (fun x => x.isAlphanum || x == '.' || x == '_')
        highlightAcc (s!"<span class=\"tok-n\">{esc (String.ofList num)}</span>" :: acc) rest'
      else highlightAcc (escChar c :: acc) rest

def highlightLean (cs : List Char) : String := highlightAcc [] cs

def codeBlock (lang code : String) : String :=
  let body := if lang == "lean" then highlightLean code.toList else esc code
  s!"<pre><code class=\"language-{esc lang}\">{body}</code></pre>\n"

/-! ### 區塊 markdown -/

def isTableSep (line : String) : Bool :=
  let t := trim line
  t.startsWith "|" && t.toList.all (fun c => c == '|' || c == '-' || c == ':' || c == ' ')

def tableCells (line : String) : List String :=
  let t := trim line
  let t := if t.startsWith "|" then (t.drop 1).toString else t
  let t := if t.endsWith "|" then (t.dropEnd 1).toString else t
  (t.splitOn "|").map trim

def headingLevel (line : String) : Option (Nat × String) :=
  let hashes := line.toList.takeWhile (· == '#') |>.length
  if 1 ≤ hashes && hashes ≤ 6 && line.length > hashes &&
     (line.toList[hashes]? == some ' ') then
    some (hashes, trim (line.drop (hashes + 1)).toString)
  else none

def listItem (line : String) : Option (Nat × Bool × String) :=
  let indent := line.toList.takeWhile (· == ' ') |>.length
  let rest := (line.drop indent).toString
  if rest.startsWith "- " || rest.startsWith "* " || rest.startsWith "+ " then
    some (indent / 2, false, trim (rest.drop 2).toString)
  else
    let digits := rest.toList.takeWhile Char.isDigit
    if !digits.isEmpty && (rest.drop digits.length).startsWith ". " then
      some (indent / 2, true, trim (rest.drop (digits.length + 2)).toString)
    else none

partial def renderBlocks (ctx : LinkCtx) : List String → String
  | [] => ""
  | line :: rest =>
    let t := trim line
    if t == "" then renderBlocks ctx rest
    else if t.startsWith "```" then
      let lang := trim (t.drop 3).toString
      let (code, rest') := collectFence rest []
      codeBlock lang (String.intercalate "\n" code) ++ renderBlocks ctx rest'
    else if t == "---" || t == "***" || t == "___" then
      "<hr>\n" ++ renderBlocks ctx rest
    else match headingLevel line with
    | some (level, text) =>
        let clean := stripMd text
        s!"<h{level} id=\"{slugify clean}\">{inlineStr ctx text}</h{level}>\n"
          ++ renderBlocks ctx rest
    | none =>
    if t.startsWith "|" && (rest.head?.map isTableSep |>.getD false) then
      let header := tableCells line
      let (rows, rest') := collectRows rest.tail []
      let th := String.join (header.map (fun c => s!"<th>{inlineStr ctx c}</th>"))
      let trs := String.join (rows.map (fun r =>
        "<tr>" ++ String.join (r.map (fun c => s!"<td>{inlineStr ctx c}</td>")) ++ "</tr>\n"))
      s!"<table><thead><tr>{th}</tr></thead><tbody>{trs}</tbody></table>\n"
        ++ renderBlocks ctx rest'
    else if t.startsWith ">" then
      let (quoted, rest') := collectQuote (line :: rest) []
      "<blockquote>\n" ++ renderBlocks ctx quoted ++ "</blockquote>\n"
        ++ renderBlocks ctx rest'
    else if (listItem line).isSome then
      let (items, rest') := collectList (line :: rest) []
      renderList ctx items ++ renderBlocks ctx rest'
    else
      let (para, rest') := collectPara (line :: rest) []
      "<p>" ++ inlineStr ctx (String.intercalate "\n" para) ++ "</p>\n" ++ renderBlocks ctx rest'
where
  collectFence : List String → List String → (List String × List String)
    | [], acc => (acc.reverse, [])
    | l :: ls, acc =>
        if (trim l).startsWith "```" then (acc.reverse, ls)
        else collectFence ls (l :: acc)
  collectRows : List String → List (List String) → (List (List String) × List String)
    | l :: ls, acc =>
        if (trim l).startsWith "|" then collectRows ls (tableCells l :: acc)
        else (acc.reverse, l :: ls)
    | [], acc => (acc.reverse, [])
  collectQuote : List String → List String → (List String × List String)
    | l :: ls, acc =>
        let t := trim l
        if t.startsWith ">" then
          collectQuote ls ((trim ((t.drop 1).toString)) :: acc)
        else (acc.reverse, l :: ls)
    | [], acc => (acc.reverse, [])
  collectList : List String → List (Nat × Bool × String) →
      (List (Nat × Bool × String) × List String)
    | l :: ls, acc =>
        match listItem l with
        | some item => collectList ls (item :: acc)
        | none =>
            -- 續行（縮排的非清單行）併入上一項
            if l.startsWith "  " && trim l != "" && !acc.isEmpty then
              match acc with
              | (lvl, ord, txt) :: acc' =>
                  collectList ls ((lvl, ord, txt ++ " " ++ trim l) :: acc')
              | [] => (acc.reverse, l :: ls)
            else (acc.reverse, l :: ls)
    | [], acc => (acc.reverse, [])
  collectPara : List String → List String → (List String × List String)
    | l :: ls, acc =>
        let t := trim l
        if !acc.isEmpty && (t == "" || t.startsWith "```" || t.startsWith ">" ||
           t.startsWith "|" || (headingLevel l).isSome || (listItem l).isSome) then
          (acc.reverse, l :: ls)
        else collectPara ls (l :: acc)
    | [], acc => (acc.reverse, [])
  renderList (ctx : LinkCtx) (items : List (Nat × Bool × String)) : String :=
    -- 簡化巢狀：以 margin 呈現層級，維持文件順序（教學清單以一層為主）
    let tag := if items.head?.map (·.2.1) |>.getD false then "ol" else "ul"
    let lis := String.join (items.map (fun (lvl, _, txt) =>
      let txt := if txt.startsWith "[ ] " then "☐ " ++ (txt.drop 4).toString
        else if txt.startsWith "[x] " then "☑ " ++ (txt.drop 4).toString else txt
      s!"<li style=\"margin-left:{lvl * 24}px\">{inlineStr ctx txt}</li>\n"))
    s!"<{tag}>\n{lis}</{tag}>\n"

def renderMd (ctx : LinkCtx) (md : String) : String :=
  renderBlocks ctx (md.splitOn "\n")

/-- 取第一個 `# ` 標題（去 markdown 符號）。 -/
def mdTitle (md fallback : String) : String :=
  match (md.splitOn "\n").find? (fun l => l.startsWith "# ") with
  | some l => stripMd (trim (l.drop 2).toString)
  | none => fallback

/-- 搜尋索引用的純文字（粗略去符號、截斷）。 -/
def plainText (md : String) : String :=
  let t := md.replace "```" " " |>.replace "#" " " |>.replace "*" " "
    |>.replace "`" " " |>.replace "|" " " |>.replace ">" " "
  (t.take 4000).toString

/-! ## Registry：由 lakefile + README 產生、驗證 -/

structure Pkg where
  name : String
  path : String        -- srcDir（repo 相對）
  entry : String       -- entry module 名（= lib 名）
  description : String
  deps : List String
deriving Repr, Inhabited

/-- 無 README 的 lib 的說明（其餘取 README 首段）。 -/
def fallbackDesc : List (String × String) :=
  [("Leanai", "leanai 總入口：import Leanai 一次取得全部套件"),
   ("Data", "資料層：DataFrame、CSV/TSV、MNIST、資料集、BPE tokenizer"),
   ("PPO", "Proximal Policy Optimization 強化學習演算法"),
   ("Graph", "圖演算法：BFS/DFS/Dijkstra/SCC/PageRank/MST（附證明）"),
   ("Cli", "宣告式 CLI 解析（Cli.Args）與終端機 UI（Cli.Rich）"),
   ("Office", "Excel .xlsx 讀寫與 PDF 產生（含 CJK 字型子集嵌入）"),
   ("Anim", "數學動畫：場景/時間軸 → SVG（SMIL）與 mp4"),
   ("LLM", "公開 LLM 權重推論（SmolLM2，safetensors + KV cache + chat）"),
   ("DE", "微分方程符號計算（sci/sym）"),
   ("GR", "廣義相對論符號計算（sci/sym）"),
   ("NM", "數值方法（sci/sym）"),
   ("QM", "量子力學符號計算（sci/sym）")]

/-- 解析 lakefile.lean：package version 與 lean_lib 清單（name, srcDir）。 -/
def parseLakefile (content : String) : String × List (String × String) :=
  let lines := content.splitOn "\n"
  let version := match lines.find? (fun l => (trim l).startsWith "version :=") with
    | some l =>
        match l.splitOn "\"" with
        | _ :: v :: _ => v
        | _ => "0.0.0"
    | none => "0.0.0"
  let libs := lines.filterMap (fun l =>
    let t := trim l
    if t.startsWith "lean_lib " then
      let rest := trim (t.drop 9).toString
      let name := (rest.splitOn " ").headD ""
      let srcDir := match rest.splitOn "srcDir := \"" with
        | _ :: tail :: _ => (tail.splitOn "\"").headD "."
        | _ => "."
      if name == "" then none else some (name, srcDir)
    else none)
  (version, libs)

/-- 去除 markdown 連結語法 [text](url) → text。 -/
partial def stripLinksAcc (acc : List String) : List Char → String
  | [] => String.join acc.reverse
  | '[' :: rest =>
      let rec take (ch : Char) : List Char → Option (List Char × List Char)
        | [] => none
        | c :: r => if c == ch then some ([], r)
            else (take ch r).map (fun (a, b) => (c :: a, b))
      match take ']' rest with
      | some (text, '(' :: rest') =>
          match take ')' rest' with
          | some (_, rest'') => stripLinksAcc (String.ofList text :: acc) rest''
          | none => stripLinksAcc ("[" :: acc) rest
      | _ => stripLinksAcc ("[" :: acc) rest
  | c :: rest => stripLinksAcc (String.ofList [c] :: acc) rest

/-- README 首段說明：跳過標題/連結列/code fence，取第一段文字（去 markdown、截 220 字）。 -/
def readmeDesc (md : String) : String :=
  let lines := md.splitOn "\n"
  let rec dropFences : List String → Bool → List String
    | [], _ => []
    | l :: ls, inFence =>
        if (trim l).startsWith "```" then dropFences ls (!inFence)
        else if inFence then dropFences ls true
        else l :: dropFences ls false
  let body := (dropFences lines false).dropWhile (fun l =>
    let t := trim l
    t == "" || t.startsWith "#" || t.startsWith "[" || t.startsWith "!" ||
    t.startsWith "|" || t.startsWith "<" || t.startsWith "🌐" ||
    l.startsWith "    ")
  let para := body.takeWhile (fun l => trim l != "" && !(trim l).startsWith "|")
  let text := trim (stripLinksAcc [] (stripMd (String.intercalate " " (para.map trim))).toList)
  if text.length > 220 then (text.take 220).toString ++ "…" else text

partial def collectLeanFiles (dir : System.FilePath) (depth : Nat) :
    IO (List System.FilePath) := do
  if depth == 0 || !(← dir.pathExists) then return []
  let mut out : List System.FilePath := []
  for e in ← dir.readDir do
    if ← e.path.isDir then
      out := out ++ (← collectLeanFiles e.path (depth - 1))
    else if e.path.extension == some "lean" then
      out := e.path :: out
  return out

/-- 掃描 entry module 與 srcDir/<Lib>/ 下的 import，推導相依 lib。 -/
def scanDeps (root : System.FilePath) (libNames : List String)
    (name srcDir : String) : IO (List String) := do
  let entryFile := root / srcDir / (name ++ ".lean")
  let subFiles ← collectLeanFiles (root / srcDir / name) 4
  let files := entryFile :: subFiles
  let mut deps : List String := []
  for f in files do
    if ← f.pathExists then
      let content ← IO.FS.readFile f
      for line in content.splitOn "\n" do
        let t := trim line
        if t.startsWith "import " then
          let mod := trim (t.drop 7).toString
          let head := (mod.splitOn ".").headD ""
          if libNames.contains head && head != name && !deps.contains head then
            deps := deps ++ [head]
  return deps

def buildRegistry (root : System.FilePath) : IO (String × List Pkg) := do
  let lakefile ← IO.FS.readFile (root / "lakefile.lean")
  let (version, libs) := parseLakefile lakefile
  let libNames := libs.map (·.1)
  let mut pkgs : List Pkg := []
  for (name, srcDir) in libs do
    let readmePath := root / srcDir / "README.md"
    let shared := (libs.filter (·.2 == srcDir)).length > 1
    let desc ← if !shared && (← readmePath.pathExists) then
        let d := readmeDesc (← IO.FS.readFile readmePath)
        pure (if d == "" then fallbackDesc.lookup name |>.getD name else d)
      else pure (fallbackDesc.lookup name |>.getD name)
    let deps ← scanDeps root libNames name srcDir
    pkgs := pkgs ++ [{ name, path := srcDir, entry := name, description := desc, deps }]
  return (version, pkgs)

def registryJson (version : String) (pkgs : List Pkg) : Lean.Json :=
  Lean.Json.mkObj [
    ("name", "leanai"),
    ("version", version),
    ("generator", s!"docsite {generatorVersion}"),
    ("repository", repoUrl),
    ("install", "require leanai from git \"" ++ repoUrl ++ "\""),
    ("packages", Lean.Json.arr (pkgs.map (fun p => Lean.Json.mkObj [
      ("name", p.name), ("path", p.path), ("entry", p.entry),
      ("version", version), ("description", p.description),
      ("deps", Lean.Json.arr (p.deps.map Lean.Json.str).toArray),
      ("import", s!"import {p.entry}")])).toArray)]

/-- 驗證 registry 與 lakefile/檔案系統一致；回傳錯誤清單（空 = 通過）。 -/
def validateRegistry (root : System.FilePath) (version : String)
    (pkgs : List Pkg) (json : Lean.Json) : IO (List String) := do
  let mut errs : List String := []
  let libNames := pkgs.map (·.name)
  -- JSON 內容與產生結果一致（--check 時用來抓 registry.json 過期）
  match json.getObjVal? "packages" with
  | .error _ => errs := errs ++ ["registry.json 缺少 packages 欄位"]
  | .ok arr =>
    match arr.getArr? with
    | .error _ => errs := errs ++ ["registry.json packages 不是陣列"]
    | .ok entries =>
      if entries.size != pkgs.length then
        errs := errs ++ [s!"registry.json 有 {entries.size} 個套件，lakefile 有 {pkgs.length} 個 lean_lib（請重跑 docsite 重新產生）"]
      for e in entries do
        let getStr (k : String) : String :=
          (e.getObjVal? k).toOption.bind (·.getStr?.toOption) |>.getD ""
        let name := getStr "name"
        match pkgs.find? (·.name == name) with
        | none => errs := errs ++ [s!"registry.json 套件 {name} 不在 lakefile 中"]
        | some p =>
          if getStr "path" != p.path then
            errs := errs ++ [s!"{name}: path 不一致（registry={getStr "path"} lakefile={p.path}）"]
          if getStr "entry" != p.entry then
            errs := errs ++ [s!"{name}: entry 不一致"]
          if getStr "description" == "" then
            errs := errs ++ [s!"{name}: description 為空"]
          match (e.getObjVal? "deps").toOption.bind (·.getArr?.toOption) with
          | some deps =>
            for d in deps do
              match d.getStr?.toOption with
              | some dn =>
                if !libNames.contains dn then
                  errs := errs ++ [s!"{name}: dep {dn} 無法解析（不在 registry 中）"]
              | none => errs := errs ++ [s!"{name}: dep 不是字串"]
          | none => errs := errs ++ [s!"{name}: 缺少 deps 陣列"]
  match (json.getObjVal? "version").toOption.bind (·.getStr?.toOption) with
  | some v =>
    if v != version then
      errs := errs ++ [s!"registry.json version={v}，lakefile version={version}"]
  | none => errs := errs ++ ["registry.json 缺少 version"]
  -- 檔案系統：路徑與 entry module 存在
  for p in pkgs do
    if !(← (root / p.path).pathExists) then
      errs := errs ++ [s!"{p.name}: 路徑 {p.path} 不存在"]
    let entryFile := root / p.path / (p.entry ++ ".lean")
    if !(← entryFile.pathExists) then
      errs := errs ++ [s!"{p.name}: entry module {p.path}/{p.entry}.lean 不存在"]
    for d in p.deps do
      if !libNames.contains d then
        errs := errs ++ [s!"{p.name}: dep {d} 無法解析"]
  return errs

/-! ## ipynb → HTML（colab 撰寫的文件） -/

def jsonStr (j : Lean.Json) : String :=
  match j with
  | .str s => s
  | .arr xs => String.join (xs.toList.filterMap (·.getStr?.toOption))
  | _ => ""

/-- 移除 script 標籤（notebook 輸出中的互動圖 JS 不進文件站，只留靜態 fallback）。 -/
partial def stripScriptsAcc (acc : List String) : List Char → String
  | [] => String.join acc.reverse
  | '<' :: 's' :: 'c' :: 'r' :: 'i' :: 'p' :: 't' :: rest =>
      let rec skip : List Char → List Char
        | '<' :: '/' :: 's' :: 'c' :: 'r' :: 'i' :: 'p' :: 't' :: '>' :: r => r
        | _ :: r => skip r
        | [] => []
      stripScriptsAcc acc (skip rest)
  | c :: rest => stripScriptsAcc (String.ofList [c] :: acc) rest

def stripScripts (cs : List Char) : String := stripScriptsAcc [] cs

def renderIpynb (ctx : LinkCtx) (content : String) : Except String (String × String) := do
  let json ← Lean.Json.parse content
  let cells ← (json.getObjVal? "cells").mapError (fun _ => "ipynb 缺少 cells")
  let cells ← cells.getArr?.mapError (fun _ => "ipynb cells 不是陣列")
  let mut html := ""
  let mut text := ""
  for cell in cells do
    let cellType := (cell.getObjVal? "cell_type").toOption.bind (·.getStr?.toOption)
      |>.getD ""
    let source := (cell.getObjVal? "source").toOption.map jsonStr |>.getD ""
    text := text ++ source ++ "\n"
    if cellType == "markdown" then
      html := html ++ renderMd ctx source
    else if cellType == "code" then
      html := html ++ codeBlock "lean" (trim source)
      let outputs := (cell.getObjVal? "outputs").toOption.bind (·.getArr?.toOption)
        |>.getD #[]
      for out in outputs do
        let data := (out.getObjVal? "data").toOption
        let htmlOut := data.bind (fun d => (d.getObjVal? "text/html").toOption)
          |>.map jsonStr |>.getD ""
        let png := data.bind (fun d => (d.getObjVal? "image/png").toOption)
          |>.map jsonStr |>.getD ""
        let plain := data.bind (fun d => (d.getObjVal? "text/plain").toOption)
          |>.map jsonStr |>.getD ""
        let stream := (out.getObjVal? "text").toOption.map jsonStr |>.getD ""
        if htmlOut != "" then
          html := html ++ "<div class=\"nb-output\">" ++ stripScripts htmlOut.toList ++ "</div>\n"
        else if png != "" then
          html := html ++ s!"<div class=\"nb-output\"><img alt=\"output\" src=\"data:image/png;base64,{png}\"></div>\n"
        else if plain != "" || stream != "" then
          html := html ++ s!"<pre class=\"nb-output\">{esc (plain ++ stream)}</pre>\n"
  return (html, text)

/-! ## 文件站產生 -/

structure Page where
  outPath : String     -- 站台相對，如 tutorial/01-tensor.html
  title : String
  sec : String
  body : String
  searchText : String

def outDirOf (outPath : String) : String :=
  match outPath.splitOn "/" with
  | [_] => ""
  | parts => String.intercalate "/" parts.dropLast

def styleCss : String := "
:root{--bg:#fff;--fg:#1a1a2e;--muted:#666;--accent:#b58900;--code-bg:#f6f6f0;--border:#e0e0d8}
@media(prefers-color-scheme:dark){:root{--bg:#14141c;--fg:#e8e8e0;--muted:#999;--code-bg:#1e1e2a;--border:#333}}
*{box-sizing:border-box}body{margin:0;font-family:-apple-system,'PingFang TC','Noto Sans TC',sans-serif;background:var(--bg);color:var(--fg);line-height:1.7}
header{position:sticky;top:0;background:var(--bg);border-bottom:1px solid var(--border);padding:.6em 1.2em;display:flex;gap:1em;align-items:center;z-index:10}
header .brand{font-weight:700;font-size:1.2em;color:var(--fg);text-decoration:none}
header .brand span{color:var(--accent)}
#search{flex:1;max-width:420px;padding:.4em .8em;border:1px solid var(--border);border-radius:6px;background:var(--code-bg);color:var(--fg)}
#search-results{position:absolute;top:3.2em;left:8em;background:var(--bg);border:1px solid var(--border);border-radius:8px;max-width:560px;box-shadow:0 4px 20px rgba(0,0,0,.15)}
#search-results a{display:block;padding:.5em 1em;color:var(--fg);text-decoration:none}
#search-results a:hover{background:var(--code-bg)}
.layout{display:flex;max-width:1280px;margin:0 auto}
nav{width:260px;flex-shrink:0;padding:1.2em;border-right:1px solid var(--border);position:sticky;top:3.4em;height:calc(100vh - 3.4em);overflow-y:auto;font-size:.92em}
nav h3{margin:1em 0 .3em;color:var(--muted);font-size:.85em;text-transform:uppercase}
nav a{display:block;padding:.18em .4em;color:var(--fg);text-decoration:none;border-radius:4px}
nav a:hover,nav a.active{background:var(--code-bg);color:var(--accent)}
main{flex:1;padding:1.2em 2.2em;min-width:0}
main a{color:var(--accent)}
code{background:var(--code-bg);padding:.1em .35em;border-radius:4px;font-size:.92em}
pre{background:var(--code-bg);padding:1em;border-radius:8px;overflow-x:auto}
pre code{background:none;padding:0}
.tok-k{color:#8959a8;font-weight:600}.tok-c{color:var(--muted);font-style:italic}
.tok-s{color:#718c00}.tok-n{color:#f5871f}
table{border-collapse:collapse;margin:1em 0;display:block;overflow-x:auto}
th,td{border:1px solid var(--border);padding:.4em .8em;text-align:left}
blockquote{border-left:3px solid var(--accent);margin:1em 0;padding:.2em 1em;color:var(--muted)}
.nb-output{background:var(--code-bg);border-radius:8px;padding:.8em 1em;margin:.5em 0 1em}
img{max-width:100%}
footer{padding:2em;text-align:center;color:var(--muted);font-size:.9em}
@media(max-width:800px){nav{display:none}main{padding:1em}}
"

def searchJs : String := "
(function(){
  var input=document.getElementById('search'),box=document.getElementById('search-results');
  if(!input||!window.SEARCH_INDEX)return;
  var base=input.getAttribute('data-base')||'';
  input.addEventListener('input',function(){
    var q=input.value.trim().toLowerCase();
    if(q.length<2){box.innerHTML='';return;}
    var hits=window.SEARCH_INDEX.filter(function(p){
      return p.title.toLowerCase().indexOf(q)>=0||p.text.toLowerCase().indexOf(q)>=0;
    }).slice(0,12);
    box.innerHTML=hits.map(function(p){
      return '<a href=\"'+base+p.url+'\">'+p.title+' <small>'+p.sec+'</small></a>';
    }).join('')||'<a>無結果</a>';
  });
  document.addEventListener('click',function(e){if(e.target!==input)box.innerHTML='';});
})();
"

def katexInit : String :=
  "window.addEventListener('load',function(){if(window.renderMathInElement)renderMathInElement(document.body);});"

def pageHtml (pages : List Page) (page : Page) : String :=
  let dir := outDirOf page.outPath
  let pfx := if dir == "" then "" else String.join (List.replicate (dir.splitOn "/").length "../")
  let sections := ["教學", "套件", "Notebook", "設計文件"]
  let nav := String.join (sections.map (fun sec =>
    let links := pages.filter (·.sec == sec) |>.map (fun p =>
      let active := if p.outPath == page.outPath then " class=\"active\"" else ""
      s!"<a href=\"{relLink dir p.outPath}\"{active}>{esc p.title}</a>")
    if links.isEmpty then "" else s!"<h3>{sec}</h3>" ++ String.join links))
  s!"<!doctype html>
<html lang=\"zh-Hant\">
<head>
<meta charset=\"utf-8\">
<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
<title>{esc page.title} · leanai 文件</title>
<link rel=\"stylesheet\" href=\"{pfx}assets/style.css\">
<link rel=\"stylesheet\" href=\"https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css\">
</head>
<body>
<header>
<a class=\"brand\" href=\"{pfx}index.html\">lean<span>ai</span> 文件</a>
<input id=\"search\" type=\"search\" placeholder=\"搜尋文件…\" data-base=\"{pfx}\">
<div id=\"search-results\"></div>
<a href=\"{repoUrl}\">GitHub</a>
</header>
<div class=\"layout\">
<nav>
<a href=\"{pfx}index.html\">首頁</a>
<a href=\"{pfx}registry.html\">套件 Registry</a>
{nav}
</nav>
<main>
{page.body}
</main>
</div>
<footer>由 docsite（Lean）產生 · leanai：Python 能做的，Lean 也能做</footer>
<script src=\"{pfx}assets/search-index.js\"></script>
<script src=\"{pfx}assets/search.js\"></script>
<script defer src=\"https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js\"></script>
<script defer src=\"https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js\"></script>
<script>{katexInit}</script>
</body>
</html>
"

def listDir (dir : System.FilePath) : IO (List String) := do
  if !(← dir.pathExists) then return []
  let entries ← dir.readDir
  return (entries.map (·.fileName)).toList

def baseName (file : String) : String :=
  match file.splitOn "." with
  | parts => String.intercalate "." parts.dropLast

/-- 收集所有頁面（先建 pageMap 供連結改寫，再渲染）。 -/
def collectPages (root : System.FilePath) (version : String)
    (pkgs : List Pkg) : IO (List Page) := do
  -- 來源清單：(repo 相對路徑, 站台路徑, 區段)
  let tutorialFiles := (← listDir (root / "doc" / "tutorial"))
    |>.filter (fun f => f.endsWith ".md" || f.endsWith ".ipynb")
    |>.toArray.qsort (· < ·) |>.toList
  let mdFiles := (← listDir (root / "doc" / "md"))
    |>.filter (·.endsWith ".md") |>.toArray.qsort (· < ·) |>.toList
  let mut sources : List (String × String × String) := []
  for f in tutorialFiles do
    let out := if f == "README.md" then "tutorial/index.html"
      else s!"tutorial/{baseName f}.html"
    sources := sources ++ [(s!"doc/tutorial/{f}", out, "教學")]
  for p in pkgs do
    let readme := if p.path == "." then "README.md" else s!"{p.path}/README.md"
    let shared := (pkgs.filter (·.path == p.path)).length > 1
    if !shared && (← (root / readme).pathExists) then
      sources := sources ++ [(readme, s!"packages/{p.name}.html", "套件")]
  if ← (root / "util/notebook/examples/demo.ipynb").pathExists then
    sources := sources ++ [("util/notebook/examples/demo.ipynb",
      "notebook/demo.html", "Notebook")]
  for f in mdFiles do
    sources := sources ++ [(s!"doc/md/{f}", s!"md/{baseName f}.html", "設計文件")]
  let pageMap := sources.map (fun (src, out, _) => (src, out))
  let mut pages : List Page := []
  for (src, out, secName) in sources do
    let content ← IO.FS.readFile (root / src)
    let srcDir := outDirOf src
    let ctx : LinkCtx := { srcDir := srcDir, outDir := outDirOf out, pageMap := pageMap }
    if src.endsWith ".ipynb" then
      match renderIpynb ctx content with
      | .ok (body, text) =>
        pages := pages ++ [Page.mk out (mdTitle text (baseName src)) secName body
          (plainText text)]
      | .error e => IO.eprintln s!"警告：{src} 解析失敗：{e}"
    else
      pages := pages ++ [Page.mk out (mdTitle content (baseName src)) secName
        (renderMd ctx content) (plainText content)]
  -- 無 README（或共用目錄）的套件：stub 頁（說明/import/相依/GitHub 連結）
  for p in pkgs do
    if (pages.find? (·.outPath == s!"packages/{p.name}.html")).isNone then
      let deps := if p.deps.isEmpty then "—"
        else String.intercalate ", " (p.deps.map (fun d =>
          s!"<a href=\"{d}.html\">{d}</a>"))
      let body := s!"<h1>{p.name}</h1>\n<p>{esc p.description}</p>\n"
        ++ s!"<table><tbody><tr><th>路徑</th><td><code>{p.path}</code></td></tr>"
        ++ s!"<tr><th>Entry</th><td><code>import {p.entry}</code></td></tr>"
        ++ s!"<tr><th>版本</th><td>{version}</td></tr>"
        ++ s!"<tr><th>相依</th><td>{deps}</td></tr></tbody></table>\n"
        ++ s!"<p>原始碼：<a href=\"{repoUrl}/tree/main/{p.path}\">{repoUrl}/tree/main/{p.path}</a></p>\n"
      pages := pages ++ [Page.mk s!"packages/{p.name}.html" p.name "套件" body
        (p.name ++ " " ++ p.description)]
  -- 首頁：教學 README（以根目錄為連結基準重新渲染）+ registry 摘要
  let tutorialReadme ← IO.FS.readFile (root / "doc/tutorial/README.md")
  let homeCtx : LinkCtx := { srcDir := "doc/tutorial", outDir := "", pageMap := pageMap }
  let tutorialIndex := some (Page.mk "index.html" "" "" (renderMd homeCtx tutorialReadme) "")
  let pkgRows := String.join (pkgs.map (fun p =>
    s!"<tr><td><a href=\"packages/{p.name}.html\">{p.name}</a></td><td><code>{p.path}</code></td><td>{esc p.description}</td></tr>\n"))
  let homeBody := (tutorialIndex.map (·.body) |>.getD "")
    ++ s!"<h2>套件一覽（{pkgs.length} 個 lean_lib，版本 {version}）</h2>\n<table><thead><tr><th>套件</th><th>路徑</th><th>說明</th></tr></thead><tbody>{pkgRows}</tbody></table>\n"
  pages := Page.mk "index.html" "leanai 使用教學" "" homeBody
    "leanai 教學 套件 registry" :: pages
  -- Registry 頁
  let regRows := String.join (pkgs.map (fun p =>
    let deps := if p.deps.isEmpty then "—" else String.intercalate ", " p.deps
    s!"<tr><td><a href=\"packages/{p.name}.html\">{p.name}</a></td><td>{version}</td><td><code>{p.path}</code></td><td><code>import {p.entry}</code></td><td>{deps}</td><td>{esc p.description}</td></tr>\n"))
  let regBody := s!"<h1>套件 Registry</h1>
<p>leanai 是單一 Lake 套件，內含 {pkgs.length} 個 <code>lean_lib</code>。清單即文件：
<code>doc/registry.json</code> 由 <code>docsite</code> 從 <code>lakefile.lean</code> 與各套件
README 產生並驗證（路徑、entry module、相依皆可解析）。</p>
<h2>安裝</h2>
<pre><code>-- 你的 lakefile.lean
require leanai from git \"{repoUrl}\"</code></pre>
<p>之後 <code>import Leanai</code> 取得全部，或只 import 需要的套件（下表 entry 欄）。</p>
<table><thead><tr><th>套件</th><th>版本</th><th>路徑</th><th>Entry</th><th>相依</th><th>說明</th></tr></thead>
<tbody>{regRows}</tbody></table>
"
  pages := pages ++ [Page.mk "registry.html" "套件 Registry" "" regBody
    ("registry 套件 安裝 require " ++ String.join (pkgs.map (·.name)))]
  return pages

def writeFile (path : System.FilePath) (content : String) : IO Unit := do
  if let some parent := path.parent then IO.FS.createDirAll parent
  IO.FS.writeFile path content

/-- 寫出站台；回傳產生檔案清單（站台相對路徑）。 -/
def writeSite (outDir : System.FilePath) (pages : List Page) :
    IO (List String) := do
  IO.FS.createDirAll outDir
  let mut files : List String := []
  for page in pages do
    writeFile (outDir / page.outPath) (pageHtml pages page)
    files := page.outPath :: files
  writeFile (outDir / "assets/style.css") styleCss
  writeFile (outDir / "assets/search.js") searchJs
  let indexJson := Lean.Json.arr (pages.map (fun p => Lean.Json.mkObj [
    ("title", p.title), ("url", p.outPath), ("section", p.sec),
    ("text", p.searchText)])).toArray
  writeFile (outDir / "search-index.json") (indexJson.pretty ++ "\n")
  writeFile (outDir / "assets/search-index.js")
    ("window.SEARCH_INDEX=" ++ indexJson.compress ++ ";\n")
  writeFile (outDir / ".nojekyll") ""
  files := files ++ ["assets/style.css", "assets/search.js",
    "assets/search-index.js", "search-index.json", ".nojekyll"]
  return files

/-- 連結檢查：站內 href/src 必須指向已產生檔案。回傳 (檢查數, 壞連結)。 -/
def checkLinks (outDir : System.FilePath) (files : List String)
    (pages : List Page) : IO (Nat × List String) := do
  let mut count := 0
  let mut broken : List String := []
  for page in pages do
    let html ← IO.FS.readFile (outDir / page.outPath)
    for attr in ["href=\"", "src=\""] do
      for chunk in (html.splitOn attr).tail do
        let url := (chunk.splitOn "\"").headD ""
        if url == "" || url.startsWith "http" || url.startsWith "#" ||
           url.startsWith "mailto:" || url.startsWith "data:" then
          continue
        count := count + 1
        let path := (url.splitOn "#").headD ""
        let resolved := normalizePath
          (if outDirOf page.outPath == "" then path
           else outDirOf page.outPath ++ "/" ++ path)
        if !files.contains resolved then
          broken := broken ++ [s!"{page.outPath} → {url}"]
  return (count, broken)

end DocSite

open DocSite

def main (args : List String) : IO UInt32 := do
  let checkOnly := args.contains "--check"
  let outArg := match args with
    | "--out" :: d :: _ => some d
    | _ => match (args.dropWhile (· != "--out")) with
      | _ :: d :: _ => some d
      | _ => none
  match args with
  | "--render" :: f :: _ =>
    let content ← IO.FS.readFile f
    let ctx : LinkCtx := { srcDir := "doc/tutorial", outDir := "tutorial", pageMap := [] }
    IO.println (renderMd ctx content).length
    return 0
  | _ => pure ()
  let root : System.FilePath := "."
  unless ← (root / "lakefile.lean").pathExists do
    IO.eprintln "錯誤：請在 leanai 儲存庫根目錄執行 docsite"
    return 1
  let (version, pkgs) ← buildRegistry root
  let registryPath := root / "doc" / "registry.json"
  let json ← if checkOnly then
      if ← registryPath.pathExists then
        match Lean.Json.parse (← IO.FS.readFile registryPath) with
        | .ok j => pure j
        | .error e =>
          IO.eprintln s!"錯誤：doc/registry.json 解析失敗：{e}"
          return 1
      else
        IO.eprintln "錯誤：doc/registry.json 不存在（先跑 docsite 產生）"
        return 1
    else
      let j := registryJson version pkgs
      writeFile registryPath (j.pretty ++ "\n")
      IO.println s!"registry：doc/registry.json（{pkgs.length} 個套件，版本 {version}）"
      pure j
  let errs ← validateRegistry root version pkgs json
  if errs.isEmpty then
    IO.println s!"registry 驗證通過：{pkgs.length} 個套件，路徑/entry/deps 皆可解析"
  else
    for e in errs do IO.eprintln s!"registry 錯誤：{e}"
    return 1
  let pages ← collectPages root version pkgs
  let outDir : System.FilePath := outArg.getD "doc/site"
  let files ← writeSite outDir pages
  IO.println s!"文件站：{pages.length} 頁 → {outDir}/（教學/套件/notebook/設計文件/registry）"
  let (linkCount, broken) ← checkLinks outDir files pages
  if broken.isEmpty then
    IO.println s!"連結檢查通過：{linkCount} 個站內連結，0 壞連結"
    return 0
  else
    for b in broken do IO.eprintln s!"壞連結：{b}"
    IO.eprintln s!"連結檢查失敗：{broken.length}/{linkCount} 壞連結"
    return 1
