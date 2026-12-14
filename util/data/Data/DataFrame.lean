import Tensor.Core

/-! # DataFrame：pandas 風格的型別化表格

對齊 pandas 的核心操作：CSV/TSV 讀寫、選欄、篩選、排序、groupby 聚合、
join、describe 統計摘要、缺值處理。與 pandas 的主要差異（刻意設計）：

- **缺值是 `Option` 的 `none`**，不是 NaN。整數欄位可以有缺值而不必
  升級成浮點；顯示為 `<NA>`，CSV 輸出為空欄位。
- **欄位是型別化的**（`Column.float/int/string/bool`），一欄一型別，
  建構時檢查等長與欄位名不重複。
- 會失敗的操作（欄位不存在、型別不合）回傳 `Except String`，
  不丟例外；IO 版本（`readCSV`）才轉成 `IO` 例外。
- groupby 預設丟棄 key 為缺值的列（同 pandas `dropna=True`）；
  join 時缺值 key 永不配對（同 SQL；pandas merge 會配對 NaN，此處不同）。

落點：`data/Data/DataFrame.lean`（`Data` 函式庫，srcDir `data`）。
相依只有 `Tensor.Core`（`toMatrix` 用）；統計量（describe/聚合）內部計算，
公式對齊 pandas/numpy 預設（std 用 ddof=1、四分位數線性插值）。 -/

namespace Data

/-- 一個儲存格的值（帶型別標籤；`none` 為缺值）。 -/
inductive Cell
  | float (x : Option Float)
  | int (x : Option Int)
  | string (x : Option String)
  | bool (x : Option Bool)
deriving Repr, BEq, Inhabited

/-- 型別化欄位：一欄一個型別，缺值為 `none`。 -/
inductive Column
  | float (xs : Array (Option Float))
  | int (xs : Array (Option Int))
  | string (xs : Array (Option String))
  | bool (xs : Array (Option Bool))
deriving Repr, BEq, Inhabited

namespace Column

/-- 欄位長度（列數）。 -/
def length : Column → Nat
  | .float xs => xs.size
  | .int xs => xs.size
  | .string xs => xs.size
  | .bool xs => xs.size

/-- 型別名稱（對齊 pandas dtype 的簡稱）。 -/
def dtype : Column → String
  | .float _ => "float64"
  | .int _ => "int64"
  | .string _ => "object"
  | .bool _ => "bool"

/-- 是否為數值欄位（float/int）。 -/
def isNumeric : Column → Bool
  | .float _ => true
  | .int _ => true
  | _ => false

/-- 第 i 個儲存格（越界回傳對應型別的缺值）。 -/
def cell (c : Column) (i : Nat) : Cell :=
  match c with
  | .float xs => .float (xs[i]?.join)
  | .int xs => .int (xs[i]?.join)
  | .string xs => .string (xs[i]?.join)
  | .bool xs => .bool (xs[i]?.join)

/-- 缺值個數。 -/
def naCount : Column → Nat
  | .float xs => xs.foldl (fun n x => if x.isNone then n + 1 else n) 0
  | .int xs => xs.foldl (fun n x => if x.isNone then n + 1 else n) 0
  | .string xs => xs.foldl (fun n x => if x.isNone then n + 1 else n) 0
  | .bool xs => xs.foldl (fun n x => if x.isNone then n + 1 else n) 0

/-- 依索引取列（重排/篩選的底層操作）。 -/
def take (c : Column) (idx : Array Nat) : Column :=
  match c with
  | .float xs => .float (idx.map fun i => xs[i]?.join)
  | .int xs => .int (idx.map fun i => xs[i]?.join)
  | .string xs => .string (idx.map fun i => xs[i]?.join)
  | .bool xs => .bool (idx.map fun i => xs[i]?.join)

/-- 取連續區間 [lo, hi)。 -/
def slice (c : Column) (lo hi : Nat) : Column :=
  match c with
  | .float xs => .float (xs.extract lo hi)
  | .int xs => .int (xs.extract lo hi)
  | .string xs => .string (xs.extract lo hi)
  | .bool xs => .bool (xs.extract lo hi)

/-- 數值欄位轉成 `Array (Option Float)`（int 升級為 float）；非數值回傳 none。 -/
def toFloats? : Column → Option (Array (Option Float))
  | .float xs => some xs
  | .int xs => some (xs.map fun x => x.map Float.ofInt)
  | _ => none

/-- 由同型別的 Cell 陣列組回欄位（型別不符的 cell 視為缺值）。 -/
def ofCells (proto : Column) (cells : Array Cell) : Column :=
  match proto with
  | .float _ => .float (cells.map fun c => match c with | .float x => x | _ => none)
  | .int _ => .int (cells.map fun c => match c with | .int x => x | _ => none)
  | .string _ => .string (cells.map fun c => match c with | .string x => x | _ => none)
  | .bool _ => .bool (cells.map fun c => match c with | .bool x => x | _ => none)

/-- 同型別的缺值 cell。 -/
def noneCell : Column → Cell
  | .float _ => .float none
  | .int _ => .int none
  | .string _ => .string none
  | .bool _ => .bool none

