/-! # lm 語料產生器

產生兩份語料（寫到 ../../data/corpus/ 底下）：

- `../../data/corpus/lean-pretrain.txt`：Lean 程式碼文本。大部分是程式合成的宣告片段
  （def / theorem / inductive / structure / #eval …，名字與數字隨機變化，
  重複性高、適合小模型學 Lean 語法模式），外加從 leanai 本身原始碼
  過濾出的乾淨程式碼區塊。
- `../../data/corpus/lean-finetune.txt`：「提示 → Lean 程式碼」配對，固定格式：

      -- Q: prove that n + 0 = n
      theorem add_zero (n : Nat) : n + 0 = n := by
        simp
      §

  每個範例以 `§` 結尾（生成時的結束符號）。

字元集刻意控制：ASCII + 常見 Lean Unicode 符號，讓字彙量維持在 ~140 以內。
全部用固定種子產生，可重現。

用法：在 lm 目錄執行 `lake exe data-gen`
（會讀 ../../ 底下的 leanai 原始碼做過濾，排除 model/ 與建置產物）。 -/

namespace DataGen

/-- 允許的字元：ASCII 可印字元 + 換行 + 常見 Lean Unicode 符號 + 分隔符 §。 -/
def allowedChars : String :=
  "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" ++
  " \n!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~" ++
  "→∀∃λαβγδεζηθικμνξπρστυφχψωΓΔΘΛΞΠΣΦΨΩ≤≥≠∈∉∘·⟨⟩∧∨¬↔⊆⊂∪∩∅ℕℤℚℝℂ×÷±⁻¹²³₀₁₂′←↑↓⊤⊥⊢∏∑√∞≈≡≃≫≪§"

def isAllowed (c : Char) : Bool := allowedChars.toList.contains c

/-- 分隔符：文件／範例邊界，也是生成時的結束符號。 -/
def sep : String := "§"

/-! ## 可重現亂數（LCG） -/

abbrev Rng := IO.Ref UInt64

def nextU64 (r : Rng) : IO UInt64 := do
  let x ← r.get
  let y := x * 6364136223846793005 + 1442695040888963407
  r.set y
  return y >>> 33

/-- [0, n) 的隨機自然數。 -/
def randNat (r : Rng) (n : Nat) : IO Nat := do
  if n == 0 then return 0
  return (← nextU64 r).toNat % n

/-- [lo, hi] 的隨機自然數（含兩端）。 -/
def randRange (r : Rng) (lo hi : Nat) : IO Nat := do
  return lo + (← randNat r (hi - lo + 1))

def pick [Inhabited α] (r : Rng) (xs : Array α) : IO α := do
  return xs[(← randNat r xs.size) % xs.size]!

def chance (r : Rng) (pct : Nat) : IO Bool := do
  return (← randNat r 100) < pct

/-! ## 名字與詞彙池 -/

def varNames : Array String := #["n", "m", "k", "a", "b", "c", "x", "y", "z", "i", "j", "t"]
def listNames : Array String := #["xs", "ys", "zs", "ns", "ms", "l", "list"]
def thmNames : Array String :=
  #["add_zero", "zero_add", "add_comm'", "mul_one", "one_mul", "add_assoc'",
    "mul_comm'", "le_refl'", "lt_succ", "add_self", "sub_self", "mul_zero",
    "zero_mul", "add_succ'", "succ_add", "mul_add'", "add_mul'", "le_add",
    "add_le", "eq_self", "double_eq", "triple_eq", "square_nonneg",
    "append_nil", "nil_append", "length_append", "map_id", "length_map",
    "imp_refl", "and_comm'", "or_comm'", "fst_pair", "snd_pair",
    "bool_and_true", "bool_or_false", "not_not", "add_cancel", "mul_cancel"]
def fnNames : Array String :=
  #["double", "triple", "square", "cube", "inc", "dec", "addTwo", "addThree",
    "timesTwo", "plusOne", "neg", "absDiff", "maxOf", "minOf", "sumTo",
    "fact", "fib", "pow2", "countDown", "isZero", "isEven", "isOdd",
    "headOr", "lengthOf", "sumList", "prodList", "reverseList", "mapInc",
    "filterEven", "greet", "area", "perimeter", "hypot2", "clamp"]
