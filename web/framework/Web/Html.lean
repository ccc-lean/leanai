/-!
# HTML 解析（BeautifulSoup 式）

容錯 HTML parser + DOM + CSS selector，純 Lean、無相依。

```lean
let doc := Web.Html.parse htmlString
match doc.select ".titleline > a" with
| .ok links => links.map (·.textContent)  -- 標題列表
| .error e  => #[]
```

## Parser 容錯子集（已實作）

- 標籤/屬性名不分大小寫，一律正規化為小寫；屬性值保留原樣（entity 解碼後）。
- Void 元素（`br`、`img`、`input`、`meta`、`link`、`hr` 等 14 個）不需關閉標籤。
- 自動關閉：`p` 被區塊元素起始標籤關閉；`li` 被 `li`；`dt`/`dd` 互相關閉；
  `tr` 被 `tr`；`td`/`th` 被 `td`/`th`/`tr`；`option` 被 `option`/`optgroup`；
  `thead`/`tbody`/`tfoot` 互相關閉；`body` 關閉 `head`；`button` 被 `button`。
- 註解 `<!-- -->`、doctype、`<?...?>` 處理指令直接跳過。
- `script`/`style` 為 raw text（內容不解析標籤、不解 entity）；
  `title`/`textarea` 為 RCDATA（不解析標籤、解 entity）。
- 屬性四種形式：雙引號、單引號、無引號、布林（值為 `""`）；重複屬性取第一個。
- Entity：常用具名（`&amp;`、`&nbsp;`、`&mdash;` 等約 70 個）與數值
  （`&#123;`、`&#x1F600;`）；須有分號，未知 entity 原樣保留。
- 壞掉的 HTML 不會 crash：未關閉標籤在 EOF 自動關閉、孤兒關閉標籤忽略、
  `<` 後面不是標籤起始字元時當文字。
- 自閉合 `/>` 一律採用（HTML5 對非 void 元素會忽略斜線，此處與
  Python `html.parser`/BeautifulSoup 行為一致）。

未實作：HTML5 adoption agency（`<a>`/格式化元素重構）、table foster parenting、
無分號 entity、`<plaintext>`、SVG/MathML foreign content 規則。

## CSS selector 子集

`tag`、`.class`、`#id`、`tag.class`、`tag#id`、`*`、後代（空白）、
子代（`>`）、`[attr]`、`[attr=value]`（值可加引號）、逗號群組（聯集、
文件順序、不重複）。不支援 pseudo-class、兄弟 combinator（`+`/`~`）、
屬性運算子（`^=`、`$=`、`*=`、`~=`、`|=`）。
-/

namespace Web
namespace Html

/-- DOM 節點：元素或文字。 -/
inductive Node where
  | element (tag : String) (attrs : Array (String × String)) (children : Array Node)
  | text (s : String)
deriving Inhabited, Repr, BEq

namespace Node

/-- 元素標籤名（小寫）；文字節點回 `none`。 -/
def tag? : Node → Option String
  | .element t _ _ => some t
  | .text _ => none

def isElement : Node → Bool
  | .element _ _ _ => true
  | .text _ => false

def isText : Node → Bool
  | .text _ => true
  | .element _ _ _ => false

/-- 屬性查詢（名稱不分大小寫）；無此屬性或文字節點回 `none`。 -/
def attr (n : Node) (name : String) : Option String :=
  match n with
  | .element _ attrs _ =>
    let key := name.toLower
    (attrs.find? (·.1 == key)).map (·.2)
  | .text _ => none

/-- 子節點；文字節點回空陣列。 -/
def children : Node → Array Node
  | .element _ _ cs => cs
  | .text _ => #[]

/-- 遞迴串接所有文字內容（BeautifulSoup `get_text()`）。
    `sep` 非空時在文字片段之間插入分隔字串。 -/
partial def textContentSep (n : Node) (sep : String) : String :=
  let rec collect : Node → Array String
    | .text s => if s.isEmpty then #[] else #[s]
    | .element _ _ cs => cs.foldl (fun acc c => acc ++ collect c) #[]
  String.intercalate sep (collect n).toList

/-- 遞迴串接所有文字內容，無分隔。 -/
def textContent (n : Node) : String := n.textContentSep ""