end Column

/-- 資料框：欄位名與型別化欄位的陣列。所有欄位等長、欄位名不重複
    （由 `ofColumns`/`parseCSV` 等建構函式保證；直接用結構字面值
    建構時請自行維持此不變量）。 -/
structure DataFrame where
  cols : Array (String × Column)
deriving Repr, BEq, Inhabited

namespace DataFrame

/-- 空資料框（無欄位、無列）。 -/
def empty : DataFrame := ⟨#[]⟩

/-- 由欄位建構，檢查等長與欄位名不重複。 -/
def ofColumns (cols : Array (String × Column)) : Except String DataFrame := do
  let names := cols.map Prod.fst
  for i in [0:names.size] do
    for j in [i+1:names.size] do
      if names[i]! == names[j]! then
        throw s!"欄位名重複：{names[i]!}"
  match cols[0]? with
  | none => return ⟨cols⟩
  | some (_, c0) =>
    for (name, c) in cols do
      if c.length != c0.length then
        throw s!"欄位長度不一致：{name} 有 {c.length} 列，預期 {c0.length} 列"
    return ⟨cols⟩

/-- 列數。 -/
def nrows (df : DataFrame) : Nat :=
  match df.cols[0]? with
  | some (_, c) => c.length
  | none => 0

/-- 欄位數。 -/
def ncols (df : DataFrame) : Nat := df.cols.size

/-- (列數, 欄位數)，對齊 pandas `df.shape`。 -/
def shape (df : DataFrame) : Nat × Nat := (df.nrows, df.ncols)

/-- 欄位名（依序）。 -/
def columns (df : DataFrame) : Array String := df.cols.map Prod.fst

/-- 各欄位的 (名稱, 型別) 對。 -/
def dtypes (df : DataFrame) : Array (String × String) :=
  df.cols.map fun (n, c) => (n, c.dtype)

/-- 依名稱取欄位。 -/
def column (df : DataFrame) (name : String) : Option Column :=
  (df.cols.find? fun (n, _) => n == name).map Prod.snd

/-- 欄位索引。 -/
def colIndex? (df : DataFrame) (name : String) : Option Nat :=
  (df.cols.findIdx? fun (n, _) => n == name)

/-- 取 float 欄位的值陣列（int 欄位升級；不存在或非數值回傳 none）。 -/
def getFloatCol (df : DataFrame) (name : String) : Option (Array (Option Float)) :=
  (df.column name).bind Column.toFloats?

/-- 取 int 欄位的值陣列。 -/
def getIntCol (df : DataFrame) (name : String) : Option (Array (Option Int)) :=
  match df.column name with
  | some (.int xs) => some xs
  | _ => none

/-- 取 string 欄位的值陣列。 -/
def getStringCol (df : DataFrame) (name : String) : Option (Array (Option String)) :=
  match df.column name with
  | some (.string xs) => some xs
  | _ => none

/-- 取 bool 欄位的值陣列。 -/
def getBoolCol (df : DataFrame) (name : String) : Option (Array (Option Bool)) :=
  match df.column name with
  | some (.bool xs) => some xs
  | _ => none

/-- 選取指定欄位（依給定順序）；欄位不存在時報錯。 -/
def select (df : DataFrame) (names : List String) : Except String DataFrame := do
  let mut out : Array (String × Column) := #[]
  for name in names do
    match df.column name with
    | some c => out := out.push (name, c)
    | none => throw s!"欄位不存在：{name}"
  ofColumns out

/-- 移除指定欄位；欄位不存在時報錯。 -/
def drop (df : DataFrame) (names : List String) : Except String DataFrame := do
  for name in names do
    if (df.column name).isNone then throw s!"欄位不存在：{name}"
  return ⟨df.cols.filter fun (n, _) => !names.contains n⟩

/-- 前 n 列。 -/
def head (df : DataFrame) (n : Nat := 5) : DataFrame :=
  ⟨df.cols.map fun (name, c) => (name, c.slice 0 n)⟩

/-- 後 n 列。 -/
def tail (df : DataFrame) (n : Nat := 5) : DataFrame :=
  let lo := df.nrows - n
  ⟨df.cols.map fun (name, c) => (name, c.slice lo df.nrows)⟩

/-- 各欄位缺值個數。 -/
def naCounts (df : DataFrame) : Array (String × Nat) :=
  df.cols.map fun (n, c) => (n, c.naCount)

end DataFrame

/-- 一列的檢視（指向原資料框的第 idx 列），供 `filter` 謂詞使用。 -/
structure Row where
  df : DataFrame
  idx : Nat

namespace Row

/-- 取儲存格。 -/
def get (r : Row) (name : String) : Option Cell :=
  (r.df.column name).map fun c => c.cell r.idx

/-- 取數值（float/int 欄位皆可）；缺值或型別不符回傳 none。 -/
def getFloat (r : Row) (name : String) : Option Float :=
  match r.get name with
  | some (.float x) => x
  | some (.int x) => x.map Float.ofInt
  | _ => none

