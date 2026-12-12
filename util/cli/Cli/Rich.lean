/-! # Cli.Rich — 終端機 UI（rich 式）

ANSI 顏色/樣式、表格（box-drawing、CJK 雙寬對齊）、進度條、spinner、
樹狀圖、panel、水平線、以及 `[bold red]...[/]` 迷你 markup。

顏色開關：Lean core 無 isatty，因此以環境變數判斷——`NO_COLOR` 存在或
`TERM=dumb` 時停用，`CLICOLOR_FORCE` 存在時強制啟用，其餘預設啟用。
呼叫端可用 `Rich.setColorEnabled` 明確覆寫（例如偵測到輸出被重導向時）。
所有 render 函數都是純函數回傳字串，方便測試；IO 版只是印出。 -/

namespace Cli.Rich

/-! ## 顏色與樣式 -/

inductive Color where
  | black | red | green | yellow | blue | magenta | cyan | white
  | brightBlack | brightRed | brightGreen | brightYellow
  | brightBlue | brightMagenta | brightCyan | brightWhite
deriving Repr, Inhabited, BEq

namespace Color
def fgCode : Color → Nat
  | .black => 30 | .red => 31 | .green => 32 | .yellow => 33
  | .blue => 34 | .magenta => 35 | .cyan => 36 | .white => 37
  | .brightBlack => 90 | .brightRed => 91 | .brightGreen => 92 | .brightYellow => 93
  | .brightBlue => 94 | .brightMagenta => 95 | .brightCyan => 96 | .brightWhite => 97

def bgCode (c : Color) : Nat := c.fgCode + 10

def ofName? : String → Option Color
  | "black" => some .black | "red" => some .red | "green" => some .green
  | "yellow" => some .yellow | "blue" => some .blue | "magenta" => some .magenta
  | "cyan" => some .cyan | "white" => some .white
  | "bright_black" => some .brightBlack | "bright_red" => some .brightRed
  | "bright_green" => some .brightGreen | "bright_yellow" => some .brightYellow
  | "bright_blue" => some .brightBlue | "bright_magenta" => some .brightMagenta
  | "bright_cyan" => some .brightCyan | "bright_white" => some .brightWhite
  | _ => none
end Color

structure Style where
  fg : Option Color := none
  bg : Option Color := none
  bold : Bool := false
  dim : Bool := false
  italic : Bool := false
  underline : Bool := false
  strikethrough : Bool := false
deriving Repr, Inhabited

namespace Style
def plain : Style := {}
def isPlain (s : Style) : Bool :=
  s.fg.isNone && s.bg.isNone && !s.bold && !s.dim && !s.italic &&
  !s.underline && !s.strikethrough

def codes (s : Style) : List Nat :=
  (if s.bold then [1] else []) ++ (if s.dim then [2] else []) ++
  (if s.italic then [3] else []) ++ (if s.underline then [4] else []) ++
  (if s.strikethrough then [9] else []) ++
  (match s.fg with | some c => [c.fgCode] | none => []) ++
  (match s.bg with | some c => [c.bgCode] | none => [])

/-- 合併樣式：other 的欄位覆蓋 s（markup 巢狀用）。 -/
def merge (s other : Style) : Style :=
  { fg := other.fg.or s.fg
    bg := other.bg.or s.bg
    bold := s.bold || other.bold
    dim := s.dim || other.dim
    italic := s.italic || other.italic
    underline := s.underline || other.underline
    strikethrough := s.strikethrough || other.strikethrough }
end Style

/-- 全域顏色開關覆寫（none = 依環境變數判斷）。 -/
initialize colorOverride : IO.Ref (Option Bool) ← IO.mkRef none

def setColorEnabled (enabled : Bool) : IO Unit :=
  colorOverride.set (some enabled)

/-- 依 NO_COLOR / TERM=dumb / CLICOLOR_FORCE 判斷是否輸出顏色。
core 無 isatty，重導向到檔案時請呼叫 `setColorEnabled false`。 -/
def colorEnabled : IO Bool := do
  match ← colorOverride.get with
  | some b => return b
  | none =>
    if (← IO.getEnv "CLICOLOR_FORCE").isSome then return true
    if (← IO.getEnv "NO_COLOR").isSome then return false
    if (← IO.getEnv "TERM") == some "dumb" then return false
    return true

/-- 以樣式包裝文字（無條件加 ANSI 碼；純函數，測試用）。
需要環境判斷時用 `styledIO`。 -/
def styled (style : Style) (text : String) : String :=
  if style.isPlain then text
  else
    let codes := ";".intercalate (style.codes.map toString)
    s!"\x1b[{codes}m{text}\x1b[0m"

