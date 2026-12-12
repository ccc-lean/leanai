/-! # Lib.Regex — 正規表示式（Python `re` 式，純 Lean 引擎）

對應 Python 標準函式庫 `re` 的日常子集。引擎是回溯（backtracking）VM：
pattern 先編譯成指令陣列，再以明確的回溯堆疊執行，零相依（R3 決策）。

支援語法：
- 字面字元、`.`、字元類別 `[...]`（範圍、否定、類別內 `\d` 等）
- 跳脫 `\d \D \w \W \s \S \b \B \A \Z \n \r \t \f \v \a \xhh \uhhhh`、
  跳脫標點、反向參照 `\1`..`\9` 與 `(?P=name)`
- 錨點 `^ $`、量詞 `* + ? {n} {n,} {n,m}`（貪婪與懶惰 `*? +? ??`）
- 交替 `|`、擷取群組 `(...)`、非擷取 `(?:...)`、具名群組 `(?P<name>...)`
- 旗標：API 的 `Flags`（ignoreCase / multiline / dotAll），
  以及 inline `(?i)`、`(?ims:...)`、`(?i-m:...)` 作用域旗標

語意決定（與 Python 的差異都寫在這裡）：
- 位置一律是 **Char（code point）索引**，同 Python `str` 索引。
- `\w`、`\d`、`\s` 都是 ASCII 定義（Lean core 的 `Char.isAlphanum` 等
  只認 ASCII）：`\w` = `[A-Za-z0-9_]`、`\d` = `[0-9]`、
  `\s` = `[ \t\n\r\f\v]`。Python 預設是 Unicode 語意，這是已知差異。
- ignoreCase 用簡單大小寫折疊（`Char.toLower` 比較），不做完整 casefold
  （如 `ß` 不等於 `ss`，Kelvin sign `K` 不等於 `k`）。
- 左most 優先（leftmost-first）同 Python；空匹配在 findIter/sub/split
  的處理同 Python 3.7+（空匹配後前進一字元，且允許緊接在前一匹配之後）。
- 回溯有步數上限（`stepLimit`，預設 1,000,000 步/次搜尋）：
  災難性回溯的 pattern 會在上限耗盡時回報「無匹配」，而不是無限執行。
  這是與 Python 的行為差異：Python 會跑很久，這裡直接放棄。
- 不支援：lookahead/lookbehind `(?=...)`、possessive 量詞 `*+`、
  條件式 `(?(1)...)`、註解 `(?#...)`、`\G`、POSIX 類別 `[:alpha:]`。
  遇到會回 `Except.error`（編譯期），不會默默誤判。
- `findAll` 仿 Python：0 個群組回整體匹配、1 個群組回該群組
  （未參與時空字串）；2 個以上群組請用 `findIter` 或 `findAllGroups`。
- `split` 回 `Array (Option String)`：擷取群組未參與時是 `none`，同 Python 的 `None`。 -/

namespace Lib.Regex

/-- 編譯旗標（Python 的 `re.IGNORECASE` / `re.MULTILINE` / `re.DOTALL`）。 -/
structure Flags where
  ignoreCase : Bool := false
  multiline : Bool := false
  dotAll : Bool := false
deriving BEq, Repr, Inhabited

/-! ## 字元類別 -/

/-- 字元類別的一個項目。 -/
inductive ClassItem where
  | range (lo hi : Char)
  | digit (neg : Bool)
  | word (neg : Bool)
  | space (neg : Bool)
deriving BEq, Repr, Inhabited

def isWordChar (c : Char) : Bool := c.isAlphanum || c == '_'
def isDigitChar (c : Char) : Bool := '0' ≤ c && c ≤ '9'
def isSpaceChar (c : Char) : Bool := c.isWhitespace

private def classItemMatches : ClassItem → Char → Bool
  | .range lo hi, c => lo ≤ c && c ≤ hi
  | .digit neg, c => isDigitChar c != neg
  | .word neg, c => isWordChar c != neg
  | .space neg, c => isSpaceChar c != neg

/-- 字元是否屬於類別；ignoreCase 時同時檢查大小寫變體。 -/
def classMatches (neg : Bool) (items : Array ClassItem) (icase : Bool) (c : Char) : Bool :=
  let hit := items.any fun it =>
    classItemMatches it c ||
    (icase && (classItemMatches it c.toLower || classItemMatches it c.toUpper))
  hit != neg

private def charEq (icase : Bool) (a b : Char) : Bool :=
  if icase then a.toLower == b.toLower else a == b

/-! ## AST（解析後、編譯前；量詞已展開成 star/quest） -/