def typeNames : Array String :=
  #["Color", "Shape", "Direction", "Day", "Suit", "Sign", "Season", "Fruit",
    "Animal", "Size", "Grade", "Level", "Mode", "State", "Kind", "Sort"]
def ctorPool : Array String :=
  #["red", "green", "blue", "circle", "square", "triangle", "north", "south",
    "east", "west", "small", "medium", "large", "low", "high", "on", "off",
    "yes", "no", "left", "right", "up", "down", "apple", "pear", "cat", "dog"]
def structNames : Array String :=
  #["Point", "Vec2", "Rect", "Person", "Book", "Pair2", "Range", "Box",
    "Circle", "Line", "Date", "Time", "Score", "Entry", "Node", "Cell"]
def fieldPool : Array String :=
  #["x", "y", "z", "width", "height", "name", "age", "title", "author",
    "start", "stop", "value", "count", "left", "right", "radius", "length"]
def nsNames : Array String :=
  #["Arith", "Lists", "Logic", "Geom", "Util", "Demo", "Examples", "Basics",
    "NatEx", "ListEx", "Proofs", "Calc"]

/-! ## 合成片段：預訓練用

每個產生器回傳一段 Lean 程式碼（多行、不含結尾分隔符）。
內容盡量是真的正確 Lean，讓模型學到的模式是對的。 -/

/-- Nat 算術定理（多種形狀與證明方式）。 -/
def genArithThm (r : Rng) : IO String := do
  let v ← pick r #["n", "n", "n", "m", "a", "x"]
  let k ← randRange r 2 9
  match ← randNat r 14 with
  | 0 => return s!"theorem add_zero ({v} : Nat) : {v} + 0 = {v} := by\n  simp"
  | 1 => return s!"theorem zero_add ({v} : Nat) : 0 + {v} = {v} := by\n  simp"
  | 2 => return s!"theorem mul_one ({v} : Nat) : {v} * 1 = {v} := by\n  simp"
  | 3 => return s!"theorem add_comm (a b : Nat) : a + b = b + a := by\n  omega"
  | 4 => return s!"theorem add_comm (a b : Nat) : a + b = b + a :=\n  Nat.add_comm a b"
  | 5 => return s!"theorem add_assoc (a b c : Nat) : (a + b) + c = a + (b + c) :=\n  Nat.add_assoc a b c"
  | 6 => return s!"theorem mul_add (a b c : Nat) : a * (b + c) = a * b + a * c := by\n  ring"
  | 7 => return s!"theorem add_self ({v} : Nat) : {v} + {v} = 2 * {v} := by\n  omega"
  | 8 => return s!"theorem le_refl ({v} : Nat) : {v} ≤ {v} := Nat.le_refl {v}"
  | 9 => return s!"theorem lt_succ_self ({v} : Nat) : {v} < {v} + 1 := by\n  omega"
  | 10 => return s!"theorem add_const_comm ({v} : Nat) : {v} + {k} = {k} + {v} := by\n  omega"
  | 11 => return s!"theorem mul_const_comm ({v} : Nat) : {v} * {k} = {k} * {v} := by\n  ring"
  | 12 => return s!"theorem le_add_right (a b : Nat) : a ≤ a + b := by\n  omega"
  | _ => return s!"theorem sub_self ({v} : Nat) : {v} - {v} = 0 := by\n  simp"

/-- Int 算術定理。 -/
def genIntThm (r : Rng) : IO String := do
  match ← randNat r 5 with
  | 0 => return "theorem int_add_comm (a b : Int) : a + b = b + a := by\n  omega"
  | 1 => return "theorem int_sub_self (a : Int) : a - a = 0 := by\n  simp"
  | 2 => return "theorem int_add_zero (a : Int) : a + 0 = a := by\n  simp"
  | 3 => return "theorem int_add_sub_cancel (a b : Int) : (a + b) - b = a := by\n  omega"
  | _ => return "theorem int_neg_neg (a : Int) : -(-a) = a := by\n  simp"