/-- 文件順序（pre-order）找出所有符合述詞的節點，包含自己。 -/
partial def findAll (n : Node) (p : Node → Bool) : Array Node :=
  let rec go (n : Node) (acc : Array Node) : Array Node :=
    let acc := if p n then acc.push n else acc
    n.children.foldl (fun a c => go c a) acc
  go n #[]

/-- 依標籤名找（不分大小寫）。 -/
def findByTag (n : Node) (tag : String) : Array Node :=
  let t := tag.toLower
  n.findAll (fun x => x.tag? == some t)

/-- 以空白切分字串（連續空白視為一個分隔）。 -/
def splitWords (s : String) : Array String := Id.run do
  let mut out : Array String := #[]
  let mut cur : Array Char := #[]
  for c in s.toList do
    if c.isWhitespace then
      if !cur.isEmpty then out := out.push (String.ofList cur.toList); cur := #[]
    else cur := cur.push c
  if !cur.isEmpty then out := out.push (String.ofList cur.toList)
  return out

/-- 依 class 找（class 屬性以空白切分後包含該名）。 -/
def findByClass (n : Node) (cls : String) : Array Node :=
  n.findAll fun x =>
    match x.attr "class" with
    | some v => (splitWords v).contains cls
    | none => false

/-- 依 id 找第一個。 -/
def findById (n : Node) (id : String) : Option Node :=
  (n.findAll (fun x => x.attr "id" == some id))[0]?

end Node

/-! ## Entity 解碼 -/

/-- 常用具名 entity 表（名稱 → 字元）。 -/
def namedEntities : Array (String × Char) := #[
  ("amp", '&'), ("lt", '<'), ("gt", '>'), ("quot", '"'), ("apos", '\''),
  ("nbsp", '\u00A0'), ("copy", '©'), ("reg", '®'), ("trade", '™'),
  ("hellip", '…'), ("mdash", '—'), ("ndash", '–'),
  ("lsquo", '‘'), ("rsquo", '’'), ("ldquo", '“'), ("rdquo", '”'),
  ("laquo", '«'), ("raquo", '»'), ("times", '×'), ("divide", '÷'),
  ("plusmn", '±'), ("deg", '°'), ("micro", 'µ'), ("para", '¶'),
  ("middot", '·'), ("bull", '•'), ("dagger", '†'), ("Dagger", '‡'),
  ("permil", '‰'), ("prime", '′'), ("Prime", '″'), ("oline", '‾'),
  ("frasl", '⁄'), ("euro", '€'), ("pound", '£'), ("yen", '¥'),
  ("cent", '¢'), ("curren", '¤'), ("brvbar", '¦'), ("sect", '§'),
  ("uml", '¨'), ("ordf", 'ª'), ("ordm", 'º'), ("iexcl", '¡'),
  ("iquest", '¿'), ("szlig", 'ß'), ("agrave", 'à'), ("aacute", 'á'),
  ("eacute", 'é'), ("egrave", 'è'), ("ccedil", 'ç'), ("ntilde", 'ñ'),
  ("ouml", 'ö'), ("uuml", 'ü'), ("auml", 'ä'), ("aring", 'å'),
  ("oslash", 'ø'), ("larr", '←'), ("uarr", '↑'),
  ("rarr", '→'), ("darr", '↓'), ("harr", '↔'), ("minus", '−'),
  ("lowast", '∗'), ("radic", '√'), ("infin", '∞'), ("ne", '≠'),
  ("le", '≤'), ("ge", '≥'), ("alpha", 'α'), ("beta", 'β'),
  ("gamma", 'γ'), ("pi", 'π'), ("omega", 'ω'), ("Omega", 'Ω')
]

private def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

private def charOfCodepoint (n : Nat) : Char :=
  if n == 0 || n > 0x10FFFF || (0xD800 ≤ n && n ≤ 0xDFFF) then '�'
  else Char.ofNat n

/-- 解碼字串中的 entity（`&name;`、`&#123;`、`&#x1F600;`）。
    未知或格式錯誤的 entity 原樣保留。 -/