private inductive Node where
  | empty
  | char (c : Char) (icase : Bool)
  | anyChar (dotAll : Bool)
  | cls (neg : Bool) (items : Array ClassItem) (icase : Bool)
  | bol (multiline : Bool)
  | eol (multiline : Bool)
  | startText
  | endText
  | wordBoundary (neg : Bool)
  | seq (nodes : Array Node)
  | alt (nodes : Array Node)
  | group (idx : Option Nat) (body : Node)
  | star (body : Node) (greedy : Bool) (markId : Nat)
  | quest (body : Node) (greedy : Bool)
  | backref (idx : Nat) (icase : Bool)
deriving Inhabited

/-! ## 解析器（fuel 界定遞迴，保證終止） -/

private structure PState where
  chars : Array Char
  pos : Nat
  ngroups : Nat
  names : Array (String × Nat)
  flags : Flags

private abbrev PResult := Except String (Node × PState)

private def peek (st : PState) : Option Char := st.chars[st.pos]?
private def peekAt (st : PState) (k : Nat) : Option Char := st.chars[st.pos + k]?
private def advance (st : PState) (k : Nat := 1) : PState := { st with pos := st.pos + k }

private def isAsciiPunct (c : Char) : Bool :=
  "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".toList.contains c

/-- 跳脫序列的分類結果。 -/
private inductive Escape where
  | node (n : Node)
  | classItems (items : Array ClassItem)  -- \d \w \s 等（類別內外共用）
  | literal (c : Char)
  | boundary (neg : Bool)
  | backref (idx : Nat)

private def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