/-- List 定理。 -/
def genListThm (r : Rng) : IO String := do
  match ← randNat r 6 with
  | 0 => return "theorem nil_append (xs : List Nat) : [] ++ xs = xs := rfl"
  | 1 => return "theorem append_nil (xs : List Nat) : xs ++ [] = xs := by\n  simp"
  | 2 => return "theorem length_append (xs ys : List Nat) :\n    (xs ++ ys).length = xs.length + ys.length := by\n  simp"
  | 3 => return "theorem map_id (xs : List Nat) : xs.map id = xs := by\n  simp"
  | 4 => return "theorem length_map (xs : List Nat) (f : Nat → Nat) :\n    (xs.map f).length = xs.length := by\n  simp"
  | _ => return "theorem length_reverse (xs : List Nat) : xs.reverse.length = xs.length := by\n  simp"

/-- 邏輯定理。 -/
def genLogicThm (r : Rng) : IO String := do
  match ← randNat r 6 with
  | 0 => return "theorem imp_refl (p : Prop) : p → p := fun h => h"
  | 1 => return "theorem and_comm (p q : Prop) : p ∧ q → q ∧ p := by\n  intro h\n  exact ⟨h.2, h.1⟩"
  | 2 => return "theorem or_comm (p q : Prop) : p ∨ q → q ∨ p := by\n  intro h\n  cases h with\n  | inl h => exact Or.inr h\n  | inr h => exact Or.inl h"
  | 3 => return "theorem not_not (p : Prop) : ¬¬p → p := by\n  intro h\n  exact Classical.byContradiction (fun hn => h hn)"
  | 4 => return "theorem and_intro (p q : Prop) (hp : p) (hq : q) : p ∧ q := ⟨hp, hq⟩"
  | _ => return "theorem em (p : Prop) : p ∨ ¬p := Classical.em p"

/-- Bool / Pair / String 小定理。 -/
def genMiscThm (r : Rng) : IO String := do
  let a ← randRange r 1 20
  let b ← randRange r 1 20
  match ← randNat r 6 with
  | 0 => return "theorem bool_and_true (b : Bool) : (b && true) = b := by\n  cases b <;> rfl"
  | 1 => return "theorem bool_or_false (b : Bool) : (b || false) = b := by\n  cases b <;> rfl"
  | 2 => return "theorem fst_pair (a b : Nat) : (a, b).1 = a := rfl"
  | 3 => return "theorem snd_pair (a b : Nat) : (a, b).2 = b := rfl"
  | 4 => return s!"example : {a} + {b} = {a + b} := rfl"
  | _ => return s!"example : {a} * {b} = {a * b} := by decide"

/-- 歸納法證明。 -/
def genInductionThm (r : Rng) : IO String := do
  match ← randNat r 4 with
  | 0 => return "theorem zero_add_ind (n : Nat) : 0 + n = n := by\n  induction n with\n  | zero => rfl\n  | succ k ih => simp [Nat.add_succ, ih]"
  | 1 => return "theorem add_zero_ind (n : Nat) : n + 0 = n := by\n  induction n with\n  | zero => rfl\n  | succ k ih => simp [Nat.succ_add, ih]"
  | 2 => return "theorem append_nil_ind (xs : List Nat) : xs ++ [] = xs := by\n  induction xs with\n  | nil => rfl\n  | cons x xs ih => simp [ih]"
  | _ => return "theorem le_add_self (n : Nat) : n ≤ n + n := by\n  induction n with\n  | zero => simp\n  | succ k ih => omega"

/-- 函數定義（含遞迴與 List 處理）。 -/
def genDef (r : Rng) : IO String := do
  let k ← randRange r 2 9
  match ← randNat r 12 with
  | 0 => return s!"def mul{k} (n : Nat) : Nat := {k} * n"
  | 1 => return s!"def add{k} (n : Nat) : Nat := n + {k}"
  | 2 => return "def square (n : Nat) : Nat := n * n"
  | 3 => return "def isZero (n : Nat) : Bool := n == 0"
  | 4 => return "def fact : Nat → Nat\n  | 0 => 1\n  | n + 1 => (n + 1) * fact n"
  | 5 => return "def sumTo : Nat → Nat\n  | 0 => 0\n  | n + 1 => (n + 1) + sumTo n"
  | 6 => return "def sumList : List Nat → Nat\n  | [] => 0\n  | x :: xs => x + sumList xs"
  | 7 => return "def lengthOf : List Nat → Nat\n  | [] => 0\n  | _ :: xs => 1 + lengthOf xs"
  | 8 => return s!"def mapAdd{k} (xs : List Nat) : List Nat :=\n  xs.map (fun x => x + {k})"
  | 9 => return "def filterEven (xs : List Nat) : List Nat :=\n  xs.filter (fun x => x % 2 == 0)"
  | 10 => return "def predOrZero (n : Nat) : Nat :=\n  if n == 0 then 0 else n - 1"
  | _ => return "def maxOf (a b : Nat) : Nat :=\n  if a ≤ b then b else a"