/-- 取整數（僅 int 欄位）。 -/
def getInt (r : Row) (name : String) : Option Int :=
  match r.get name with
  | some (.int x) => x
  | _ => none

/-- 取字串（僅 string 欄位）。 -/
def getString (r : Row) (name : String) : Option String :=
  match r.get name with
  | some (.string x) => x
  | _ => none

/-- 取布林（僅 bool 欄位）。 -/
def getBool (r : Row) (name : String) : Option Bool :=
  match r.get name with
  | some (.bool x) => x
  | _ => none

end Row

namespace Cell

/-- 是否為缺值。 -/
def isNone : Cell → Bool
  | .float x => x.isNone
  | .int x => x.isNone
  | .string x => x.isNone
  | .bool x => x.isNone

/-- 數值檢視（float/int）。 -/
def toFloat? : Cell → Option Float
  | .float x => x
  | .int x => x.map Float.ofInt
  | _ => none

/-- 分組/配對用的身分鍵；缺值回傳 none（不分組、不配對）。
    float 用位元表示，確保不同值不碰撞。 -/
def key? : Cell → Option String
  | .float (some x) => some ("f" ++ toString x.toBits)
  | .int (some x) => some ("i" ++ toString x)
  | .string (some x) => some ("s" ++ x)
  | .bool (some x) => some (if x then "b1" else "b0")
  | _ => none

end Cell

/-! ## 數字格式化與解析

Lean core 的 `Float.toString` 是固定 6 位小數（`5.100000`），
`String.toFloat?` 不存在，故自備：`fmtFloat`（CSV 輸出，最多 10 位
小數去尾零）、`fmtSig`（表格顯示，6 位有效數字）、`parseFloat?`
（十進位，含指數與 inf/NaN）。 -/

/-- 去頭尾空白（Lean core 無 String.trim）。 -/
def trimStr (s : String) : String :=
  let isSpace (c : Char) : Bool := c == ' ' || c == '\t' || c == '\r' || c == '\n'
  String.ofList ((s.toList.dropWhile isSpace).reverse.dropWhile isSpace).reverse

/-- 去除小數字串尾零與尾隨小數點。 -/
private def trimFracZeros (s : String) : String :=
  let cs := s.toList.reverse.dropWhile (· == '0')
  let cs := if cs.head? == some '.' then cs.tail else cs
  String.ofList cs.reverse

/-- 非負有限浮點數的定點表示（最多 10 位小數，四捨五入、去尾零）。 -/
private def fmtFixed (ax : Float) : String := Id.run do
  let intPart := ax.floor
  let mut frac := ax - intPart
  let mut digits : Array Nat := #[]
  for _ in [0:11] do
    frac := frac * 10
    let d := frac.floor
    digits := digits.push d.toUInt64.toNat
    frac := frac - d
  -- 第 11 位四捨五入進位到前 10 位
  let mut intVal := intPart.toUInt64.toNat
  if digits[10]! >= 5 then
    let mut i := 10
    let mut carry := true
    while carry && i > 0 do
      i := i - 1
      if digits[i]! == 9 then
        digits := digits.set! i 0
      else
        digits := digits.set! i (digits[i]! + 1)
        carry := false
    if carry then intVal := intVal + 1
  let fracStr := String.ofList ((digits.extract 0 10).toList.map
    fun d => Char.ofNat (d + 48))
  trimFracZeros (toString intVal ++ "." ++ fracStr)

/-- 浮點數格式化（CSV/一般輸出）：定點或科學記號，去尾零。 -/
def fmtFloat (x : Float) : String :=
  if x.isNaN then "NaN"
  else if x.isInf then (if x > 0 then "inf" else "-inf")
  else if x == 0 then "0"
  else
    let sign := if x < 0 then "-" else ""
    let ax := x.abs
    if ax >= 1e-4 && ax < 1e15 then
      sign ++ fmtFixed ax
    else
      let exp := (Float.log ax / Float.log 10).floor
      let mant := ax / Float.pow 10 exp
      -- mant 可能因誤差落在 [0.999…, 10)，正規化
      let (mant, exp) := if mant >= 10 then (mant / 10, exp + 1)
        else if mant < 1 then (mant * 10, exp - 1) else (mant, exp)
      sign ++ fmtFixed mant ++ "e" ++ toString exp.toInt64.toInt

/-- 有效數字格式化（表格顯示用，預設 6 位，對齊 pandas repr）。 -/
def fmtSig (x : Float) (sig : Nat := 6) : String :=
  if x == 0 || x.isNaN || x.isInf then fmtFloat x
  else
    let exp := (Float.log x.abs / Float.log 10).floor
    let scale := Float.pow 10 (sig.toFloat - 1 - exp)
    fmtFloat ((x * scale).round / scale)

/-- 解析十進位浮點數（`3.14`、`-2.5e3`、`.5`、`5.`、`inf`、`NaN`）。
    長小數的最後位可能與正確捨入差 1 ulp（CSV 資料無礙）。 -/