def styledIO (style : Style) (text : String) : IO String := do
  if ← colorEnabled then return styled style text else return text

/-! ## 顯示寬度（CJK 雙寬） -/

/-- 字元顯示寬度：CJK/全形為 2，組合字元與控制字元為 0，其餘為 1。
範圍涵蓋常見 East Asian Wide/Fullwidth 區段（非完整 wcwidth 表）。 -/
def charWidth (c : Char) : Nat :=
  let n := c.toNat
  if n < 0x20 || (0x7f ≤ n && n < 0xa0) then 0
  else if (0x300 ≤ n && n ≤ 0x36f) || (0x20d0 ≤ n && n ≤ 0x20ff) ||
          (0xfe20 ≤ n && n ≤ 0xfe2f) then 0  -- 組合標記
  else if (0x1100 ≤ n && n ≤ 0x115f) ||  -- Hangul Jamo
          (0x2e80 ≤ n && n ≤ 0x303e) ||  -- CJK 部首/標點
          (0x3041 ≤ n && n ≤ 0x33ff) ||  -- 平假名/片假名/注音/CJK 相容
          (0x3400 ≤ n && n ≤ 0x4dbf) ||  -- CJK 擴展 A
          (0x4e00 ≤ n && n ≤ 0x9fff) ||  -- CJK 統一漢字
          (0xa000 ≤ n && n ≤ 0xa4cf) ||  -- 彝文
          (0xac00 ≤ n && n ≤ 0xd7a3) ||  -- Hangul 音節
          (0xf900 ≤ n && n ≤ 0xfaff) ||  -- CJK 相容漢字
          (0xfe30 ≤ n && n ≤ 0xfe6f) ||  -- CJK 相容形式
          (0xff00 ≤ n && n ≤ 0xff60) ||  -- 全形 ASCII
          (0xffe0 ≤ n && n ≤ 0xffe6) ||
          (0x20000 ≤ n && n ≤ 0x2fffd) ||
          (0x30000 ≤ n && n ≤ 0x3fffd) then 2
  else 1

/-- 移除 ANSI escape 序列（計算已上色文字寬度用）。 -/
def stripAnsi (s : String) : String :=
  let rec go : Nat → List Char → List Char
    | 0, _ => []
    | _ + 1, [] => []
    | fuel + 1, '\x1b' :: '[' :: rest =>
      go fuel (rest.dropWhile (fun c => !(0x40 ≤ c.toNat && c.toNat ≤ 0x7e)) |>.drop 1)
    | fuel + 1, c :: rest => c :: go fuel rest
  String.ofList (go (s.length + 1) s.toList)

/-- 字串顯示寬度（忽略 ANSI 碼）。 -/
def displayWidth (s : String) : Nat :=
  (stripAnsi s).toList.foldl (fun acc c => acc + charWidth c) 0

/-- 終端寬度：COLUMNS 環境變數，否則 80。 -/
def terminalWidth : IO Nat := do
  match (← IO.getEnv "COLUMNS").bind (·.toNat?) with
  | some n => if n > 0 then return n else return 80
  | none => return 80

inductive Align where | left | center | right
deriving Repr, Inhabited, BEq

/-- 將文字補齊到指定顯示寬度（已上色文字亦可，ANSI 碼不計寬）。 -/
def padToWidth (s : String) (width : Nat) (align : Align := .left) : String :=
  let w := displayWidth s
  if w ≥ width then s
  else
    let total := width - w
    let (leftPad, rightPad) := match align with
      | .left => (0, total)
      | .right => (total, 0)
      | .center => (total / 2, total - total / 2)
    String.ofList (List.replicate leftPad ' ') ++ s ++
      String.ofList (List.replicate rightPad ' ')

/-! ## Markup：`[bold red]文字[/]` -/

private def parseStyleWords (words : List String) : Option Style :=
  words.foldlM (fun (st : Style) w =>
    if w == "bold" then some { st with bold := true }
    else if w == "dim" then some { st with dim := true }
    else if w == "italic" then some { st with italic := true }
    else if w == "underline" then some { st with underline := true }
    else if w == "strike" || w == "strikethrough" then some { st with strikethrough := true }
    else if w.startsWith "on_" then
      (Color.ofName? (w.drop 3).toString).map (fun c => { st with bg := some c })
    else (Color.ofName? w).map (fun c => { st with fg := some c })) {}