/-- inductive / structure 定義。 -/
def genTypeDef (r : Rng) : IO String := do
  match ← randNat r 3 with
  | 0 =>
    let t ← pick r typeNames
    let n ← randRange r 2 4
    let mut ctors : Array String := #[]
    for _ in [0:n] do
      let c ← pick r ctorPool
      if !ctors.contains c then ctors := ctors.push c
    let body := String.join (ctors.toList.map fun c => s!"  | {c}\n")
    return s!"inductive {t} where\n{body}deriving Repr, DecidableEq"
  | 1 =>
    let s ← pick r structNames
    let f1 ← pick r fieldPool
    let f2 ← pick r fieldPool
    let ty ← pick r #["Nat", "Int", "String", "Bool", "Float"]
    return s!"structure {s} where\n  {f1} : {ty}\n  {f2} : {ty}\nderiving Repr"
  | _ =>
    let t ← pick r typeNames
    return s!"inductive {t} (α : Type) where\n  | leaf : {t} α\n  | node : {t} α → α → {t} α → {t} α\nderiving Repr"

/-- #eval / #check。 -/
def genEval (r : Rng) : IO String := do
  let a ← randRange r 2 30
  let b ← randRange r 2 30
  match ← randNat r 6 with
  | 0 => return s!"#eval {a} + {b}"
  | 1 => return s!"#eval {a} * {b} + {a}"
  | 2 => return s!"#eval [1, 2, 3].map (fun x => x * {b})"
  | 3 => return s!"#check @Nat.add_comm"
  | 4 => return s!"#check List.length"
  | _ => return s!"#eval \"hello\".length + {a}"

/-- namespace 包裝的片段。 -/
def genNamespace (r : Rng) : IO String := do
  let ns ← pick r nsNames
  let inner ← genDef r
  let thm ← genArithThm r
  return s!"namespace {ns}\n\n{inner}\n\n{thm}\n\nend {ns}"

/-- doc comment + 宣告。 -/
def genDocDecl (r : Rng) : IO String := do
  let inner ← if ← chance r 50 then genDef r else genArithThm r
  let doc ← pick r #["A small helper function.", "A basic arithmetic fact.",
    "Defined by recursion on the input.", "Proved by simp.",
    "A simple example for beginners.", "The proof is by omega."]
  return s!"/-- {doc} -/\n{inner}"

/-- 隨機挑一種合成片段。 -/
def genSnippet (r : Rng) : IO String := do
  match ← randNat r 100 with
  | n =>
    if n < 26 then genArithThm r
    else if n < 34 then genIntThm r
    else if n < 44 then genListThm r
    else if n < 52 then genLogicThm r
    else if n < 58 then genMiscThm r
    else if n < 64 then genInductionThm r
    else if n < 82 then genDef r
    else if n < 90 then genTypeDef r
    else if n < 95 then genEval r
    else if n < 98 then genNamespace r
    else genDocDecl r

/-! ## 合成範例：微調用（提示 → 程式碼） -/