def decodeEntities (s : String) : String := Id.run do
  let cs := s.toList.toArray
  let n := cs.size
  let mut out : Array Char := #[]
  let mut i := 0
  while i < n do
    if cs[i]! == '&' then
      -- 找分號（entity 最長約 32 字元）
      let mut j := i + 1
      let mut semi : Option Nat := none
      while j < n && j ≤ i + 32 do
        if cs[j]! == ';' then semi := some j; break
        if !(cs[j]!.isAlphanum || cs[j]! == '#') then break
        j := j + 1
      match semi with
      | some sj =>
        let body := String.ofList (cs.extract (i + 1) sj).toList
        let decoded : Option Char :=
          if body.startsWith "#x" || body.startsWith "#X" then
            (body.drop 2).toString.toList.foldl
              (fun acc c => acc.bind fun v => (hexVal c).map (v * 16 + ·)) (some 0)
              |>.map charOfCodepoint
          else if body.startsWith "#" then
            (body.drop 1).toString.toList.foldl
              (fun acc c => if c.isDigit then acc.map (· * 10 + (c.toNat - '0'.toNat)) else none)
              (some 0)
              |>.map charOfCodepoint
          else
            (namedEntities.find? (·.1 == body)).map (·.2)
        match decoded with
        | some ch =>
          out := out.push ch
          i := sj + 1
        | none =>
          out := out.push '&'
          i := i + 1
      | none =>
        out := out.push '&'
        i := i + 1
    else
      out := out.push cs[i]!
      i := i + 1
  return String.ofList out.toList

/-! ## Parser -/

private def voidTags : Array String := #[
  "area", "base", "br", "col", "embed", "hr", "img", "input",
  "link", "meta", "param", "source", "track", "wbr"
]

private def rawTextTags : Array String := #["script", "style"]
private def rcdataTags : Array String := #["title", "textarea"]

/-- 會關閉 `p` 的區塊起始標籤。 -/
private def pClosers : Array String := #[
  "address", "article", "aside", "blockquote", "details", "div", "dl",
  "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3",
  "h4", "h5", "h6", "header", "hgroup", "hr", "main", "menu", "nav",
  "ol", "p", "pre", "section", "table", "ul"
]

/-- 開啟 `newTag` 前應自動關閉的已開啟標籤集合。 -/
private def autoCloseFor (newTag : String) : Array String :=
  let base : Array String :=
    match newTag with
    | "li" => #["li"]
    | "dt" | "dd" => #["dt", "dd"]
    | "tr" => #["tr"]
    | "td" | "th" => #["td", "th"]
    | "option" => #["option"]
    | "optgroup" => #["option", "optgroup"]
    | "thead" | "tbody" | "tfoot" => #["thead", "tbody", "tfoot"]
    | "body" => #["head"]
    | "button" => #["button"]
    | _ => #[]
  if pClosers.contains newTag then base.push "p" else base

/-- 解析中的開啟元素 frame。 -/
private structure Frame where
  tag : String
  attrs : Array (String × String)
  children : Array Node
deriving Inhabited

private def isNameStart (c : Char) : Bool := c.isAlpha
private def isNameChar (c : Char) : Bool :=
  c.isAlphanum || c == '-' || c == '_' || c == ':' || c == '.'