def parseFloat? (s : String) : Option Float :=
  let t := trimStr s
  if t == "inf" || t == "+inf" || t == "Infinity" then some (1.0 / 0.0)
  else if t == "-inf" || t == "-Infinity" then some (-1.0 / 0.0)
  else if t == "NaN" || t == "nan" then some (0.0 / 0.0)
  else
    let neg := t.startsWith "-"
    let body := if neg || t.startsWith "+" then String.ofList (t.toList.drop 1) else t
    let (mant, expo) := match body.splitOn "e" with
      | [m] => (m, some (0 : Int))
      | [m, e] => (m, e.toInt?)
      | _ => match body.splitOn "E" with
        | [m, e] => (m, e.toInt?)
        | _ => ("", none)
    let dp := mant.splitOn "."
    let ip := dp.headD ""
    let fp := if dp.length == 2 then dp[1]! else ""
    let iv := if ip.isEmpty then some 0 else ip.toNat?
    let fv := if fp.isEmpty then some 0 else fp.toNat?
    if mant.isEmpty || dp.length > 2 || (ip.isEmpty && fp.isEmpty) then none
    else match iv, fv, expo with
      | some i, some f, some ev =>
        let v := (Float.ofNat i + Float.ofNat f / Float.pow 10.0 fp.length.toFloat)
          * Float.pow 10.0 (Float.ofInt ev)
        some (if neg then -v else v)
      | _, _, _ => none

namespace Cell

/-- 顯示字串（表格用）：缺值 `<NA>`，float 用 6 位有效數字。 -/
def display : Cell → String
  | .float (some x) => fmtSig x
  | .int (some x) => toString x
  | .string (some x) => x
  | .bool (some x) => if x then "true" else "false"
  | _ => "<NA>"

/-- CSV 欄位字串（未加引號）：缺值為空字串。 -/
def toCSVField : Cell → String
  | .float (some x) => fmtFloat x
  | .int (some x) => toString x
  | .string (some x) => x
  | .bool (some x) => if x then "true" else "false"
  | _ => ""

end Cell

namespace DataFrame

/-- 第 i 列的檢視。 -/
def row (df : DataFrame) (i : Nat) : Row := ⟨df, i⟩

/-- 依謂詞篩選列（保持原順序）。例：
    `df.filter fun r => (r.getFloat "sepal_length").getD 0 > 5.0` -/
def filter (df : DataFrame) (p : Row → Bool) : DataFrame :=
  let idx := (Array.range df.nrows).filter fun i => p ⟨df, i⟩
  ⟨df.cols.map fun (name, c) => (name, c.take idx)⟩

/-- 移除含任一缺值的列。 -/
def dropNA (df : DataFrame) : DataFrame :=
  df.filter fun r => df.cols.all fun (name, _) =>
    match r.get name with
    | some cell => !cell.isNone
    | none => false

/-- 以常數填補數值欄位的缺值。int 欄位若有缺值會升級為 float 欄位
    （同 pandas）；無缺值的欄位不動。 -/
def fillNA (df : DataFrame) (v : Float) : DataFrame :=
  ⟨df.cols.map fun (name, c) =>
    match c with
    | .float xs => (name, .float (xs.map fun x => x.getD v |> some))
    | .int xs =>
      if xs.any Option.isNone then
        (name, .float (xs.map fun x => some ((x.map Float.ofInt).getD v)))
      else (name, c)
    | _ => (name, c)⟩

/-- 填補單一欄位的缺值（型別須與欄位相符）。 -/
def fillNACol (df : DataFrame) (name : String) (value : Cell) :
    Except String DataFrame := do
  match df.column name with
  | none => throw s!"欄位不存在：{name}"
  | some c =>
    let typeOk := match c, value with
      | .float _, .float _ => true
      | .int _, .int _ => true
      | .string _, .string _ => true
      | .bool _, .bool _ => true
      | _, _ => false
    if !typeOk then throw s!"填補值型別與欄位 {name}（{c.dtype}）不符"
    let cells := (Array.range c.length).map fun i =>
      let cell := c.cell i
      if cell.isNone then value else cell
    return ⟨df.cols.map fun (n, col) =>
      if n == name then (n, Column.ofCells c cells) else (n, col)⟩

/-- 儲存格比較：回傳 -1/0/1；缺值永遠排最後（不論升降冪）。 -/
private def cmpCell (asc : Bool) (a b : Cell) : Int :=
  if a.isNone && b.isNone then 0
  else if a.isNone then 1
  else if b.isNone then -1
  else
    let base : Int := match a, b with
      | .float (some x), .float (some y) => if x < y then -1 else if x > y then 1 else 0
      | .int (some x), .int (some y) => if x < y then -1 else if x > y then 1 else 0
      | .string (some x), .string (some y) => if x < y then -1 else if x > y then 1 else 0
      | .bool (some x), .bool (some y) =>
        if x == y then 0 else if !x then -1 else 1
      | _, _ => 0
    if asc then base else -base