/-- 一個微調範例：`-- Q: ...` 提示行 + 程式碼（不含結尾 §，組裝時加上）。 -/
def genFinetune (r : Rng) : IO String := do
  let v ← pick r #["n", "n", "n", "m", "a", "x"]
  let k ← randRange r 2 9
  let a ← randRange r 2 30
  let b ← randRange r 2 30
  match ← randNat r 20 with
  | 0 => return s!"-- Q: prove that {v} + 0 = {v}\ntheorem add_zero ({v} : Nat) : {v} + 0 = {v} := by\n  simp"
  | 1 => return s!"-- Q: prove that 0 + {v} = {v}\ntheorem zero_add ({v} : Nat) : 0 + {v} = {v} := by\n  simp"
  | 2 => return "-- Q: prove that a + b = b + a for natural numbers\ntheorem add_comm (a b : Nat) : a + b = b + a := by\n  omega"
  | 3 => return s!"-- Q: prove that {v} * 1 = {v}\ntheorem mul_one ({v} : Nat) : {v} * 1 = {v} := by\n  simp"
  | 4 => return s!"-- Q: prove that {v} + {v} = 2 * {v}\ntheorem add_self ({v} : Nat) : {v} + {v} = 2 * {v} := by\n  omega"
  | 5 => return s!"-- Q: prove that {v} < {v} + 1\ntheorem lt_succ_self ({v} : Nat) : {v} < {v} + 1 := by\n  omega"
  | 6 =>
    let (nm, kk) ← pick r #[("double", 2), ("triple", 3), ("quadruple", 4)]
    return s!"-- Q: define a function {nm} that multiplies a natural number by {kk}\ndef {nm} (n : Nat) : Nat := {kk} * n"
  | 7 => return s!"-- Q: define a function add{k} that adds {k} to a natural number\ndef add{k} (n : Nat) : Nat := n + {k}"
  | 8 => return "-- Q: define a function square that squares a natural number\ndef square (n : Nat) : Nat := n * n"
  | 9 => return "-- Q: define factorial recursively\ndef fact : Nat → Nat\n  | 0 => 1\n  | n + 1 => (n + 1) * fact n"
  | 10 => return "-- Q: define a function sumList that sums a list of natural numbers\ndef sumList : List Nat → Nat\n  | [] => 0\n  | x :: xs => x + sumList xs"
  | 11 => return "-- Q: prove that xs ++ [] = xs\ntheorem append_nil (xs : List Nat) : xs ++ [] = xs := by\n  simp"
  | 12 => return "-- Q: prove that [] ++ xs = xs\ntheorem nil_append (xs : List Nat) : [] ++ xs = xs := rfl"
  | 13 =>
    let (t, c1, c2, c3) ← pick r #[
      ("Color", "red", "green", "blue"), ("Shape", "circle", "square", "triangle"),
      ("Direction", "north", "south", "east"), ("Size", "small", "medium", "large"),
      ("Day", "monday", "tuesday", "wednesday"), ("Fruit", "apple", "pear", "plum")]
    return s!"-- Q: define an inductive type {t} with constructors {c1}, {c2} and {c3}\ninductive {t} where\n  | {c1}\n  | {c2}\n  | {c3}\nderiving Repr, DecidableEq"
  | 14 =>
    let (sn, f1, f2) ← pick r #[
      ("Point", "x", "y"), ("Rect", "width", "height"), ("Person", "name", "age"),
      ("Book", "title", "pages"), ("Range", "start", "stop"), ("Circle", "radius", "area")]
    return s!"-- Q: define a structure {sn} with fields {f1} and {f2} of type Nat\nstructure {sn} where\n  {f1} : Nat\n  {f2} : Nat\nderiving Repr"
  | 15 => return s!"-- Q: evaluate {a} + {b}\n#eval {a} + {b}"
  | 16 =>
    let (t, c1, c2, c3) ← pick r #[
      ("Color", "red", "green", "blue"), ("Shape", "circle", "square", "triangle"),
      ("Direction", "north", "south", "east"), ("Size", "small", "medium", "large")]
    return s!"-- Q: define an inductive type {t} with constructors {c1}, {c2} and {c3}\ninductive {t} where\n  | {c1}\n  | {c2}\n  | {c3}\nderiving Repr, DecidableEq"
  | 17 => return s!"-- Q: evaluate {a} * {b}\n#eval {a} * {b}"
  | 18 =>
    let (nm, kk) ← pick r #[("double", 2), ("triple", 3), ("quadruple", 4)]
    return s!"-- Q: define a function {nm} that multiplies a natural number by {kk}\ndef {nm} (n : Nat) : Nat := {kk} * n"
  | _ => return s!"-- Q: evaluate {a} + {b}\n#eval {a} + {b}"