/-- 解析 `\` 之後的跳脫（st.pos 指向反斜線的下一個字元）。 -/
private def parseEscape (st : PState) (inClass : Bool) : Except String (Escape × PState) := do
  let some c := peek st | throw "bad escape (end of pattern)"
  let st := advance st
  match c with
  | 'd' => return (.classItems #[.digit false], st)
  | 'D' => return (.classItems #[.digit true], st)
  | 'w' => return (.classItems #[.word false], st)
  | 'W' => return (.classItems #[.word true], st)
  | 's' => return (.classItems #[.space false], st)
  | 'S' => return (.classItems #[.space true], st)
  | 'b' =>
    if inClass then return (.literal '\x08', st)  -- 類別內的 \b 是退格（同 Python）
    else return (.boundary false, st)
  | 'B' =>
    if inClass then throw "bad escape \\B"
    else return (.boundary true, st)
  | 'A' =>
    if inClass then throw "bad escape \\A" else return (.node .startText, st)
  | 'Z' =>
    if inClass then throw "bad escape \\Z" else return (.node .endText, st)
  | 'n' => return (.literal '\n', st)
  | 'r' => return (.literal '\r', st)
  | 't' => return (.literal '\t', st)
  | 'f' => return (.literal '\x0c', st)
  | 'v' => return (.literal '\x0b', st)
  | 'a' => return (.literal '\x07', st)
  | 'x' | 'u' =>
    let n := if c == 'x' then 2 else 4
    let mut val := 0
    let mut st := st
    for _ in [0:n] do
      let some h := peek st | throw s!"incomplete escape \\{c}"
      let some v := hexVal h | throw s!"bad escape \\{c}"
      val := val * 16 + v
      st := advance st
    return (.literal (Char.ofNat val), st)
  | _ =>
    if '1' ≤ c && c ≤ '9' then
      if inClass then throw s!"bad escape \\{c}"
      else return (.backref (c.toNat - '0'.toNat), st)
    else if c == '0' then
      return (.literal '\x00', st)
    else if isAsciiPunct c then
      return (.literal c, st)
    else
      throw s!"bad escape \\{c}"

/-- 解析字元類別 `[...]`（st.pos 指向 `[`）。 -/
private def parseClass (st0 : PState) : Except String (Node × PState) := do
  let mut st := advance st0  -- 吃掉 [
  let mut neg := false
  if peek st == some '^' then
    neg := true
    st := advance st
  let mut items : Array ClassItem := #[]
  let mut first := true
  -- 讀一個「單字元或類別項目」；回傳 Left 字元（可能是範圍起點）或 Right 項目組
  let readOne : PState → Except String (Sum Char (Array ClassItem) × PState) := fun st => do
    let some c := peek st | throw "unterminated character set"
    if c == '\\' then
      let (esc, st') ← parseEscape (advance st) true
      match esc with
      | .literal ch => return (.inl ch, st')
      | .classItems its => return (.inr its, st')
      | _ => throw "bad escape in character set"
    else
      return (.inl c, advance st)
  while true do
    let some c := peek st | throw "unterminated character set"
    if c == ']' && !first then
      st := advance st
      break
    first := false
    let (one, st') ← readOne st
    st := st'
    match one with
    | .inr its => items := items ++ its
    | .inl lo =>
      -- 範圍？ '-' 之後不是 ']' 才算範圍
      if peek st == some '-' && peekAt st 1 != some ']' && (peekAt st 1).isSome then
        st := advance st  -- 吃掉 -
        let (two, st'') ← readOne st
        st := st''
        match two with
        | .inl hi =>
          if hi < lo then throw s!"bad character range {lo}-{hi}"
          items := items.push (.range lo hi)
        | .inr _ => throw "bad character range (class escape as range end)"
      else
        items := items.push (.range lo lo)
  return (.cls neg items st0.flags.ignoreCase, st)

/-- 解析 `{n}` / `{n,}` / `{n,m}`；格式不合回 none（當字面 `{`，同 Python）。 -/
private def parseBraceQuant (st : PState) : Option (Nat × Option Nat × PState) := do
  -- st.pos 指向 '{'
  let mut i := st.pos + 1
  let mut nStr := ""
  while (st.chars[i]?.map isDigitChar).getD false do
    nStr := nStr.push st.chars[i]!
    i := i + 1
  if nStr.isEmpty then none
  else
    let n := nStr.toNat!
    match st.chars[i]? with
    | some '}' => some (n, some n, { st with pos := i + 1 })
    | some ',' =>
      i := i + 1
      let mut mStr := ""
      while (st.chars[i]?.map isDigitChar).getD false do
        mStr := mStr.push st.chars[i]!
        i := i + 1
      if st.chars[i]? == some '}' then
        if mStr.isEmpty then some (n, none, { st with pos := i + 1 })
        else some (n, some mStr.toNat!, { st with pos := i + 1 })
      else none
    | _ => none

/-- 把量詞展開：min 份必備 + （上限）份可選，或 star 收尾。 -/
private def expandRepeat (body : Node) (mn : Nat) (mx : Option Nat) (greedy : Bool)
    (markId : Nat) : Node :=
  let required : Array Node := Array.replicate mn body
  let tail : Array Node := match mx with
    | none => #[.star body greedy markId]
    | some m =>
      -- (m - mn) 份巢狀可選：quest (body quest (body ...)) 才能正確回溯
      let rec nest : Nat → Node
        | 0 => .empty
        | k + 1 => .quest (.seq #[body, nest k]) greedy
      #[nest (m - mn)]
  .seq (required ++ tail)

/-- 解析旗標字母串（i/m/s，可含 `-` 切換關閉）。 -/
private def applyFlagChars (flags : Flags) (chars : List Char) : Except String Flags := do
  let mut f := flags
  let mut on := true
  for c in chars do
    match c with
    | 'i' => f := { f with ignoreCase := on }
    | 'm' => f := { f with multiline := on }
    | 's' => f := { f with dotAll := on }
    | '-' => on := false
    | _ => throw s!"bad inline flag '{c}'"
  return f

mutual

private def parseAlt : Nat → PState → PResult
  | 0, _ => throw "pattern too complex"
  | fuel + 1, st => do
    let (first, st) ← parseConcat fuel st
    if peek st == some '|' then
      let (rest, st) ← parseAlt fuel (advance st)
      match rest with
      | .alt ns => return (.alt (#[first] ++ ns), st)
      | _ => return (.alt #[first, rest], st)
    else
      return (first, st)

private def parseConcat : Nat → PState → PResult
  | 0, _ => throw "pattern too complex"
  | fuel + 1, st => do
    match peek st with
    | none | some ')' | some '|' => return (.empty, st)
    | _ =>
      let (node, st) ← parseRepeat fuel st
      let (rest, st) ← parseConcat fuel st
      match rest with
      | .empty => return (node, st)
      | .seq ns => return (.seq (#[node] ++ ns), st)
      | _ => return (.seq #[node, rest], st)

private def parseRepeat : Nat → PState → PResult
  | 0, _ => throw "pattern too complex"
  | fuel + 1, st => do
    -- inline 全域旗標 (?i) 會回傳 empty 節點並更新 st.flags；不吃量詞
    let (atom, st, quantifiable) ← parseAtom fuel st
    if !quantifiable then return (atom, st)
    let some c := peek st | return (atom, st)
    let (mn, mx, st) ← match c with
      | '*' => pure (0, none, advance st)
      | '+' => pure (1, none, advance st)
      | '?' => pure (0, some 1, advance st)
      | '{' =>
        match parseBraceQuant st with
        | some (n, m, st') =>
          if m.isSome && m.get! < n then throw "min repeat greater than max repeat"
          else pure (n, m, st')
        | none => return (atom, st)
      | _ => return (atom, st)
    -- 懶惰後綴 ?（possessive + 不支援）
    let (greedy, st) ← match peek st with
      | some '?' => pure (false, advance st)
      | some '+' => throw "possessive quantifiers not supported"
      | _ => pure (true, st)
    -- 雙重量詞是錯誤（同 Python 的 "multiple repeat"）
    match peek st with
    | some '*' | some '+' | some '?' => throw "multiple repeat"
    | some '{' =>
      if (parseBraceQuant st).isSome then throw "multiple repeat"
    | _ => pure ()
    -- markId 用目前位置保證唯一（每個量詞位置不同）
    return (expandRepeat atom mn mx greedy st.pos, st)

/-- 回傳（節點, 新狀態, 是否可加量詞）。 -/
private def parseAtom : Nat → PState → Except String (Node × PState × Bool)
  | 0, _ => throw "pattern too complex"
  | fuel + 1, st => do
    let some c := peek st | throw "unexpected end of pattern"
    match c with
    | '(' =>
      if peekAt st 1 == some '?' then
        -- (?...) 特殊群組
        match peekAt st 2 with
        | some ':' =>
          let (body, st) ← parseAlt fuel (advance st 3)
          let st ← expectClose st
          return (.group none body, st, true)
        | some 'P' =>
          if peekAt st 3 == some '<' then
            -- (?P<name>...)
            let mut i := st.pos + 4
            let mut name := ""
            while (st.chars[i]?).isSome && st.chars[i]? != some '>' do
              name := name.push st.chars[i]!
              i := i + 1
            if st.chars[i]? != some '>' || name.isEmpty then
              throw "bad named group"
            if st.names.any (·.1 == name) then
              throw s!"redefinition of group name '{name}'"
            let idx := st.ngroups + 1
            let st := { st with pos := i + 1, ngroups := idx,
                                names := st.names.push (name, idx) }
            let (body, st) ← parseAlt fuel st
            let st ← expectClose st
            return (.group (some idx) body, st, true)
          else if peekAt st 3 == some '=' then
            -- (?P=name)
            let mut i := st.pos + 4
            let mut name := ""
            while (st.chars[i]?).isSome && st.chars[i]? != some ')' do
              name := name.push st.chars[i]!
              i := i + 1
            if st.chars[i]? != some ')' then throw "bad named backreference"
            match st.names.find? (·.1 == name) with
            | some (_, idx) =>
              return (.backref idx st.flags.ignoreCase, { st with pos := i + 1 }, true)
            | none => throw s!"unknown group name '{name}'"
          else throw "unknown extension (?P"
        | some '=' | some '!' => throw "lookahead not supported"
        | some '<' => throw "lookbehind / named group (?<name>) not supported; use (?P<name>)"
        | some '#' => throw "comments (?#...) not supported"
        | _ =>
          -- (?ims) 或 (?ims:...) 或 (?ims-ims:...)
          let mut i := st.pos + 2
          let mut flagChars : List Char := []
          while (st.chars[i]?).isSome && st.chars[i]? != some ')' && st.chars[i]? != some ':' do
            flagChars := flagChars ++ [st.chars[i]!]
            i := i + 1
          let newFlags ← applyFlagChars st.flags flagChars
          match st.chars[i]? with
          | some ')' =>
            -- 全域旗標：套用到後續（同 Python 允許在開頭；這裡任何位置都套用到
            -- 目前群組的剩餘部分，解析器以 flags 狀態自然達成）
            return (.empty, { st with pos := i + 1, flags := newFlags }, false)
          | some ':' =>
            let saved := st.flags
            let (body, st) ← parseAlt fuel { st with pos := i + 1, flags := newFlags }
            let st ← expectClose st
            return (.group none body, { st with flags := saved }, true)
          | _ => throw "bad inline flags"
      else
        let idx := st.ngroups + 1
        let saved := st.flags
        let (body, st) ← parseAlt fuel { advance st with ngroups := idx }
        let st ← expectClose st
        return (.group (some idx) body, { st with flags := saved }, true)
    | '[' =>
      let (node, st) ← parseClass st
      return (node, st, true)
    | '.' => return (.anyChar st.flags.dotAll, advance st, true)
    | '^' => return (.bol st.flags.multiline, advance st, true)
    | '$' => return (.eol st.flags.multiline, advance st, true)
    | '*' | '+' | '?' => throw "nothing to repeat"
    | '\\' =>
      let (esc, st) ← parseEscape (advance st) false
      match esc with
      | .node n => return (n, st, true)
      | .literal ch => return (.char ch st.flags.ignoreCase, st, true)
      | .boundary neg => return (.wordBoundary neg, st, true)
      | .backref idx =>
        if idx > st.ngroups then throw s!"invalid group reference {idx}"
        return (.backref idx st.flags.ignoreCase, st, true)
      | .classItems its =>
        -- \d 等：單一項目時保留 neg 語意；\D 這類否定項目直接用
        return (.cls false its st.flags.ignoreCase, st, true)
    | _ => return (.char c st.flags.ignoreCase, advance st, true)

private def expectClose (st : PState) : Except String PState :=
  if peek st == some ')' then return advance st
  else throw "missing ), unterminated subpattern"

end

/-! ## 編譯成 VM 指令 -/

private inductive Inst where
  | char (c : Char) (icase : Bool)
  | anyChar (dotAll : Bool)
  | cls (neg : Bool) (items : Array ClassItem) (icase : Bool)
  | bol (multiline : Bool)
  | eol (multiline : Bool)
  | startText
  | endText
  | wordBoundary (neg : Bool)
  | save (slot : Nat)
  | split (a b : Nat)        -- 先試 a，b 壓入回溯堆疊
  | jmp (x : Nat)
  | mark (id : Nat)          -- 記錄目前位置（star 空迴圈防護）
  | checkMark (id : Nat) (target : Nat)  -- 位置沒前進就跳到 target（保留擷取）
  | backref (idx : Nat) (icase : Bool)
  | match
deriving Inhabited

/-- 把節點編譯成指令；`base` 是這段指令在程式中的起始位置（跳躍目標用絕對位置）。 -/
private partial def emit (base : Nat) : Node → Array Inst
  | .empty => #[]
  | .char c ic => #[.char c ic]
  | .anyChar da => #[.anyChar da]
  | .cls neg items ic => #[.cls neg items ic]
  | .bol m => #[.bol m]
  | .eol m => #[.eol m]
  | .startText => #[.startText]
  | .endText => #[.endText]
  | .wordBoundary neg => #[.wordBoundary neg]
  | .backref idx ic => #[.backref idx ic]
  | .seq ns =>
    ns.foldl (fun acc n => acc ++ emit (base + acc.size) n) #[]
  | .alt ns =>
    -- a|b|c → split a, next; a; jmp end; next: split b, next2; b; jmp end; c
    let rec go (base : Nat) : List Node → Array Inst
      | [] => #[]
      | [n] => emit base n
      | n :: rest =>
        let body := emit (base + 1) n
        let restCode := go (base + 1 + body.size + 1) rest
        let endPos := base + 1 + body.size + 1 + restCode.size
        #[.split (base + 1) (base + 1 + body.size + 1)] ++ body ++
          #[.jmp endPos] ++ restCode
    go base ns.toList
  | .group none body => emit base body
  | .group (some idx) body =>
    #[.save (2 * idx)] ++ emit (base + 1) body ++ #[.save (2 * idx + 1)]
  | .quest body greedy =>
    let bodyCode := emit (base + 1) body
    let endPos := base + 1 + bodyCode.size
    let splitInst := if greedy then .split (base + 1) endPos else .split endPos (base + 1)
    #[splitInst] ++ bodyCode
  | .star body greedy markId =>
    -- L: split; mark; body; checkMark→End; jmp L; End:
    let bodyCode := emit (base + 2) body
    let endPos := base + 2 + bodyCode.size + 2
    let splitInst := if greedy then .split (base + 1) endPos else .split endPos (base + 1)
    #[splitInst, .mark markId] ++ bodyCode ++ #[.checkMark markId endPos, .jmp base]

/-! ## VM（回溯執行，fuel = 步數上限） -/

private abbrev Caps := Array (Option Nat)
private abbrev Marks := Array (Option Nat)
private abbrev VMState := Nat × Nat × Caps × Marks  -- pc, pos, caps, marks

private def wordAt (s : Array Char) (i : Int) : Bool :=
  if 0 ≤ i && i < s.size then isWordChar s[i.toNat]! else false

/-- 在 s 的 start 位置錨定執行；requireEnd 時匹配必須結束在該位置。
    回傳 (結束位置, 擷取槽)。fuel 耗盡回 none。 -/
private def runVM (prog : Array Inst) (s : Array Char) (start : Nat)
    (requireEnd : Option Nat) (ngroups : Nat) (fuel : Nat)
    (forbidEmptyAtStart : Bool := false) :
    Option (Nat × Caps) :=
  let initCaps : Caps := Array.replicate (2 * (ngroups + 1)) none
  let rec loop : Nat → Nat → Nat → Caps → Marks → List VMState → Option (Nat × Caps)
    | 0, _, _, _, _, _ => none
    | fuel + 1, pc, pos, caps, marks, stack =>
      -- 注意：必須是 thunk，否則 let 急切求值會讓每步都算完整回溯分支（指數爆炸）
      let backtrack : Unit → Option (Nat × Caps) := fun _ => match stack with
        | [] => none
        | (pc', pos', caps', marks') :: rest => loop fuel pc' pos' caps' marks' rest
      match prog[pc]? with
      | none => none
      | some inst =>
        match inst with
        | .match =>
          if forbidEmptyAtStart && pos == start then backtrack ()
          else match requireEnd with
            | some e => if pos == e then some (pos, caps) else backtrack ()
            | none => some (pos, caps)
        | .char c ic =>
          if pos < s.size && charEq ic s[pos]! c then
            loop fuel (pc + 1) (pos + 1) caps marks stack
          else backtrack ()
        | .anyChar dotAll =>
          if pos < s.size && (dotAll || s[pos]! != '\n') then
            loop fuel (pc + 1) (pos + 1) caps marks stack
          else backtrack ()
        | .cls neg items ic =>
          if pos < s.size && classMatches neg items ic s[pos]! then
            loop fuel (pc + 1) (pos + 1) caps marks stack
          else backtrack ()
        | .bol multiline =>
          if pos == 0 || (multiline && s[pos - 1]! == '\n') then
            loop fuel (pc + 1) pos caps marks stack
          else backtrack ()
        | .eol multiline =>
          -- Python $：字串尾、尾端 \n 之前；multiline 時每行尾
          let ok := pos == s.size ||
            (s[pos]! == '\n' && (multiline || pos + 1 == s.size))
          if ok then loop fuel (pc + 1) pos caps marks stack else backtrack ()
        | .startText =>
          if pos == 0 then loop fuel (pc + 1) pos caps marks stack else backtrack ()
        | .endText =>
          if pos == s.size then loop fuel (pc + 1) pos caps marks stack else backtrack ()
        | .wordBoundary neg =>
          let boundary := wordAt s (pos - 1 : Int) != wordAt s pos
          if boundary != neg then loop fuel (pc + 1) pos caps marks stack
          else backtrack ()
        | .save slot =>
          loop fuel (pc + 1) pos (caps.set! slot (some pos)) marks stack
        | .split a b =>
          loop fuel a pos caps marks ((b, pos, caps, marks) :: stack)
        | .jmp x => loop fuel x pos caps marks stack
        | .mark id =>
          let marks := if id < marks.size then marks.set! id (some pos)
                       else marks ++ Array.replicate (id + 1 - marks.size) none |>.set! id (some pos)
          loop fuel (pc + 1) pos caps marks stack
        | .checkMark id target =>
          if marks[id]? == some (some pos) then
            loop fuel target pos caps marks stack
          else loop fuel (pc + 1) pos caps marks stack
        | .backref idx ic =>
          match caps[2 * idx]?, caps[2 * idx + 1]? with
          | some (some a), some (some b) =>
            let len := b - a
            let ok := pos + len ≤ s.size &&
              (List.range len).all fun k => charEq ic s[pos + k]! s[a + k]!
            if ok then loop fuel (pc + 1) (pos + len) caps marks stack
            else backtrack ()
          | _, _ => backtrack ()
  loop fuel 0 start initCaps #[] []

/-! ## 公開 API -/

/-- 編譯好的正規表示式。 -/
structure Regex where
  source : String
  flags : Flags
  ngroups : Nat
  groupNames : Array (String × Nat)
  private prog : Array Inst
  /-- 每次搜尋的回溯步數上限；耗盡視為無匹配（防災難性回溯掛死）。 -/
  stepLimit : Nat := 1000000
deriving Inhabited

/-- 一次匹配的結果。位置皆為 Char 索引。 -/
structure Match where
  input : String
  private chars : Array Char
  /-- 整體匹配的起訖（Char 索引，訖為 exclusive）。 -/
  startPos : Nat
  endPos : Nat
  private caps : Caps
  ngroups : Nat
  groupNames : Array (String × Nat)

namespace Match

/-- 整體匹配的 (start, end)。 -/
def span (m : Match) : Nat × Nat := (m.startPos, m.endPos)

/-- 第 i 個群組的 (start, end)；0 是整體匹配；未參與回 none。 -/
def groupSpan (m : Match) (i : Nat := 0) : Option (Nat × Nat) :=
  if i == 0 then some (m.startPos, m.endPos)
  else match m.caps[2 * i]?, m.caps[2 * i + 1]? with
    | some (some a), some (some b) => some (a, b)
    | _, _ => none

/-- 第 i 個群組的文字；0 是整體匹配；未參與回 none。 -/
def group (m : Match) (i : Nat := 0) : Option String :=
  (m.groupSpan i).map fun (a, b) =>
    String.ofList (m.chars.extract a b).toList

/-- 具名群組的文字。 -/
def groupNamed (m : Match) (name : String) : Option String := do
  let (_, idx) ← m.groupNames.find? (·.1 == name)
  m.group idx

/-- 所有擷取群組（1..ngroups），未參與為 none。 -/
def groups (m : Match) : Array (Option String) :=
  (Array.range m.ngroups).map fun i => m.group (i + 1)

end Match

/-- 編譯 pattern；語法錯誤回 `Except.error`（訊息仿 Python）。 -/
def compile (pattern : String) (flags : Flags := {}) : Except String Regex := do
  let chars := pattern.toList.toArray
  let init : PState := { chars, pos := 0, ngroups := 0, names := #[], flags }
  let fuel := (chars.size + 2) * (chars.size + 2) * 4
  let (node, st) ← parseAlt fuel init
  if st.pos != chars.size then
    throw "unbalanced parenthesis"
  let prog := #[.save 0] ++ emit 1 node ++ #[.save 1, .match]
  return { source := pattern, flags, ngroups := st.ngroups,
           groupNames := st.names, prog }

private def mkMatch (re : Regex) (input : String) (chars : Array Char)
    (startPos endPos : Nat) (caps : Caps) : Match :=
  { input, chars, startPos, endPos, caps, ngroups := re.ngroups,
    groupNames := re.groupNames }

/-- 在 pos 位置錨定嘗試（不往後掃）。 -/
private def tryAt (re : Regex) (input : String) (chars : Array Char) (pos : Nat)
    (requireEnd : Option Nat := none) (forbidEmpty : Bool := false) : Option Match := do
  let (endPos, caps) ← runVM re.prog chars pos requireEnd re.ngroups re.stepLimit forbidEmpty
  return mkMatch re input chars pos endPos caps

/-- 搜尋第一個匹配（Python `re.search`）；pos 為起始 Char 索引。 -/
def Regex.search (re : Regex) (input : String) (pos : Nat := 0) : Option Match :=
  let chars := input.toList.toArray
  let rec go : Nat → Option Match
    | 0 => tryAt re input chars chars.size
    | k + 1 =>
      let start := chars.size - k
      if start < pos then go k
      else match tryAt re input chars start with
        | some m => some m
        | none => go k
  if pos > chars.size then none else go (chars.size - pos + 1)

/-- 只在 pos 位置錨定匹配（Python `re.match`）。 -/
def Regex.matchStart (re : Regex) (input : String) (pos : Nat := 0) : Option Match :=
  tryAt re input input.toList.toArray pos

/-- 整串完全匹配（Python `re.fullmatch`）。 -/
def Regex.fullMatch (re : Regex) (input : String) : Option Match :=
  let chars := input.toList.toArray
  tryAt re input chars 0 (some chars.size)

/-- 所有不重疊匹配（Python `finditer`）；空匹配處理同 Python 3.7+：
    空匹配之後，下一次搜尋從同位置開始但禁止再接受該位置的空匹配
    （非空匹配仍可），藉此保證前進。 -/
def Regex.findIter (re : Regex) (input : String) : Array Match :=
  let chars := input.toList.toArray
  let rec go (fuel : Nat) (pos : Nat) (forbidEmptyAt : Option Nat)
      (acc : Array Match) : Array Match :=
    match fuel with
    | 0 => acc
    | fuel + 1 =>
      if pos > chars.size then acc
      else
        let rec scan : Nat → Option Match
          | 0 => tryAt re input chars chars.size none (forbidEmptyAt == some chars.size)
          | k + 1 =>
            let start := chars.size - k
            if start < pos then scan k
            else match tryAt re input chars start none (forbidEmptyAt == some start) with
              | some m => some m
              | none => scan k
        match scan (chars.size - pos + 1) with
        | none => acc
        | some m =>
          if m.endPos == m.startPos then
            go fuel m.endPos (some m.endPos) (acc.push m)
          else
            go fuel m.endPos none (acc.push m)
  go (2 * chars.size + 2) 0 none #[]

/-- Python `findall`：0 群組回整體、1 群組回該群組（未參與為 ""）。
    2 個以上群組時回整體匹配（Python 回 tuple，請改用 findAllGroups）。 -/
def Regex.findAll (re : Regex) (input : String) : Array String :=
  (re.findIter input).map fun m =>
    if re.ngroups == 1 then (m.group 1).getD ""
    else (m.group 0).getD ""

/-- 每個匹配的全部群組（Python findall 多群組的 tuple 版，未參與為 ""）。 -/
def Regex.findAllGroups (re : Regex) (input : String) : Array (Array String) :=
  (re.findIter input).map fun m => m.groups.map (·.getD "")

/-- 展開替換字串中的 \1、\g<name>、\\、\n 等（Python re.sub 的 repl）。 -/
private def expandRepl (m : Match) (repl : String) : Except String String := do
  let chars := repl.toList.toArray
  let mut out := ""
  let mut i := 0
  while i < chars.size do
    let c := chars[i]!
    if c != '\\' then
      out := out.push c
      i := i + 1
    else
      i := i + 1
      if i >= chars.size then throw "bad escape (end of pattern) in replacement"
      let e := chars[i]!
      i := i + 1
      match e with
      | 'g' =>
        if chars[i]? != some '<' then throw "missing < in \\g"
        i := i + 1
        let mut name := ""
        while chars[i]? != some '>' && i < chars.size do
          name := name.push chars[i]!
          i := i + 1
        if i >= chars.size then throw "missing > in \\g<name>"
        i := i + 1
        -- \g<1> 數字形式也接受
        if !name.isEmpty && name.toList.all isDigitChar then
          out := out ++ (m.group name.toNat!).getD ""
        else
          match m.groupNames.find? (·.1 == name) with
          | some (_, idx) => out := out ++ (m.group idx).getD ""
          | none => throw s!"unknown group name '{name}' in replacement"
      | 'n' => out := out.push '\n'
      | 'r' => out := out.push '\r'
      | 't' => out := out.push '\t'
      | '\\' => out := out.push '\\'
      | _ =>
        if '0' ≤ e && e ≤ '9' then
          -- 兩位數群組參照 \10..（群組數夠時，仿 Python）
          let mut idx := e.toNat - '0'.toNat
          if i < chars.size && isDigitChar chars[i]! then
            let two := idx * 10 + (chars[i]!.toNat - '0'.toNat)
            if two ≤ m.ngroups then
              idx := two
              i := i + 1
          if idx > m.ngroups then throw s!"invalid group reference {idx} in replacement"
          out := out ++ (m.group idx).getD ""
        else if isAsciiPunct e then
          out := out.push e
        else
          throw s!"bad escape \\{e} in replacement"
  return out

/-- 取代所有（或前 count 個）匹配（Python `re.sub`）。 -/
def Regex.sub (re : Regex) (repl : String) (input : String) (count : Nat := 0) :
    Except String String := do
  let chars := input.toList.toArray
  let ms := re.findIter input
  let mut out := ""
  let mut last := 0
  let mut done := 0
  for m in ms do
    if count != 0 && done ≥ count then break
    out := out ++ String.ofList (chars.extract last m.startPos).toList
    out := out ++ (← expandRepl m repl)
    last := m.endPos
    done := done + 1
  out := out ++ String.ofList (chars.extract last chars.size).toList
  return out

/-- 以匹配為分隔切分（Python `re.split`）；擷取群組一併回傳，未參與為 none。 -/
def Regex.split (re : Regex) (input : String) (maxsplit : Nat := 0) :
    Array (Option String) := Id.run do
  let chars := input.toList.toArray
  let ms := re.findIter input
  let mut out : Array (Option String) := #[]
  let mut last := 0
  let mut done := 0
  for m in ms do
    if maxsplit != 0 && done ≥ maxsplit then break
    out := out.push (some (String.ofList (chars.extract last m.startPos).toList))
    for g in m.groups do
      out := out.push g
    last := m.endPos
    done := done + 1
  return out.push (some (String.ofList (chars.extract last chars.size).toList))

/-! ## 定理（roadmap #12 可驗證函式庫） -/

/-- `\\d` 類別恰好匹配 ASCII 數字。
    （一般性的 search 定理受限於 emit 是 partial def、無法在證明中展開，
    故只證類別層的性質；引擎正確性以 Python 對照測試驗證。） -/
theorem digit_class_matches (c : Char) :
    classMatches false #[.digit false] false c = isDigitChar c := by
  simp [classMatches, classItemMatches]

end Lib.Regex