/-- 依欄位排序（穩定排序；缺值排最後）。 -/
def sortBy (df : DataFrame) (name : String) (ascending : Bool := true) :
    Except String DataFrame := do
  match df.column name with
  | none => throw s!"欄位不存在：{name}"
  | some c =>
    let idx := (Array.range df.nrows).qsort fun i j =>
      let cmp := cmpCell ascending (c.cell i) (c.cell j)
      cmp < 0 || (cmp == 0 && i < j)
    return ⟨df.cols.map fun (n, col) => (n, col.take idx)⟩

/-! ## groupby 聚合 -/

/-- 聚合函數。 -/
inductive Agg
  | sum | mean | count | min | max | std
deriving Repr, BEq, Inhabited

/-- 聚合函數名稱（結果欄位命名用）。 -/
def Agg.name : Agg → String
  | .sum => "sum"
  | .mean => "mean"
  | .count => "count"
  | .min => "min"
  | .max => "max"
  | .std => "std"

/-- 分組檢視（`df.groupBy key` 的結果，接 `.agg [...]`）。 -/
structure GroupBy where
  df : DataFrame
  key : String

/-- 依 key 欄位分組。 -/
def groupBy (df : DataFrame) (key : String) : Except String GroupBy :=
  if (df.column key).isSome then .ok ⟨df, key⟩
  else .error s!"欄位不存在：{key}"

/-- 單一聚合計算：對 idx 列的 col 欄位套用 agg，回傳結果欄位型別原型與值。
    聚合跳過缺值；count 計非缺值個數；sum 全缺值為 0；
    mean/std 無可用值為缺值；std 為樣本標準差（ddof=1），
    可用值少於 2 個為缺值。sum/min/max 對 int 欄位保持 int；
    min/max 亦支援 string 欄位。 -/
private def aggColumn (col : Column) (agg : Agg)
    (groups : Array (Array Nat)) : Except String Column := do
  match agg with
  | .count =>
    return .int (groups.map fun idx =>
      some (Int.ofNat (idx.foldl (fun n i =>
        if (col.cell i).isNone then n else n + 1) 0)))
  | .min | .max =>
    match col with
    | .string xs =>
      return .string (groups.map fun idx =>
        let vals := idx.filterMap fun i => xs[i]?.join
        if vals.isEmpty then none
        else some (vals.foldl (fun a b =>
          if agg == .min then (if b < a then b else a)
          else (if b > a then b else a)) vals[0]!))
    | .int xs =>
      return .int (groups.map fun idx =>
        let vals := idx.filterMap fun i => xs[i]?.join
        if vals.isEmpty then none
        else some (vals.foldl (fun a b =>
          if agg == .min then (if b < a then b else a)
          else (if b > a then b else a)) vals[0]!))
    | .float xs =>
      return .float (groups.map fun idx =>
        let vals := idx.filterMap fun i => xs[i]?.join
        if vals.isEmpty then none
        else some (vals.foldl (fun a b =>
          if agg == .min then (if b < a then b else a)
          else (if b > a then b else a)) vals[0]!))
    | .bool _ => throw "min/max 不支援 bool 欄位"
  | .sum | .mean | .std =>
    match col.toFloats? with
    | none => throw s!"{agg.name} 需要數值欄位，收到 {col.dtype}"
    | some xs =>
      let perGroup : Array (Array Float) := groups.map fun idx =>
        idx.filterMap fun i => xs[i]?.join
      match agg with
      | .sum =>
        match col with
        | .int ixs =>
          return .int (groups.map fun idx =>
            some (idx.foldl (fun s i => s + (ixs[i]?.join).getD 0) 0))
        | _ =>
          return .float (perGroup.map fun vals =>
            some (vals.foldl (· + ·) 0.0))
      | .mean =>
        return .float (perGroup.map fun vals =>
          if vals.isEmpty then none
          else some (vals.foldl (· + ·) 0.0 / vals.size.toFloat))
      | _ => -- std
        return .float (perGroup.map fun vals =>
          if vals.size < 2 then none
          else
            let m := vals.foldl (· + ·) 0.0 / vals.size.toFloat
            let ss := vals.foldl (fun s x => s + (x - m) * (x - m)) 0.0
            some (Float.sqrt (ss / (vals.size - 1).toFloat)))

/-- 執行聚合：`g.agg [("sepal_length", .mean), ...]`。
    結果第一欄為 key（保持原型別與首次出現順序；key 缺值的列被丟棄），
    其後依 specs 順序。結果欄位名：該欄位在 specs 只出現一次時用原名，
    多次時用 `欄位_聚合`（如 `x_mean`、`x_std`）。 -/