/-! ## 從 leanai 原始碼過濾乾淨區塊 -/

/-- 一行是否乾淨：長度適中、字元都在允許集合內、不是純空白。 -/
def cleanLine (l : String) : Bool :=
  let cs := l.toList
  cs.length ≥ 2 && cs.length ≤ 110 &&
  cs.all isAllowed &&
  !(cs.all fun c => c == ' ')

/-- 遞迴收集 .lean 檔案（排除 model/、target/、build/ 與隱藏目錄）。 -/
partial def collectLeanFiles (dir : System.FilePath) : IO (Array System.FilePath) := do
  let mut out : Array System.FilePath := #[]
  let entries ← try dir.readDir catch _ => pure #[]
  for e in entries do
    let name := e.fileName
    if name.startsWith "." then continue
    let md ← e.path.metadata
    if md.type == .dir then
      if name == "model" || name == "target" || name == "build" then continue
      out := out ++ (← collectLeanFiles e.path)
    else if name.endsWith ".lean" then
      out := out.push e.path
  return out

/-- 從一個檔案抽出連續乾淨行組成的區塊（至少 3 行）。 -/
def cleanBlocks (text : String) : List String := Id.run do
  let lines := text.splitOn "\n"
  let mut blocks : List String := []
  let mut cur : List String := []
  for l in lines do
    if cleanLine l then
      cur := cur ++ [l]
    else
      if cur.length ≥ 3 then blocks := blocks ++ [String.intercalate "\n" cur]
      cur := []
  if cur.length ≥ 3 then blocks := blocks ++ [String.intercalate "\n" cur]
  return blocks

/-- Fisher-Yates 洗牌（種子固定）。 -/
def shuffle [Inhabited α] (r : Rng) (xs : Array α) : IO (Array α) := do
  let mut a := xs
  for i in [0:a.size] do
    let j ← randNat r a.size
    let tmp := a[i]!
    a := a.set! i a[j]!
    a := a.set! j tmp
  return a

/-! ## 主程式 -/

def main : IO Unit := do
  let rng ← IO.mkRef (UInt64.ofNat 20261212)
  -- 預訓練：合成片段
  let mut pretrain : Array String := #[]
  for _ in [0:1500] do
    pretrain := pretrain.push (← genSnippet rng)
  -- 預訓練：leanai 原始碼過濾區塊（leanai 根目錄在 ../..）
  let leanaiRoot : System.FilePath := "../.."
  let files ← collectLeanFiles leanaiRoot
  let mut blocks : Array String := #[]
  for f in files do
    let text ← IO.FS.readFile f
    for b in cleanBlocks text do
      blocks := blocks.push b
  blocks ← shuffle rng blocks
  let mut realBytes := 0
  let mut realCount := 0
  for b in blocks do
    if realBytes ≥ 20000 then break
    pretrain := pretrain.push b
    realBytes := realBytes + b.length
    realCount := realCount + 1
  pretrain ← shuffle rng pretrain
  let pretrainText := String.intercalate ("\n" ++ sep ++ "\n") pretrain.toList ++ "\n" ++ sep ++ "\n"
  IO.FS.createDirAll "../../data/corpus"
  IO.FS.writeFile "../../data/corpus/lean-pretrain.txt" pretrainText
  -- 微調範例
  let mut finetune : Array String := #[]
  for _ in [0:650] do
    finetune := finetune.push (← genFinetune rng)
  finetune ← shuffle rng finetune
  let finetuneText := String.intercalate ("\n" ++ sep ++ "\n") finetune.toList ++ "\n" ++ sep ++ "\n"
  IO.FS.writeFile "../../data/corpus/lean-finetune.txt" finetuneText
  -- 統計
  let allChars := (pretrainText ++ finetuneText).toList
  let vocab := allChars.eraseDups
  IO.println s!"leanai .lean files scanned: {files.size}, clean blocks kept: {realCount} ({realBytes} chars)"
  IO.println s!"pretrain: {pretrain.size} docs, {pretrainText.length} chars"
  IO.println s!"finetune: {finetune.size} examples, {finetuneText.length} chars"
  IO.println s!"vocab size (both corpora): {vocab.length}"

end DataGen

def main : IO Unit := DataGen.main
