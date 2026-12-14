/-!
# 圖靈機 (Turing Machine)

仿照 `turingMachine/TuringMachine.py`：
磁帶是一排格子（輸入之外皆為空白 `_`），讀寫頭從第 0 格開始，
依「(狀態, 讀入符號) → (新狀態, 寫出符號, 移動方向)」動作表運作；
進入接受狀態就接受，進入拒絕狀態（或沒有對應動作）就拒絕。

Python 版不停機時會跑不完；Lean 版用 `fuel` 限制步數，
超過時回傳 `none` 表示「未能判定」。
-/

namespace Ct

/-- 讀寫頭移動方向：左移、右移、不動（Python 版的 `L`、`R`、`-`）。 -/
inductive Move where
  | left | right | stay
  deriving Repr, BEq, Inhabited

instance : ToString Move where
  toString
    | .left => "L"
    | .right => "R"
    | .stay => "-"

/-- 圖靈機：`actionMap` 是動作表
    `(狀態, 讀入符號) → (新狀態, 寫出符號, 移動方向)`。 -/
structure TM where
  /-- 狀態集合 -/
  states : List String
  /-- 輸入符號集 -/
  ichars : List Char
  /-- 磁帶（含寫出）符號集 -/
  ochars : List Char
  /-- 動作表 -/
  actionMap : List ((String × Char) × (String × Char × Move))
  /-- 起始狀態 -/
  start : String
  /-- 接受狀態集合 -/
  accepts : List String
  /-- 拒絕狀態集合 -/
  rejects : List String
  deriving Repr

/-- 空白符號 -/
def TM.blank : Char := '_'

/-- 讀取第 `i` 格（超出磁帶範圍視為空白）。 -/
def TM.tapeGet (tape : Array Char) (i : Nat) : Char :=
  if h : i < tape.size then tape[i] else TM.blank

/-- 寫入第 `i` 格（必要時把磁帶補長到第 `i` 格）。 -/
def TM.tapeSet (tape : Array Char) (i : Nat) (c : Char) : Array Char :=
  if h : i < tape.size then tape.set i c
  else
    (tape ++ Array.replicate (i + 1 - tape.size) TM.blank).set i c
      (by simp only [Array.size_append, Array.size_replicate]; omega)

/-- 執行圖靈機：回傳 `some true`（接受）、`some false`（拒絕），
    或 `none`（超過 `fuel` 步仍不停機）。 -/
def TM.run (m : TM) (input : String) (fuel : Nat := 100000) : Option Bool :=
  go fuel m.start (input.toList.toArray) 0