def GroupBy.agg (g : GroupBy) (specs : List (String × Agg)) :
    Except String DataFrame := do
  let keyCol ← match g.df.column g.key with
    | some c => pure c
    | none => throw s!"欄位不存在：{g.key}"
  -- 分組：(身分鍵, key cell, 列索引)，保持首次出現順序
  let mut groups : Array (String × Cell × Array Nat) := #[]
  for i in [0:g.df.nrows] do
    let cell := keyCol.cell i
    match cell.key? with
    | none => pure ()
    | some k =>
      match groups.findIdx? fun (gk, _, _) => gk == k with
      | some gi =>
        let (gk, gc, idx) := groups[gi]!
        groups := groups.set! gi (gk, gc, idx.push i)
      | none => groups := groups.push (k, cell, #[i])
  let groupIdx := groups.map fun (_, _, idx) => idx
  let keyOut := Column.ofCells keyCol (groups.map fun (_, cell, _) => cell)
  let mut out : Array (String × Column) := #[(g.key, keyOut)]
  for (name, agg) in specs do
    let col ← match g.df.column name with
      | some c => pure c
      | none => throw s!"欄位不存在：{name}"
    let result ← aggColumn col agg groupIdx
    let occurrences := specs.countP fun (n, _) => n == name
    let outName := if occurrences == 1 then name else name ++ "_" ++ agg.name
    out := out.push (outName, result)
  ofColumns out

/-! ## join -/

/-- join 方式。 -/
inductive JoinHow
  | inner | left
deriving Repr, BEq, Inhabited

/-- 依 key 欄位合併兩個資料框（對齊 pandas `merge`）。
    key 欄位須存在於兩邊且型別相同；缺值 key 永不配對。
    結果欄位順序：左邊全部欄位，其後右邊非 key 欄位；
    同名非 key 欄位加 `_x`（左）/`_y`（右）後綴（同 pandas）。
    left join 未配對的右邊欄位填缺值。 -/
def join (df other : DataFrame) (key : String) (how : JoinHow := .inner) :
    Except String DataFrame := do
  let lkey ← match df.column key with
    | some c => pure c
    | none => throw s!"左邊欄位不存在：{key}"
  let rkey ← match other.column key with
    | some c => pure c
    | none => throw s!"右邊欄位不存在：{key}"
  if lkey.dtype != rkey.dtype then
    throw s!"key 欄位型別不一致：左 {lkey.dtype}、右 {rkey.dtype}"
  -- 右邊 key 索引：身分鍵 → 列索引陣列
  let mut rindex : Array (String × Array Nat) := #[]
  for j in [0:other.nrows] do
    match (rkey.cell j).key? with
    | none => pure ()
    | some k =>
      match rindex.findIdx? fun (rk, _) => rk == k with
      | some ri =>
        let (rk, idx) := rindex[ri]!
        rindex := rindex.set! ri (rk, idx.push j)
      | none => rindex := rindex.push (k, #[j])
  -- 配對列：(左列, 右列?)；left join 未配對為 none
  let mut pairs : Array (Nat × Option Nat) := #[]
  for i in [0:df.nrows] do
    let matchIdx : Array Nat := match (lkey.cell i).key? with
      | none => #[]
      | some k => ((rindex.find? fun (rk, _) => rk == k).map Prod.snd).getD #[]
    if matchIdx.isEmpty then
      if how == .left then pairs := pairs.push (i, none)
    else
      for j in matchIdx do pairs := pairs.push (i, some j)
  let rightCols := other.cols.filter fun (n, _) => n != key
  let dupNames := df.columns.filter fun n =>
    n != key && (rightCols.any fun (rn, _) => rn == n)
  let mut out : Array (String × Column) := #[]
  for (name, col) in df.cols do
    let outName := if dupNames.contains name then name ++ "_x" else name
    out := out.push (outName, col.take (pairs.map Prod.fst))
  for (name, col) in rightCols do
    let outName := if dupNames.contains name then name ++ "_y" else name
    let cells := pairs.map fun (_, j) =>
      match j with
      | some j => col.cell j
      | none => col.noneCell
    out := out.push (outName, Column.ofCells col cells)
  ofColumns out

/-! ## describe 統計摘要 -/

/-- 線性插值分位數（對齊 numpy/pandas 預設 method=linear）。 -/
private def quantile (sorted : Array Float) (p : Float) : Float :=
  if sorted.isEmpty then 0.0 / 0.0
  else
    let pos := p * (sorted.size - 1).toFloat
    let lo := pos.floor.toUInt64.toNat
    let hi := if lo + 1 < sorted.size then lo + 1 else lo
    let frac := pos - lo.toFloat
    sorted[lo]! + frac * (sorted[hi]! - sorted[lo]!)

/-- 統計摘要（對齊 pandas `df.describe()`）：只含數值欄位，
    列為 count/mean/std/min/25%/50%/75%/max，放在 `stat` 欄位。
    count 為非缺值個數（float 表示，同 pandas）；
    std 為樣本標準差（ddof=1），可用值少於 2 個為缺值。
    無數值欄位時只回傳 stat 欄位。 -/
def describe (df : DataFrame) : DataFrame := Id.run do
  let stats := #["count", "mean", "std", "min", "25%", "50%", "75%", "max"]
  let mut out : Array (String × Column) :=
    #[("stat", .string (stats.map some))]
  for (name, col) in df.cols do
    match col.toFloats? with
    | none => pure ()
    | some xs =>
      let vals := (xs.filterMap id).qsort (· < ·)
      let n := vals.size
      let mean := if n == 0 then none
        else some (vals.foldl (· + ·) 0.0 / n.toFloat)
      let std := if n < 2 then none
        else
          let m := mean.getD 0
          some (Float.sqrt
            (vals.foldl (fun s x => s + (x - m) * (x - m)) 0.0 / (n - 1).toFloat))
      let q (p : Float) : Option Float :=
        if n == 0 then none else some (quantile vals p)
      out := out.push (name, .float #[
        some n.toFloat, mean, std,
        if n == 0 then none else some vals[0]!,
        q 0.25, q 0.5, q 0.75,
        if n == 0 then none else some vals[n-1]!])
  ⟨out⟩

/-! ## 轉換為矩陣（ml 輸入） -/

/-- 數值欄位轉成列陣列（對齊 ml 的 `Dataset.X` 形狀）。
    非數值欄位或缺值時報錯。 -/
def toFloatRows (df : DataFrame) : Except String (Array (Array Float)) := do
  let mut colsF : Array (Array (Option Float)) := #[]
  for (name, col) in df.cols do
    match col.toFloats? with
    | some xs => colsF := colsF.push xs
    | none => throw s!"欄位 {name} 非數值（{col.dtype}），無法轉矩陣"
  let mut rows : Array (Array Float) := #[]
  for i in [0:df.nrows] do
    let mut row : Array Float := #[]
    for xs in colsF do
      match xs[i]?.join with
      | some v => row := row.push v
      | none => throw s!"第 {i} 列有缺值，無法轉矩陣（先 dropNA/fillNA）"
    rows := rows.push row
  return rows

/-- 數值欄位轉成 `Tensor.NDArray Float`（shape = #[列數, 欄位數]，
    row-major）。非數值欄位或缺值時報錯。 -/
def toMatrix (df : DataFrame) : Except String (Tensor.NDArray Float) := do
  let rows ← df.toFloatRows
  return { shape := #[df.nrows, df.ncols],
           data := rows.foldl (· ++ ·) #[] }

/-! ## CSV / TSV -/

/-- CSV 分詞：回傳列的陣列，每列是 (欄位字串, 是否曾加引號) 陣列。
    支援引號內含分隔符/換行/`""` 跳脫；`\r\n` 視為換行。 -/
private partial def tokenizeCSV (s : String) (sep : Char) :
    Array (Array (String × Bool)) :=
  go s.toList false [] [] [] false
where
  go : List Char → Bool → List Char → List (String × Bool) →
      List (Array (String × Bool)) → Bool → Array (Array (String × Bool))
    | [], _, field, fields, rows, quoted =>
      let rows := if field.isEmpty && fields.isEmpty then rows
        else ((fields.reverse ++
            [(String.ofList field.reverse, quoted)]).toArray :: rows)
      rows.reverse.toArray
    | '"' :: '"' :: rest, true, field, fields, rows, quoted =>
      go rest true ('"' :: field) fields rows quoted
    | '"' :: rest, true, field, fields, rows, quoted =>
      go rest false field fields rows quoted
    | c :: rest, true, field, fields, rows, quoted =>
      go rest true (c :: field) fields rows quoted
    | '"' :: rest, false, [], fields, rows, _ =>
      go rest true [] fields rows true
    | c :: rest, false, field, fields, rows, quoted =>
      if c == sep then
        go rest false [] ((String.ofList field.reverse, quoted) :: fields) rows false
      else if c == '\n' then
        let row := (fields.reverse ++
          [(String.ofList field.reverse, quoted)]).toArray
        go rest false [] [] (row :: rows) false
      else if c == '\r' then
        go rest false field fields rows quoted
      else
        go rest false (c :: field) fields rows quoted

/-- 欄位原始字串正規化：未加引號者去頭尾空白。 -/
private def fieldValue (f : String × Bool) : String :=
  if f.2 then f.1 else trimStr f.1

private def isBoolStr (s : String) : Bool :=
  s == "true" || s == "false" || s == "True" || s == "False"

private def parseBoolStr (s : String) : Bool :=
  s == "true" || s == "True"

/-- 由一欄的原始字串推斷型別並建欄位：int → float → bool → string；
    空字串為缺值。全空欄位推斷為 string。 -/
private def inferColumn (vals : Array String) : Column :=
  let present := vals.filter fun v => !v.isEmpty
  if !present.isEmpty && present.all fun v => v.toInt?.isSome then
    .int (vals.map fun v => if v.isEmpty then none else v.toInt?)
  else if !present.isEmpty && present.all fun v => (parseFloat? v).isSome then
    .float (vals.map fun v => if v.isEmpty then none else parseFloat? v)
  else if !present.isEmpty && present.all isBoolStr then
    .bool (vals.map fun v =>
      if v.isEmpty then none else some (parseBoolStr v))
  else
    .string (vals.map fun v => if v.isEmpty then none else some v)

/-- 解析 CSV 字串（第一列為欄位名）。空行跳過；欄位數不一致報錯；
    未加引號的欄位去頭尾空白；空欄位為缺值。 -/
def parseCSV (s : String) (sep : Char := ',') : Except String DataFrame := do
  let raw := tokenizeCSV s sep
  -- 跳過空行（單一空欄位）
  let rows := raw.filter fun r =>
    !(r.size == 1 && (fieldValue r[0]!).isEmpty)
  match rows[0]? with
  | none => throw "CSV 為空（無欄位名列）"
  | some header =>
    let names := header.map fieldValue
    let dataRows := rows.extract 1 rows.size
    for i in [0:dataRows.size] do
      if dataRows[i]!.size != names.size then
        throw s!"CSV 第 {i + 2} 列有 {dataRows[i]!.size} 個欄位，預期 {names.size} 個"
    let mut cols : Array (String × Column) := #[]
    for j in [0:names.size] do
      let vals := dataRows.map fun r => fieldValue r[j]!
      cols := cols.push (names[j]!, inferColumn vals)
    ofColumns cols

/-- 解析 TSV 字串。 -/
def parseTSV (s : String) : Except String DataFrame := parseCSV s '\t'

/-- 讀取 CSV 檔。 -/
def readCSV (path : String) : IO DataFrame := do
  let content ← IO.FS.readFile path
  match parseCSV content with
  | .ok df => return df
  | .error e => throw (IO.userError s!"{path}: {e}")

/-- 讀取 TSV 檔。 -/
def readTSV (path : String) : IO DataFrame := do
  let content ← IO.FS.readFile path
  match parseTSV content with
  | .ok df => return df
  | .error e => throw (IO.userError s!"{path}: {e}")

/-- CSV 欄位加引號（需要時）。 -/
private def quoteField (sep : Char) (s : String) : String :=
  if s.contains sep || s.contains '"' || s.contains '\n' then
    "\"" ++ s.replace "\"" "\"\"" ++ "\""
  else s

/-- 輸出為 CSV 字串（缺值為空欄位；bool 為 true/false）。 -/
def toCSV (df : DataFrame) (sep : Char := ',') : String := Id.run do
  let sepStr := String.singleton sep
  let mut lines : Array String :=
    #[String.intercalate sepStr (df.columns.toList.map (quoteField sep))]
  for i in [0:df.nrows] do
    let fields := df.cols.map fun (_, c) =>
      quoteField sep (c.cell i).toCSVField
    lines := lines.push (String.intercalate sepStr fields.toList)
  String.intercalate "\n" lines.toList ++ "\n"

/-- 寫入 CSV 檔。 -/
def writeCSV (df : DataFrame) (path : String) : IO Unit :=
  IO.FS.writeFile path df.toCSV

/-! ## 表格顯示 -/

/-- 截斷過長字串（顯示寬度以字元數計，CJK 寬度近似）。 -/
private def truncStr (s : String) (maxW : Nat) : String :=
  if s.length <= maxW then s
  else String.ofList (s.toList.take (maxW - 1)) ++ "…"

private def padRight (s : String) (w : Nat) : String :=
  s ++ String.ofList (List.replicate (w - s.length) ' ')

private def padLeft (s : String) (w : Nat) : String :=
  String.ofList (List.replicate (w - s.length) ' ') ++ s

/-- pandas 風格表格字串：含列索引、欄位對齊（數值靠右、其餘靠左）、
    缺值 `<NA>`；超過 20 列時顯示前 10 列與後 5 列並附尺寸註腳。 -/
def pretty (df : DataFrame) : String := Id.run do
  if df.ncols == 0 then return "Empty DataFrame"
  let n := df.nrows
  let showIdx : Array (Option Nat) :=
    if n <= 20 then (Array.range n).map some
    else ((Array.range 10).map some) ++ #[none] ++
      ((Array.range 5).map fun k => some (n - 5 + k))
  -- 每欄顯示字串與寬度
  let mut colStrs : Array (Array String) := #[]
  let mut widths : Array Nat := #[]
  for (name, col) in df.cols do
    let strs := showIdx.map fun oi =>
      match oi with
      | some i => truncStr (col.cell i).display 24
      | none => "..."
    let w := strs.foldl (fun m s => max m s.length) (truncStr name 24).length
    colStrs := colStrs.push strs
    widths := widths.push w
  let idxW := max 1 (toString (n - 1)).length
  let mut lines : Array String := #[]
  -- 標題列
  let header := padLeft "" idxW ++ "  " ++ String.intercalate "  "
    ((df.cols.mapIdx fun j (name, col) =>
      let t := truncStr name 24
      if col.isNumeric then padLeft t widths[j]! else padRight t widths[j]!).toList)
  lines := lines.push header
  for r in [0:showIdx.size] do
    let idxStr := match showIdx[r]! with
      | some i => padLeft (toString i) idxW
      | none => padLeft "..." idxW
    let cells := df.cols.mapIdx fun j (_, col) =>
      let t := colStrs[j]![r]!
      if col.isNumeric then padLeft t widths[j]! else padRight t widths[j]!
    lines := lines.push (idxStr ++ "  " ++ String.intercalate "  " cells.toList)
  if n > 20 then
    lines := lines.push s!"\n[{n} rows x {df.ncols} columns]"
  String.intercalate "\n" lines.toList

instance : ToString DataFrame := ⟨pretty⟩

end DataFrame

end Data