/-- 解析 markup：`[bold red]...[/]`、`[/bold]` 關閉最近一層、`[[` 為字面 `[`。
無法辨識的標籤原樣保留。巢狀樣式合併輸出。 -/
def markup (s : String) : String :=
  let rec go : Nat → List Style → String → List Char → String
    | 0, _, acc, _ => acc
    | _ + 1, stack, acc, [] => if stack.isEmpty then acc else acc ++ "\x1b[0m"
    | fuel + 1, stack, acc, '[' :: '[' :: rest => go fuel stack (acc ++ "[") rest
    | fuel + 1, stack, acc, '[' :: rest =>
      let (tagChars, rest') := rest.span (· != ']')
      match rest' with
      | ']' :: rest'' =>
        let tag := (String.ofList tagChars).trimAscii.toString
        if tag == "/" || tag.startsWith "/" then
          match stack with
          | [] => go fuel [] (acc ++ "[" ++ String.ofList tagChars ++ "]") rest''
          | _ :: stack' =>
            let merged := stack'.reverse.foldl Style.merge {}
            let reapply :=
              if merged.isPlain then ""
              else s!"\x1b[{";".intercalate (merged.codes.map toString)}m"
            go fuel stack' (acc ++ "\x1b[0m" ++ reapply) rest''
        else
          match parseStyleWords (tag.splitOn " " |>.filter (!·.isEmpty)) with
          | some st =>
            let merged := (stack.reverse.foldl Style.merge {}).merge st
            go fuel (st :: stack)
              (acc ++ s!"\x1b[{";".intercalate (merged.codes.map toString)}m") rest''
          | none => go fuel stack (acc ++ "[" ++ String.ofList tagChars ++ "]") rest''
      | _ => acc ++ "[" ++ String.ofList rest
    | fuel + 1, stack, acc, c :: rest => go fuel stack (acc ++ String.ofList [c]) rest
  go (s.length + 1) [] "" s.toList

def printMarkup (s : String) : IO Unit := do
  if ← colorEnabled then IO.println (markup s)
  else IO.println (stripAnsi (markup s))

/-! ## 表格 -/

structure Table where
  headers : List String := []
  rows : List (List String) := []
  aligns : List Align := []
  title : Option String := none
  headerStyle : Style := { bold := true }
  /-- 是否畫邊框（false = 僅以空格分隔欄位）。 -/
  border : Bool := true
deriving Inhabited

namespace Table

private def columnWidths (t : Table) : List Nat :=
  let cols := (t.headers :: t.rows).foldl (fun acc row =>
    let rec merge : List Nat → List String → List Nat
      | [], [] => []
      | [], c :: cs => displayWidth c :: merge [] cs
      | w :: ws, [] => w :: merge ws []
      | w :: ws, c :: cs => max w (displayWidth c) :: merge ws cs
    merge acc row) []
  cols

private def alignOf (t : Table) (i : Nat) : Align :=
  (t.aligns[i]?).getD .left

/-- 渲染表格為字串（不含尾端換行）。欄寬依內容（含 CJK 雙寬）自動決定。 -/
def render (t : Table) : String :=
  let widths := t.columnWidths
  let cell (s : String) (i : Nat) (w : Nat) : String :=
    " " ++ padToWidth s w (t.alignOf i) ++ " "
  let rowLine (row : List String) (style : Style) : String :=
    if t.border then
      let cells := (List.range widths.length).map (fun i =>
        cell (styled style ((row[i]?).getD "")) i ((widths[i]?).getD 0))
      "│" ++ "│".intercalate cells ++ "│"
    else
      let cells := (List.range widths.length).map (fun i =>
        padToWidth (styled style ((row[i]?).getD "")) ((widths[i]?).getD 0) (t.alignOf i))
      ("  ".intercalate cells).trimAsciiEnd.toString
  let borderLine (left mid right : String) : String :=
    left ++ mid.intercalate (widths.map (fun w =>
      String.ofList (List.replicate (w + 2) '─'))) ++ right
  let titleLines := match t.title with
    | some title =>
      let totalWidth := widths.foldl (· + ·) 0 + 3 * widths.length + 1
      [padToWidth (styled { bold := true } title) totalWidth .center]
    | none => []
  let headerLines :=
    if t.headers.isEmpty then []
    else [rowLine t.headers t.headerStyle]
  let bodyLines := t.rows.map (fun r => rowLine r {})
  let lines :=
    if t.border then
      titleLines ++ [borderLine "┌" "┬" "┐"] ++ headerLines ++
        (if t.headers.isEmpty then [] else [borderLine "├" "┼" "┤"]) ++
        bodyLines ++ [borderLine "└" "┴" "┘"]
    else
      titleLines ++ headerLines ++ bodyLines
  "\n".intercalate lines

def print (t : Table) : IO Unit := do
  let rendered := t.render
  if ← colorEnabled then IO.println rendered
  else IO.println (stripAnsi rendered)

end Table

/-! ## 進度條與 spinner -/

private def partialBlocks : Array String :=
  #["", "▏", "▎", "▍", "▌", "▋", "▊", "▉"]