where
  go : Nat → String → Array Char → Nat → Option Bool
    | 0, _, _, _ => none
    | k + 1, state, tape, i =>
      if m.accepts.contains state then some true
      else if m.rejects.contains state then some false
      else
        match m.actionMap.lookup (state, TM.tapeGet tape i) with
        -- 沒有對應動作：不接受（同 Python 版行為）
        | none => some false
        | some (state', ochar, move) =>
          let tape' := TM.tapeSet tape i ochar
          let i' := match move with
            | .left => if i > 0 then i - 1 else 0 -- 不能越過磁帶開頭
            | .right => i + 1
            | .stay => i
          go k state' tape' i'

/-! ## 範例（對應 TuringMachine.py）

    認識語言 L = {aⁿbⁿcⁿ | n ≥ 1} 的圖靈機。
    參考 https://www.cs.odu.edu/~zeil/cs390/latest/Public/turing-jflap/index.html -/
def tmAnbncn : TM := {
  states := ["0", "1", "2", "3", "4", "5"],
  ichars := ['a', 'b', 'c'],
  ochars := ['a', 'b', 'c', 'X', '_'],
  actionMap := [
    (("0", 'a'), ("1", '_', .right)),
    (("1", 'a'), ("1", 'a', .right)),
    (("1", 'X'), ("1", 'X', .right)),
    (("1", 'b'), ("2", 'X', .right)),
    (("2", 'X'), ("2", 'X', .right)),
    (("2", 'b'), ("2", 'b', .right)),
    (("2", 'c'), ("5", 'X', .left)),
    (("5", 'X'), ("5", 'X', .left)),
    (("5", 'a'), ("5", 'a', .left)),
    (("5", 'b'), ("5", 'b', .left)),
    (("5", '_'), ("0", '_', .right)),
    (("0", 'X'), ("4", 'X', .right)),
    (("0", '_'), ("3", '_', .left)),
    (("4", 'X'), ("4", 'X', .right)),
    (("4", '_'), ("3", '_', .left)) ],
  start := "0", accepts := ["3"], rejects := [] }

#eval tmAnbncn.run ""        -- some true
#eval tmAnbncn.run "ab"      -- some false
#eval tmAnbncn.run "abtt"    -- some false
#eval tmAnbncn.run "abc"     -- some true
#eval tmAnbncn.run "aabbc"   -- some false
#eval tmAnbncn.run "aabbcc"  -- some true

/-! ## 多帶圖靈機（MTM）

`nTapes` 條磁帶、每帶一個讀寫頭。動作以函數 `step` 表述：
`(狀態, 各帶讀入符號) → (新狀態, 各帶寫出符號, 各頭移動)`；
回傳 `none` 表示沒有對應動作（拒絕）。左移在磁帶開頭會夾住
（與 `TM.run` 相同語意），右側自動擴展。

UTM 用它當基底：程式帶、模擬帶、狀態暫存器、回捲錨各一帶，
就不必在單一磁帶上來回 shuttle 比對。 -/

structure MTM where
  /-- 磁帶數 -/
  nTapes : Nat
  states : List String
  start : String
  accepts : List String
  rejects : List String
  /-- 轉移函數：讀入各帶符號 → 新狀態、各帶寫出、各頭移動；
      `none` = 沒有對應動作（拒絕）。 -/
  step : String → Array Char → Option (String × Array Char × Array Move)

/-- 執行多帶圖靈機：`inputs` 為各帶初始內容（不足者為空帶）。
    回傳 `some true`（接受）、`some false`（拒絕）、`none`（超過 fuel）。 -/
def MTM.run (m : MTM) (inputs : Array String) (fuel : Nat := 100000) : Option Bool :=
  let tapes0 := (Array.range m.nTapes).map fun t =>
    match inputs[t]? with
    | some s => s.toList.toArray
    | none => #[] -- 未提供的帶 = 空帶
  go fuel m.start tapes0 (Array.replicate m.nTapes 0)
where
  go : Nat → String → Array (Array Char) → Array Nat → Option Bool
    | 0, _, _, _ => none
    | k + 1, state, tapes, heads =>
      if m.accepts.contains state then some true
      else if m.rejects.contains state then some false
      else
        let reads := (Array.range m.nTapes).map fun t =>
          TM.tapeGet tapes[t]! heads[t]!
        match m.step state reads with
        | none => some false
        | some (state', writes, moves) =>
          let tapes' := (Array.range m.nTapes).map fun t =>
            TM.tapeSet tapes[t]! heads[t]! writes[t]!
          let heads' := (Array.range m.nTapes).map fun t =>
            match moves[t]! with
            | .left => if heads[t]! > 0 then heads[t]! - 1 else 0
            | .right => heads[t]! + 1
            | .stay => heads[t]!
          go k state' tapes' heads'

/-! ## 通用圖靈機（UTM）

固定不動的機器，能模擬任何（編碼過的）圖靈機：
輸入為編碼 `⟨M, w⟩`，UTM 逐條查規則、逐步模擬 M 在 w 上的運算。

**編碼格式**（`UTM.encode` 產生）：`!<rules>#<q0>:<simtape>`

- 規則 5 字元一條：`q x q' w D`——模擬機的狀態、讀入符號、新狀態、
  寫出符號、移動（`R`/`L`/`N`）。狀態與符號都以單一字元編號：
  `0`-`8` 一般、`9` 保留給接受狀態、`0` 同時是模擬機的空白。
- `q0` 為起始狀態，`simtape` 為初始磁帶（每個輸入字元映射成一個數字符）。

**限制**：模擬機最多 9 個非接受狀態、9 個非空白符號、恰好一個接受狀態；
明確的 `rejects` 不編碼（以「無對應規則」表達拒絕，與 `TM.run` 的
無動作語意一致）。模擬語意與 `TM.run` 逐步相同（含開頭左移夾住）。

**四條磁帶**：T1 程式（規則區）、T2 模擬磁帶（頭即模擬讀寫頭）、
T3 狀態暫存器（單格）、T4 回捲錨（僅初始化把 T2 頭歸回開頭用）。 -/

namespace UTM

/-- 模擬機的接受狀態編碼 -/
def accChar : Char := '9'
/-- 模擬機的空白符號編碼 -/
def blankChar : Char := '0'

private def digitChars : List Char :=
  (List.range 10).map (fun i => Char.ofNat ('0'.toNat + i))

/-- 狀態 → 單一字元：唯一接受狀態 → `'9'`，其餘按出現順序 `'0'..`。 -/
def stateTable (m : TM) : Except String (List (String × Char)) := do
  match m.accepts with
  | [acc] =>
    let others := m.states.filter (· != acc)
    if others.length > 9 then
      throw s!"UTM.encode：非接受狀態 {others.length} 個，超過上限 9"
    pure (others.zip (digitChars.take others.length) ++ [(acc, accChar)])
  | xs => throw s!"UTM.encode：需要恰好一個接受狀態（目前 {xs.length} 個）"

/-- 符號 → 單一字元：空白 `'_'` → `'0'`，其餘按順序 `'1'..`。 -/
def symTable (m : TM) : Except String (List (Char × Char)) := do
  let others := m.ochars.filter (· != TM.blank)
  if others.length > 9 then
    throw s!"UTM.encode：非空白符號 {others.length} 個，超過上限 9"
  pure ((TM.blank, blankChar) :: others.zip ((digitChars.drop 1).take others.length))

private def lookupChar (table : List (String × Char)) (k : String) : Except String Char :=
  match table.lookup k with
  | some c => pure c
  | none => throw s!"UTM.encode：未知狀態 {k}"

private def lookupSym (table : List (Char × Char)) (k : Char) : Except String Char :=
  match table.lookup k with
  | some c => pure c
  | none => throw s!"UTM.encode：未知符號 {k}"

/-- 把圖靈機 M 與輸入 w 編碼成 UTM 的輸入磁帶 `⟨M, w⟩`。 -/
def encode (m : TM) (input : String) : Except String String := do
  let st := ← stateTable m
  let sy := ← symTable m
  let mut rules := ""
  for ((s, c), (s', o, mv)) in m.actionMap do
    let q ← lookupChar st s
    let x ← lookupSym sy c
    let q' ← lookupChar st s'
    let w ← lookupSym sy o
    let d := match mv with | .right => 'R' | .left => 'L' | .stay => 'N'
    rules := rules.push q |>.push x |>.push q' |>.push w |>.push d
  let q0 ← lookupChar st m.start
  let mut tape := ""
  for c in input.toList do
    tape := tape.push (← lookupSym sy c)
  pure ("!" ++ rules ++ "#" ++ String.singleton q0 ++ ":" ++ tape)

/-- 規則字元（狀態/符號數字與移動方向） -/
def isRuleChar (c : Char) : Bool :=
  c.isDigit || c == 'R' || c == 'L' || c == 'N'

/-- UTM 的轉移函數。四帶讀入 `#[T1, T2, T3, T4]`；
    T1 頭走規則區、T2 頭是模擬讀寫頭、T3 固定讀狀態暫存器、T4 僅初始化用。 -/
def step : String → Array Char → Option (String × Array Char × Array Move)
  | "I1", r =>
      -- 起始：越過 '!' 進入規則區
      if r[0]! == '!' then some ("I2", #[r[0]!, '_', '_', '_'], #[.right, .stay, .stay, .stay]) else none
  | "I2", r =>
      -- 掃描規則區直到 '#'
      let c := r[0]!
      if c == '#' then some ("I3", r, #[.right, .stay, .stay, .stay])
      else if isRuleChar c then some ("I2", r, #[.right, .stay, .stay, .stay]) else none
  | "I3", r =>
      -- 讀起始狀態 q0 → 寫入狀態暫存器 T3
      let c := r[0]!
      if c.isDigit then some ("I4", #[c, r[1]!, c, r[3]!], #[.right, .stay, .stay, .stay]) else none
  | "I4", r =>
      -- 越過 ':' 進入模擬磁帶區
      if r[0]! == ':' then some ("C1", r, #[.right, .stay, .stay, .stay]) else none
  | "C1", r =>
      -- 複製模擬磁帶第一格到 T2，並在 T4 立回捲錨 'H'
      let c := r[0]!
      if c.isDigit then some ("C2", #[c, c, r[2]!, 'H'], #[.right, .right, .stay, .right])
      else if c == '_' then some ("E1", #['_', blankChar, r[2]!, 'H'], #[.stay, .stay, .stay, .stay])
      else none
  | "C2", r =>
      -- 逐格複製到 T2（T4 寫 '_'）
      let c := r[0]!
      if c.isDigit then some ("C2", #[c, c, r[2]!, '_'], #[.right, .right, .stay, .right])
      else if c == '_' then some ("E1", r, #[.stay, .stay, .stay, .stay]) else none
  | "E1", r =>
      -- T2/T4 左移回捲，直到 T4 讀到錨 'H'（= 模擬磁帶開頭）
      if r[3]! == 'H' then some ("E2", r, #[.stay, .stay, .stay, .stay])
      else some ("E1", r, #[.stay, .left, .stay, .left])
  | "E2", r =>
      -- T1 左移回到 '!'，右移一步 = 第一條規則
      if r[0]! == '!' then some ("M1", r, #[.right, .stay, .stay, .stay])
      else some ("E2", r, #[.left, .stay, .stay, .stay])
  | "M1", r =>
      -- 比對規則的狀態欄（T1 char0）與暫存器（T3）；
      -- 暫存器 = 接受狀態 '9' → 接受；掃完規則（'#'/'_'）→ 無規則 = 拒絕
      let c1 := r[0]!; let q := r[2]!
      if q == accChar then some ("ACC", r, #[.stay, .stay, .stay, .stay])
      else if c1 == '#' || c1 == '_' then none
      else if c1 == q then some ("M2", r, #[.right, .stay, .stay, .stay])
      else if c1.isDigit then some ("K1", r, #[.right, .stay, .stay, .stay]) else none
  | "K1", r => advance r "K2"
  | "K2", r => advance r "K3"
  | "K3", r => advance r "K4"
  | "K4", r => advance r "M1"
  | "M2", r =>
      -- 比對規則的符號欄（T1 char1）與模擬磁帶當格（T2）；
      -- T2 複製區之外是 UTM 空白 '_'，它就是模擬機的空白（規則欄 '0'）
      let c1 := r[0]!; let x := r[1]!
      if c1 == '#' || c1 == '_' then none
      else if c1 == x || (c1 == blankChar && x == '_') then
        some ("A1", r, #[.right, .stay, .stay, .stay])
      else if c1.isDigit then some ("K2", r, #[.right, .stay, .stay, .stay]) else none
  | "A1", r =>
      -- 規則新狀態 q' → 寫入暫存器（接受與否延到下輪 M1 判定）
      let v := r[0]!
      if v.isDigit then some ("A2", #[v, r[1]!, v, r[3]!], #[.right, .stay, .stay, .stay]) else none
  | "A2", r =>
      -- 規則寫出符號 w → 寫進模擬磁帶當格
      let w := r[0]!
      if w.isDigit then some ("A3", #[w, w, r[2]!, r[3]!], #[.right, .stay, .stay, .stay]) else none
  | "A3", r =>
      -- 依移動方向分派
      match r[0]! with
      | 'R' => some ("R1", r, #[.stay, .stay, .stay, .stay])
      | 'L' => some ("L1", r, #[.stay, .stay, .stay, .stay])
      | 'N' => some ("B1", r, #[.stay, .stay, .stay, .stay])
      | _ => none
  | "R1", r =>
      -- 模擬頭右移：清 T4 marker，T2/T4 右移
      if r[3]! == 'H' then some ("R2", #[r[0]!, r[1]!, r[2]!, '_'], #[.stay, .right, .stay, .right]) else none
  | "R2", r =>
      if r[3]! == '_' then some ("B1", #[r[0]!, r[1]!, r[2]!, 'H'], #[.stay, .stay, .stay, .stay]) else none
  | "L1", r =>
      -- 模擬頭左移（開頭夾住，與 TM.run 一致）：清 marker，T2/T4 左移
      if r[3]! == 'H' then some ("L2", #[r[0]!, r[1]!, r[2]!, '_'], #[.stay, .left, .stay, .left]) else none
  | "L2", r =>
      if r[3]! == '_' then some ("B1", #[r[0]!, r[1]!, r[2]!, 'H'], #[.stay, .stay, .stay, .stay]) else none
  | "B1", r =>
      -- T1 回到規則區開頭，進入下一輪模擬
      if r[0]! == '!' then some ("M1", r, #[.right, .stay, .stay, .stay])
      else some ("B1", r, #[.left, .stay, .stay, .stay])
  | _, _ => none  -- ACC/REJ 由 run 的 accepts/rejects 攔截；其餘視為沒有動作
where
  /-- K1-K4：略過這條規則的剩餘欄位，走到下一條規則（字元需為規則字元）。 -/
  advance (r : Array Char) (next : String) : Option (String × Array Char × Array Move) :=
    let c := r[0]!
    if isRuleChar c then some (next, r, #[.right, .stay, .stay, .stay]) else none

/-- 通用圖靈機本體：固定不變的四帶機器。 -/
def tm : MTM where
  nTapes := 4
  states := ["I1", "I2", "I3", "I4", "C1", "C2", "E1", "E2",
             "M1", "K1", "K2", "K3", "K4", "M2",
             "A1", "A2", "A3", "R1", "R2", "L1", "L2", "B1", "ACC", "REJ"]
  start := "I1"
  accepts := ["ACC"]
  rejects := ["REJ"]
  step := step

/-- 執行編碼：`run code fuel` 模擬編碼在 `code` 裡的機器。 -/
def run (code : String) (fuel : Nat := 200000) : Option Bool :=
  tm.run #[(code)] fuel

/-- 便捷入口：直接編碼 M 與 w 並以 UTM 執行。 -/
def runCode (m : TM) (input : String) (fuel : Nat := 200000) : Option Bool :=
  match encode m input with
  | .ok code => run code fuel
  | .error _ => none

end UTM

/-! ### UTM 執行 anbncn 範例

與上方 `tmAnbncn.run` 逐一對照——通用機器模擬专用機器，結果相同： -/

#eval UTM.runCode tmAnbncn ""        -- some true
#eval UTM.runCode tmAnbncn "ab"      -- some false
#eval UTM.runCode tmAnbncn "abtt"    -- none（輸入字元 t 無法編碼）
#eval UTM.runCode tmAnbncn "abc"     -- some true
#eval UTM.runCode tmAnbncn "aabbc"   -- some false
#eval UTM.runCode tmAnbncn "aabbcc"  -- some true

/-- 另一例：偶數個 a（奇數個 a 走進無規則狀態 rej → 拒絕）。 -/
def tmParity : TM := {
  states := ["e", "o", "acc", "rej"],
  ichars := ['a', 'b'],
  ochars := ['a', 'b', '_'],
  actionMap := [
    (("e", 'a'), ("o", 'a', .right)),
    (("e", 'b'), ("e", 'b', .right)),
    (("e", '_'), ("acc", '_', .stay)),
    (("o", 'a'), ("e", 'a', .right)),
    (("o", 'b'), ("o", 'b', .right)),
    (("o", '_'), ("rej", '_', .stay)) ],
  start := "e", accepts := ["acc"], rejects := ["rej"] }

#eval UTM.runCode tmParity ""      -- some true
#eval UTM.runCode tmParity "ab"    -- some false（奇數個 a）
#eval UTM.runCode tmParity "aab"   -- some false
#eval UTM.runCode tmParity "ba"    -- some false

-- 編碼本身：⟨M, w⟩ 長這樣（規則 5 字元一條）
#eval UTM.encode tmParity "ab"

end Ct