/-- 解析 HTML 字串為 DOM，根節點標籤為 `#document`。永不失敗。 -/
def parse (input : String) : Node := Id.run do
  let cs := input.toList.toArray
  let n := cs.size
  let mut stack : Array Frame := #[⟨"#document", #[], #[]⟩]
  let mut textBuf : Array Char := #[]
  let mut i : Nat := 0

  -- 把 frame 完成成 Node 並掛到父層
  let closeTop (stack : Array Frame) : Array Frame := Id.run do
    if stack.size ≤ 1 then return stack
    let f := stack[stack.size - 1]!
    let node := Node.element f.tag f.attrs f.children
    let mut st := stack.pop
    let parent := st[st.size - 1]!
    st := st.set! (st.size - 1) { parent with children := parent.children.push node }
    return st

  -- 彈出到（包含）最近的 tag 為止；找不到則不動
  let popThrough (stack : Array Frame) (tag : String) : Array Frame := Id.run do
    let mut idx : Option Nat := none
    let mut k := stack.size
    while k > 1 do
      k := k - 1
      if stack[k]!.tag == tag then idx := some k; break
    match idx with
    | none => return stack
    | some kk =>
      let mut st := stack
      while st.size > kk do st := closeTop st
      return st

  let flushText (stack : Array Frame) (buf : Array Char) : Array Frame :=
    if buf.isEmpty then stack
    else
      let s := decodeEntities (String.ofList buf.toList)
      if s.isEmpty then stack
      else
        let top := stack[stack.size - 1]!
        -- 與前一個文字節點合併
        match top.children[top.children.size - 1]? with
        | some (Node.text prev) =>
          let merged := top.children.set! (top.children.size - 1) (.text (prev ++ s))
          stack.set! (stack.size - 1) { top with children := merged }
        | _ =>
          stack.set! (stack.size - 1)
            { top with children := top.children.push (.text s) }

  while i < n do
    if cs[i]! == '<' && i + 1 < n then
      let c1 := cs[i + 1]!
      if c1 == '!' && i + 3 < n && cs[i + 2]! == '-' && cs[i + 3]! == '-' then
        -- 註解 <!-- ... -->
        stack := flushText stack textBuf; textBuf := #[]
        i := i + 4
        while i + 2 < n && !(cs[i]! == '-' && cs[i + 1]! == '-' && cs[i + 2]! == '>') do
          i := i + 1
        i := min n (i + 3)
      else if c1 == '!' || c1 == '?' then
        -- doctype / 處理指令：跳到 >
        stack := flushText stack textBuf; textBuf := #[]
        while i < n && cs[i]! != '>' do i := i + 1
        i := min n (i + 1)
      else if c1 == '/' then
        -- 關閉標籤
        stack := flushText stack textBuf; textBuf := #[]
        i := i + 2
        let start := i
        while i < n && isNameChar cs[i]! do i := i + 1
        let tag := (String.ofList (cs.extract start i).toList).toLower
        while i < n && cs[i]! != '>' do i := i + 1
        i := min n (i + 1)
        if !tag.isEmpty && !voidTags.contains tag then
          stack := popThrough stack tag
      else if isNameStart c1 then
        -- 開啟標籤
        stack := flushText stack textBuf; textBuf := #[]
        i := i + 1
        let start := i
        while i < n && isNameChar cs[i]! do i := i + 1
        let tag := (String.ofList (cs.extract start i).toList).toLower
        -- 屬性
        let mut attrs : Array (String × String) := #[]
        let mut selfClosing := false
        let mut done := false
        while !done && i < n do
          while i < n && cs[i]!.isWhitespace do i := i + 1
          if i ≥ n then done := true
          else if cs[i]! == '>' then i := i + 1; done := true
          else if cs[i]! == '/' && i + 1 < n && cs[i + 1]! == '>' then
            i := i + 2; selfClosing := true; done := true
          else if cs[i]! == '/' then i := i + 1  -- 雜散斜線忽略
          else
            let astart := i
            while i < n && !cs[i]!.isWhitespace && cs[i]! != '=' && cs[i]! != '>' && cs[i]! != '/' do
              i := i + 1
            let aname := (String.ofList (cs.extract astart i).toList).toLower
            while i < n && cs[i]!.isWhitespace do i := i + 1
            let mut avalue := ""
            if i < n && cs[i]! == '=' then
              i := i + 1
              while i < n && cs[i]!.isWhitespace do i := i + 1
              if i < n && (cs[i]! == '"' || cs[i]! == '\'') then
                let q := cs[i]!
                i := i + 1
                let vstart := i
                while i < n && cs[i]! != q do i := i + 1
                avalue := String.ofList (cs.extract vstart i).toList
                if i < n then i := i + 1
              else
                let vstart := i
                while i < n && !cs[i]!.isWhitespace && cs[i]! != '>' do
                  -- 無引號值以 /> 結尾時，斜線屬自閉合標記
                  if cs[i]! == '/' && i + 1 < n && cs[i + 1]! == '>' then break
                  i := i + 1
                avalue := String.ofList (cs.extract vstart i).toList
            if !aname.isEmpty && !(attrs.any (·.1 == aname)) then
              attrs := attrs.push (aname, decodeEntities avalue)
        -- 自動關閉
        for t in autoCloseFor tag do
          stack := popThrough stack t
        if voidTags.contains tag || selfClosing then
          let top := stack[stack.size - 1]!
          stack := stack.set! (stack.size - 1)
            { top with children := top.children.push (.element tag attrs #[]) }
        else if rawTextTags.contains tag || rcdataTags.contains tag then
          -- raw text / RCDATA：掃到對應關閉標籤
          let closePat := ("</" ++ tag).toList.toArray
          let contentStart := i
          let mut j := i
          let mut found : Option Nat := none
          while j + closePat.size ≤ n && found.isNone do
            let mut ok := true
            for k in [0:closePat.size] do
              if cs[j + k]!.toLower != closePat[k]! then ok := false; break
            -- 關閉標籤名後須為空白、/、> 或 EOF，避免 </scriptx> 誤判
            if ok then
              let after := j + closePat.size
              if after ≥ n || cs[after]!.isWhitespace || cs[after]! == '>' || cs[after]! == '/' then
                found := some j
            if found.isNone then j := j + 1
          let contentEnd := found.getD n
          let mut raw := String.ofList (cs.extract contentStart contentEnd).toList
          if rcdataTags.contains tag then raw := decodeEntities raw
          let kids : Array Node := if raw.isEmpty then #[] else #[.text raw]
          let top := stack[stack.size - 1]!
          stack := stack.set! (stack.size - 1)
            { top with children := top.children.push (.element tag attrs kids) }
          match found with
          | some fj =>
            i := fj
            while i < n && cs[i]! != '>' do i := i + 1
            i := min n (i + 1)
          | none => i := n
        else
          stack := stack.push ⟨tag, attrs, #[]⟩
      else
        textBuf := textBuf.push '<'
        i := i + 1
    else
      textBuf := textBuf.push cs[i]!
      i := i + 1

  stack := flushText stack textBuf
  while stack.size > 1 do stack := closeTop stack
  let root := stack[0]!
  return Node.element root.tag root.attrs root.children

/-! ## CSS selector -/

/-- 複合 selector：`tag.class#id[attr=value]`。`tag = none` 表示 `*` 或未指定。 -/
structure Compound where
  tag : Option String := none
  id : Option String := none
  classes : Array String := #[]
  attrs : Array (String × Option String) := #[]
deriving Inhabited

/-- combinator：後代或子代。 -/
inductive Combinator where
  | descendant
  | child
deriving BEq, Inhabited

/-- 一組 selector：由左至右的 (combinator, compound) 序列。
    第一個 compound 的 combinator 無意義（相對 root）。 -/
abbrev ComplexSelector := Array (Combinator × Compound)

private def isIdentChar (c : Char) : Bool :=
  c.isAlphanum || c == '-' || c == '_' || c.toNat ≥ 128

/-- 解析 selector 字串；錯誤回訊息。 -/
def parseSelector (sel : String) : Except String (Array ComplexSelector) := Id.run do
  let cs := sel.toList.toArray
  let n := cs.size
  let mut i : Nat := 0
  let mut groups : Array ComplexSelector := #[]
  let mut current : ComplexSelector := #[]
  let mut pendingComb : Combinator := .descendant
  let mut needCompound := true  -- 下一個 token 必須是 compound

  let skipWs (i : Nat) : Nat := Id.run do
    let mut i := i
    while i < n && cs[i]!.isWhitespace do i := i + 1
    return i

  -- 讀識別字，回傳 (字串, 新位置)；空字串表示失敗
  let readIdent (i : Nat) : String × Nat := Id.run do
    let start := i
    let mut i := i
    while i < n && isIdentChar cs[i]! do i := i + 1
    return (String.ofList (cs.extract start i).toList, i)

  while true do
    let beforeWs := i
    i := skipWs i
    let hadWs := i > beforeWs
    if i ≥ n then break
    let c := cs[i]!
    if c == ',' then
      if needCompound then return .error s!"selector 語法錯誤：',' 前缺少 selector（位置 {i}）"
      groups := groups.push current
      current := #[]
      pendingComb := .descendant
      needCompound := true
      i := i + 1
    else if c == '>' then
      if needCompound then return .error s!"selector 語法錯誤：'>' 前缺少 selector（位置 {i}）"
      pendingComb := .child
      needCompound := true
      i := i + 1
    else
      -- compound
      if !needCompound then
        if hadWs then pendingComb := .descendant
        else return .error s!"selector 語法錯誤：位置 {i} 附近缺少 combinator"
      let mut comp : Compound := {}
      let mut anyPart := false
      if c == '*' then
        i := i + 1
        anyPart := true
      else if isIdentChar c && !c.isDigit then
        let (name, ni) := readIdent i
        comp := { comp with tag := some name.toLower }
        i := ni
        anyPart := true
      let mut compoundDone := false
      while !compoundDone && i < n do
        let c := cs[i]!
        if c == '.' then
          let (name, ni) := readIdent (i + 1)
          if name.isEmpty then return .error s!"selector 語法錯誤：'.' 後缺少 class 名（位置 {i}）"
          comp := { comp with classes := comp.classes.push name }
          i := ni
          anyPart := true
        else if c == '#' then
          let (name, ni) := readIdent (i + 1)
          if name.isEmpty then return .error s!"selector 語法錯誤：'#' 後缺少 id 名（位置 {i}）"
          comp := { comp with id := some name }
          i := ni
          anyPart := true
        else if c == '[' then
          i := skipWs (i + 1)
          let (name, ni) := readIdent i
          if name.isEmpty then return .error s!"selector 語法錯誤：'[' 後缺少屬性名（位置 {i}）"
          i := skipWs ni
          if i < n && cs[i]! == ']' then
            comp := { comp with attrs := comp.attrs.push (name.toLower, none) }
            i := i + 1
          else if i < n && cs[i]! == '=' then
            i := skipWs (i + 1)
            let mut value := ""
            if i < n && (cs[i]! == '"' || cs[i]! == '\'') then
              let q := cs[i]!
              i := i + 1
              let vstart := i
              while i < n && cs[i]! != q do i := i + 1
              if i ≥ n then return .error "selector 語法錯誤：屬性值引號未關閉"
              value := String.ofList (cs.extract vstart i).toList
              i := i + 1
            else
              let (v, ni) := readIdent i
              if v.isEmpty then return .error s!"selector 語法錯誤：'=' 後缺少屬性值（位置 {i}）"
              value := v
              i := ni
            i := skipWs i
            if i ≥ n || cs[i]! != ']' then
              return .error s!"selector 語法錯誤：屬性 selector 缺少 ']'（位置 {i}）"
            i := i + 1
            comp := { comp with attrs := comp.attrs.push (name.toLower, some value) }
          else
            return .error s!"selector 語法錯誤：屬性 selector 格式錯誤（位置 {i}）"
          anyPart := true
        else
          compoundDone := true
      if !anyPart then
        return .error s!"selector 語法錯誤：無法解析的字元 '{c}'（位置 {i}）"
      current := current.push (pendingComb, comp)
      pendingComb := .descendant
      needCompound := false
  if needCompound then
    return .error "selector 語法錯誤：selector 不完整或為空"
  groups := groups.push current
  return .ok groups

private def matchesCompound (n : Node) (comp : Compound) : Bool :=
  match n with
  | .text _ => false
  | .element tag _ _ =>
    let tagOk := match comp.tag with
      | none => true
      | some t => tag == t
    let idOk := match comp.id with
      | none => true
      | some id => n.attr "id" == some id
    let classOk := comp.classes.all fun cls =>
      match n.attr "class" with
      | some v => (Node.splitWords v).contains cls
      | none => false
    let attrOk := comp.attrs.all fun (name, value) =>
      match value with
      | none => (n.attr name).isSome
      | some v => n.attr name == some v
    tagOk && idOk && classOk && attrOk

/-- 節點（連同祖先鏈，近到遠）是否符合一組 complex selector。 -/
private partial def matchesComplex (n : Node) (ancestors : List Node)
    (sel : ComplexSelector) : Bool :=
  -- 從最右 compound 往左配
  let rec go (idx : Nat) (node : Node) (ancs : List Node) : Bool :=
    if !matchesCompound node sel[idx]!.2 then false
    else if idx == 0 then true
    else
      match sel[idx]!.1 with
      | .child =>
        match ancs with
        | [] => false
        | parent :: rest => go (idx - 1) parent rest
      | .descendant =>
        -- 任一祖先符合前段即可
        let rec tryAncs : List Node → Bool
          | [] => false
          | a :: rest => go (idx - 1) a rest || tryAncs rest
        tryAncs ancs
  sel.size > 0 && go (sel.size - 1) n ancestors

private partial def selectWalk (groups : Array ComplexSelector)
    (n : Node) (ancs : List Node) (acc : Array Node) : Array Node :=
  let acc := if groups.any (matchesComplex n ancs) then acc.push n else acc
  n.children.foldl (fun a c => selectWalk groups c (n :: ancs) a) acc

namespace Node

/-- CSS selector 查詢：回傳文件順序、不重複的符合節點（含 root 本身若符合）。
    selector 語法錯誤回 `Except.error`。 -/
def select (root : Node) (selector : String) : Except String (Array Node) := do
  let groups ← parseSelector selector
  return selectWalk groups root [] #[]

/-- CSS selector 查詢第一個符合節點。 -/
def selectFirst (root : Node) (selector : String) : Except String (Option Node) := do
  let results ← root.select selector
  return results[0]?

end Node

end Html
end Web