/-- 渲染進度條：`label ██████▌     42% (42/100) eta 3s`。
`width` 為條本身寬度（字元數）。 -/
def progressBar (done total : Nat) (width : Nat := 30)
    (label : String := "") (etaSeconds : Option Nat := none) : String :=
  let frac := if total == 0 then 1.0 else done.toFloat / total.toFloat
  let frac := min 1.0 (max 0.0 frac)
  let filledFloat := frac * width.toFloat
  let full := filledFloat.floor.toUInt64.toNat
  let partialIdx := ((filledFloat - full.toFloat) * 8).floor.toUInt64.toNat
  let partialStr := if full < width then partialBlocks.getD partialIdx "" else ""
  let bar := String.ofList (List.replicate full '█') ++ partialStr ++
    String.ofList (List.replicate (width - full - (if partialStr.isEmpty then 0 else 1)) '░')
  let percent := (frac * 100).round.toUInt64.toNat
  let labelPart := if label.isEmpty then "" else label ++ " "
  let etaPart := match etaSeconds with
    | some s => s!" eta {s}s"
    | none => ""
  s!"{labelPart}{bar} {percent}% ({done}/{total}){etaPart}"

/-- IO 進度條：update 以 \r 覆寫同一行，finish 換行。 -/
structure Progress where
  total : Nat
  label : String := ""
  width : Nat := 30
  startMs : Nat

namespace Progress
def start (total : Nat) (label : String := "") (width : Nat := 30) : IO Progress := do
  return { total, label, width, startMs := ← IO.monoMsNow }

def update (p : Progress) (done : Nat) : IO Unit := do
  let elapsedMs := (← IO.monoMsNow) - p.startMs
  let eta := if done == 0 || done ≥ p.total then none
    else some ((elapsedMs * (p.total - done) / done + 999) / 1000)
  IO.print ("\r\x1b[K" ++ progressBar done p.total p.width p.label eta)
  (← IO.getStdout).flush

def finish (p : Progress) : IO Unit := do
  IO.println ("\r\x1b[K" ++ progressBar p.total p.total p.width p.label)
end Progress

/-- Spinner 動畫幀。 -/
def spinnerFrames : Array String :=
  #["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

def spinnerFrame (tick : Nat) (label : String := "") : String :=
  let frame := spinnerFrames.getD (tick % spinnerFrames.size) ""
  if label.isEmpty then frame else s!"{frame} {label}"

/-! ## 樹、panel、水平線 -/

inductive Tree where
  | node (label : String) (children : List Tree)
deriving Inhabited

namespace Tree
def leaf (label : String) : Tree := .node label []

/-- 渲染樹狀圖（root 在第一行，子節點以 ├──/└── 連接）。 -/
def render : Tree → String
  | .node label children =>
    let rec lines (pfx : String) : List Tree → List String
      | [] => []
      | [.node l cs] =>
        (pfx ++ "└── " ++ l) :: lines (pfx ++ "    ") cs
      | .node l cs :: rest =>
        (pfx ++ "├── " ++ l) :: lines (pfx ++ "│   ") cs ++ lines pfx rest
    "\n".intercalate (label :: lines "" children)
end Tree

/-- 將文字包進圓角框，可帶標題。多行文字逐行對齊（CJK 雙寬）。 -/
def panel (text : String) (title : Option String := none) : String :=
  let textLines := text.splitOn "\n"
  let contentWidth := textLines.foldl (fun w l => max w (displayWidth l)) 0
  let titleWidth := match title with
    | some t => displayWidth t + 2
    | none => 0
  let innerWidth := max contentWidth titleWidth
  let top := match title with
    | some t =>
      let titlePart := "─ " ++ t ++ " "
      "╭" ++ titlePart ++
        String.ofList (List.replicate (innerWidth + 2 - displayWidth titlePart) '─') ++ "╮"
    | none =>
      "╭" ++ String.ofList (List.replicate (innerWidth + 2) '─') ++ "╮"
  let body := textLines.map (fun l => "│ " ++ padToWidth l innerWidth ++ " │")
  let bottom := "╰" ++ String.ofList (List.replicate (innerWidth + 2) '─') ++ "╯"
  "\n".intercalate ([top] ++ body ++ [bottom])

/-- 水平線，可帶置中標題：`──── 標題 ────`。 -/
def rule (title : String := "") (width : Nat := 80) : String :=
  if title.isEmpty then String.ofList (List.replicate width '─')
  else
    let label := " " ++ title ++ " "
    let remaining := width - displayWidth label
    let left := remaining / 2
    String.ofList (List.replicate left '─') ++ label ++
      String.ofList (List.replicate (remaining - left) '─')

end Cli.Rich
