/-! # Lib.DateTime — 日期時間（Python `datetime` 式）

對應 Python 標準函式庫 `datetime` 的日常子集：`Date`、`Time`、`DateTime`、
`TimeDelta`、ISO 8601 格式化/解析、strftime/strptime 子集、Unix timestamp、
固定偏移時區（無 tz 資料庫）。

設計決定：
- 年份用 `Int`（Hinnant civil-date 演算法），不限 Python 的 1..9999；
  與 Python 對照時只用 1..9999。ISO 格式化對 0..9999 補零四位，
  其餘年份輸出帶符號的十進位（解析端也接受）。
- `TimeDelta` 內部是單一 `Int` 總微秒數；`days`/`seconds`/`microseconds`
  存取子照 Python 正規化（floor 除法，seconds 與 microseconds 非負）。
- 驗證建構子回 `Option`（Python 拋 ValueError，這裡不用例外）。
- Lean core 沒有 wall clock（只有單調時鐘 `IO.monoMsNow`），
  `nowUtc` 因此呼叫外部 `date -u +%s`（macOS/Linux 皆有），秒精度。
  這是誠實的相依，不是假造的時間。 -/

namespace Lib.DateTime

/-- 日期。欄位不保證合法；請用 `Date.mk?` 驗證建構。 -/
structure Date where
  year : Int
  month : Nat
  day : Nat
deriving BEq, DecidableEq, Repr, Inhabited

/-- 一天內的時間（微秒精度，同 Python）。 -/
structure Time where
  hour : Nat
  minute : Nat
  second : Nat
  microsecond : Nat := 0
deriving BEq, DecidableEq, Repr, Inhabited

/-- 日期 + 時間（naive，不帶時區；時區用固定偏移函數轉換）。 -/
structure DateTime where
  date : Date
  time : Time
deriving BEq, DecidableEq, Repr, Inhabited

/-- 時間長度，內部為總微秒數（可為負）。 -/
structure TimeDelta where
  micros : Int
deriving BEq, DecidableEq, Repr, Inhabited

/-- 固定時區偏移（分鐘，東為正；台北 = +480）。無 tz 資料庫、無夏令時間。 -/
structure TzOffset where
  minutes : Int
deriving BEq, DecidableEq, Repr, Inhabited

namespace TzOffset
def utc : TzOffset := ⟨0⟩
/-- 台北時間 UTC+8。 -/
def taipei : TzOffset := ⟨480⟩
end TzOffset

/-! ## 基本曆法 -/

/-- 閏年（proleptic Gregorian，同 Python）。 -/
def isLeapYear (year : Int) : Bool :=
  (year % 4 == 0) && ((year % 100 != 0) || (year % 400 == 0))

/-- 該年該月的天數；month 不在 1..12 回 0。 -/
def daysInMonth (year : Int) (month : Nat) : Nat :=
  match month with
  | 1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
  | 4 | 6 | 9 | 11 => 30
  | 2 => if isLeapYear year then 29 else 28
  | _ => 0

/-- 自 1970-01-01 起的天數（Howard Hinnant 的 days_from_civil）。 -/
def daysFromCivil (year : Int) (month day : Nat) : Int :=
  let y := if month ≤ 2 then year - 1 else year
  let era := (if y ≥ 0 then y else y - 399) / 400
  let yoe := y - era * 400                       -- [0, 399]
  let mp : Int := ((month + 9) % 12 : Nat)       -- Mar=0 .. Feb=11
  let doy := (153 * mp + 2) / 5 + (day : Int) - 1
  let doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
  era * 146097 + doe - 719468

/-- `daysFromCivil` 的反函數（Hinnant 的 civil_from_days）。 -/
def civilFromDays (z : Int) : Date :=
  let z := z + 719468
  let era := (if z ≥ 0 then z else z - 146096) / 146097
  let doe := z - era * 146097                    -- [0, 146096]
  let yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let y := yoe + era * 400
  let doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp := (5 * doy + 2) / 153                  -- Mar=0 .. Feb=11
  let d := doy - (153 * mp + 2) / 5 + 1
  let m := if mp < 10 then mp + 3 else mp - 9
  { year := if m ≤ 2 then y + 1 else y, month := m.toNat, day := d.toNat }

/-! ## Date -/

namespace Date

/-- 驗證建構：month 1..12、day 在該月範圍內（含閏年）。 -/
def mk? (year : Int) (month day : Nat) : Option Date :=
  if 1 ≤ month && month ≤ 12 && 1 ≤ day && day ≤ daysInMonth year month then
    some ⟨year, month, day⟩
  else none

def isValid (d : Date) : Bool := (mk? d.year d.month d.day).isSome

/-- 自 1970-01-01 起的天數。 -/
def toDays (d : Date) : Int := daysFromCivil d.year d.month d.day

def fromDays (n : Int) : Date := civilFromDays n

/-- Python `date.toordinal()`：0001-01-01 = 1。 -/
def toOrdinal (d : Date) : Int := d.toDays + 719163

def fromOrdinal (n : Int) : Date := civilFromDays (n - 719163)

/-- 星期幾，Mon=0 .. Sun=6（同 Python `weekday()`）。1970-01-01 是週四（3）。 -/
def weekday (d : Date) : Nat := ((d.toDays + 3) % 7).toNat

/-- 星期幾，Mon=1 .. Sun=7（同 Python `isoweekday()`）。 -/
def isoWeekday (d : Date) : Nat := d.weekday + 1

/-- 年內第幾天，1..366（strftime %j）。 -/
def dayOfYear (d : Date) : Nat :=
  (d.toDays - daysFromCivil d.year 1 1).toNat + 1

def addDays (d : Date) (n : Int) : Date := civilFromDays (d.toDays + n)

instance : Ord Date := ⟨fun a b => compare a.toDays b.toDays⟩
instance : LT Date := ⟨fun a b => compare a b = .lt⟩
instance : LE Date := ⟨fun a b => compare a b ≠ .gt⟩
instance : DecidableLT Date := fun a b => decEq (compare a b) .lt
instance : DecidableLE Date := fun a b =>
  match decEq (compare a b) .gt with
  | .isTrue h => .isFalse (fun hle => hle h)
  | .isFalse h => .isTrue h

end Date

/-! ## Time -/

namespace Time

/-- 驗證建構：hour<24、minute<60、second<60、microsecond<1000000。 -/
def mk? (hour minute second : Nat) (microsecond : Nat := 0) : Option Time :=
  if hour < 24 && minute < 60 && second < 60 && microsecond < 1000000 then
    some ⟨hour, minute, second, microsecond⟩
  else none

def isValid (t : Time) : Bool := (mk? t.hour t.minute t.second t.microsecond).isSome

/-- 自午夜起的微秒數。 -/
def toMicros (t : Time) : Int :=
  (((t.hour * 3600 + t.minute * 60 + t.second : Nat) : Int)) * 1000000 + t.microsecond

instance : Ord Time := ⟨fun a b => compare a.toMicros b.toMicros⟩
instance : LT Time := ⟨fun a b => compare a b = .lt⟩
instance : LE Time := ⟨fun a b => compare a b ≠ .gt⟩
instance : DecidableLT Time := fun a b => decEq (compare a b) .lt
instance : DecidableLE Time := fun a b =>
  match decEq (compare a b) .gt with
  | .isTrue h => .isFalse (fun hle => hle h)
  | .isFalse h => .isTrue h

end Time

/-! ## TimeDelta -/

namespace TimeDelta

def zero : TimeDelta := ⟨0⟩

def ofMicros (n : Int) : TimeDelta := ⟨n⟩
def ofMilliseconds (n : Int) : TimeDelta := ⟨n * 1000⟩
def ofSeconds (n : Int) : TimeDelta := ⟨n * 1000000⟩
def ofMinutes (n : Int) : TimeDelta := ⟨n * 60 * 1000000⟩
def ofHours (n : Int) : TimeDelta := ⟨n * 3600 * 1000000⟩
def ofDays (n : Int) : TimeDelta := ⟨n * 86400 * 1000000⟩

/-- 照 Python 的具名參數建構（皆可為負、任意組合）。 -/
def make (days hours minutes seconds milliseconds microseconds : Int := 0) : TimeDelta :=
  ⟨(((days * 24 + hours) * 60 + minutes) * 60 + seconds) * 1000000
    + milliseconds * 1000 + microseconds⟩

/-- Python 正規化的 days（floor 除法）。 -/
def days (d : TimeDelta) : Int := d.micros / (86400 * 1000000)
/-- Python 正規化的 seconds，0..86399。 -/
def seconds (d : TimeDelta) : Int := (d.micros % (86400 * 1000000)) / 1000000
/-- Python 正規化的 microseconds，0..999999。 -/
def microseconds (d : TimeDelta) : Int := d.micros % 1000000

/-- 總秒數（Float，同 Python `total_seconds()`）。 -/
def totalSeconds (d : TimeDelta) : Float := d.micros.toFloat / 1000000.0

instance : Add TimeDelta := ⟨fun a b => ⟨a.micros + b.micros⟩⟩
instance : Sub TimeDelta := ⟨fun a b => ⟨a.micros - b.micros⟩⟩
instance : Neg TimeDelta := ⟨fun a => ⟨-a.micros⟩⟩
instance : HMul TimeDelta Int TimeDelta := ⟨fun a n => ⟨a.micros * n⟩⟩
instance : HMul Int TimeDelta TimeDelta := ⟨fun n a => ⟨n * a.micros⟩⟩
instance : HMul TimeDelta Nat TimeDelta := ⟨fun a n => ⟨a.micros * n⟩⟩
instance : HMul Nat TimeDelta TimeDelta := ⟨fun n a => ⟨(n : Int) * a.micros⟩⟩
instance : Ord TimeDelta := ⟨fun a b => compare a.micros b.micros⟩
instance : LT TimeDelta := ⟨fun a b => compare a b = .lt⟩
instance : LE TimeDelta := ⟨fun a b => compare a b ≠ .gt⟩
instance : DecidableLT TimeDelta := fun a b => decEq (compare a b) .lt
instance : DecidableLE TimeDelta := fun a b =>
  match decEq (compare a b) .gt with
  | .isTrue h => .isFalse (fun hle => hle h)
  | .isFalse h => .isTrue h

/-- 近似 Python `str(timedelta)`：`1 day, 2:03:04.000005`。 -/
def toString (d : TimeDelta) : String :=
  let pad2 (n : Int) := if n < 10 then s!"0{n}" else s!"{n}"
  let h := d.seconds / 3600
  let m := (d.seconds % 3600) / 60
  let s := d.seconds % 60
  let frac := if d.microseconds == 0 then ""
    else "." ++ (String.ofList (List.replicate (6 - (s!"{d.microseconds}").length) '0'))
      ++ s!"{d.microseconds}"
  let clock := s!"{h}:{pad2 m}:{pad2 s}{frac}"
  if d.days == 0 then clock
  else s!"{d.days} day{if d.days == 1 || d.days == -1 then "" else "s"}, {clock}"

instance : ToString TimeDelta := ⟨TimeDelta.toString⟩

end TimeDelta

/-! ## Date / DateTime 算術 -/

/-- Python `date + timedelta`：只取正規化的 days（不足一天的部分捨去方向為 floor）。 -/
instance : HAdd Date TimeDelta Date := ⟨fun d td => d.addDays td.days⟩
instance : HAdd TimeDelta Date Date := ⟨fun td d => d.addDays td.days⟩
instance : HSub Date TimeDelta Date := ⟨fun d td => d.addDays (-td).days⟩
instance : HSub Date Date TimeDelta := ⟨fun a b => TimeDelta.ofDays (a.toDays - b.toDays)⟩

namespace DateTime

/-- 驗證建構。 -/
def mk? (year : Int) (month day hour minute second : Nat)
    (microsecond : Nat := 0) : Option DateTime := do
  let d ← Date.mk? year month day
  let t ← Time.mk? hour minute second microsecond
  return ⟨d, t⟩

def ofDate (d : Date) : DateTime := ⟨d, ⟨0, 0, 0, 0⟩⟩

/-- 自 1970-01-01T00:00:00 起的微秒數（naive 視為 UTC 時即 epoch 微秒）。 -/
def toMicros (dt : DateTime) : Int :=
  dt.date.toDays * 86400 * 1000000 + dt.time.toMicros

def fromMicros (n : Int) : DateTime :=
  let days := n / (86400 * 1000000)
  let rem := n % (86400 * 1000000)          -- [0, 一天)
  let secs := rem / 1000000
  { date := civilFromDays days
    time := { hour := (secs / 3600).toNat
              minute := ((secs % 3600) / 60).toNat
              second := (secs % 60).toNat
              microsecond := (rem % 1000000).toNat } }

def add (dt : DateTime) (td : TimeDelta) : DateTime := fromMicros (dt.toMicros + td.micros)

instance : Ord DateTime := ⟨fun a b => compare a.toMicros b.toMicros⟩
instance : LT DateTime := ⟨fun a b => compare a b = .lt⟩
instance : LE DateTime := ⟨fun a b => compare a b ≠ .gt⟩
instance : DecidableLT DateTime := fun a b => decEq (compare a b) .lt
instance : DecidableLE DateTime := fun a b =>
  match decEq (compare a b) .gt with
  | .isTrue h => .isFalse (fun hle => hle h)
  | .isFalse h => .isTrue h

def weekday (dt : DateTime) : Nat := dt.date.weekday

/-! ### Timestamp 與固定偏移時區 -/

/-- Unix timestamp 微秒（naive 視為 UTC）。 -/
def toTimestampMicros (dt : DateTime) : Int := dt.toMicros

/-- Unix timestamp 秒（Float，同 Python `timestamp()` 對 aware UTC 的值）。 -/
def toTimestamp (dt : DateTime) : Float := dt.toMicros.toFloat / 1000000.0

def fromTimestampMicros (n : Int) : DateTime := fromMicros n

/-- 由 Unix timestamp 秒（Float）建構 UTC DateTime，四捨五入到微秒。 -/
def fromTimestamp (ts : Float) : DateTime :=
  fromMicros (Float.round (ts * 1000000.0)).toInt64.toInt

/-- UTC → 固定偏移的牆鐘時間。 -/
def toOffset (utc : DateTime) (off : TzOffset) : DateTime :=
  utc.add (TimeDelta.ofMinutes off.minutes)

/-- 固定偏移的牆鐘時間 → UTC。 -/
def fromOffset (wall : DateTime) (off : TzOffset) : DateTime :=
  wall.add (TimeDelta.ofMinutes (-off.minutes))

end DateTime

instance : HAdd DateTime TimeDelta DateTime := ⟨DateTime.add⟩
instance : HAdd TimeDelta DateTime DateTime := ⟨fun td dt => dt.add td⟩
instance : HSub DateTime TimeDelta DateTime := ⟨fun dt td => dt.add (-td)⟩
instance : HSub DateTime DateTime TimeDelta :=
  ⟨fun a b => TimeDelta.ofMicros (a.toMicros - b.toMicros)⟩

/-! ## 格式化與解析 -/

private def pad (width : Nat) (n : Nat) : String :=
  let s := toString n
  String.ofList (List.replicate (width - s.length) '0') ++ s

private def padYear (y : Int) : String :=
  if 0 ≤ y && y ≤ 9999 then pad 4 y.toNat else toString y

def Date.toIsoString (d : Date) : String :=
  s!"{padYear d.year}-{pad 2 d.month}-{pad 2 d.day}"

def Time.toIsoString (t : Time) : String :=
  let base := s!"{pad 2 t.hour}:{pad 2 t.minute}:{pad 2 t.second}"
  if t.microsecond == 0 then base else base ++ "." ++ pad 6 t.microsecond

def DateTime.toIsoString (dt : DateTime) : String :=
  dt.date.toIsoString ++ "T" ++ dt.time.toIsoString

/-- 帶固定偏移的 ISO 8601：`2026-12-12T09:53:00+08:00`。
    輸入視為該偏移下的牆鐘時間。 -/
def DateTime.toIsoStringOffset (dt : DateTime) (off : TzOffset) : String :=
  let sign := if off.minutes < 0 then "-" else "+"
  let a := off.minutes.natAbs
  dt.toIsoString ++ sign ++ pad 2 (a / 60) ++ ":" ++ pad 2 (a % 60)

instance : ToString Date := ⟨Date.toIsoString⟩
instance : ToString Time := ⟨Time.toIsoString⟩
instance : ToString DateTime := ⟨DateTime.toIsoString⟩

private def sdrop (s : String) (n : Nat) : String := (s.drop n).toString
private def stake (s : String) (n : Nat) : String := (s.take n).toString
private def sdropRight (s : String) (n : Nat) : String :=
  stake s (s.length - n)

/-- 解析非負整數（全數字、非空）。 -/
private def parseNat? (s : String) : Option Nat :=
  if s.isEmpty || !(s.toList.all Char.isDigit) then none else s.toNat?

/-- 解析整數（可帶正負號）。 -/
private def parseInt? (s : String) : Option Int :=
  if s.startsWith "-" then (parseNat? (sdrop s 1)).map fun n => -(n : Int)
  else if s.startsWith "+" then (parseNat? (sdrop s 1)).map fun n => (n : Int)
  else (parseNat? s).map fun n => (n : Int)

/-- 解析 `YYYY-MM-DD`（年份可帶符號）。 -/
def Date.parseIso (s : String) : Option Date := do
  -- 年份可為負：先處理開頭的 '-'
  let (neg, rest) := if s.startsWith "-" then (true, sdrop s 1) else (false, s)
  match rest.splitOn "-" with
  | [ys, ms, ds] =>
    let y ← parseNat? ys
    let m ← parseNat? ms
    let d ← parseNat? ds
    Date.mk? (if neg then -(y : Int) else (y : Int)) m d
  | _ => none

/-- 解析 ISO 8601：`YYYY-MM-DD`、`YYYY-MM-DD[ T]HH:MM[:SS[.ffffff]][Z|±HH:MM]`。
    帶偏移者正規化回 UTC；無偏移者原樣回傳（naive）。 -/
def DateTime.parseIso (s : String) : Option DateTime := do
  -- 切出日期與時間（'T' 或空白分隔）
  let (dateStr, timePart) : String × Option String :=
    match s.splitOn "T" with
    | [d] => match d.splitOn " " with
      | [d'] => (d', none)
      | [d', t] => (d', some t)
      | _ => (d, none)
    | [d, t] => (d, some t)
    | _ => (s, none)
  let date ← Date.parseIso dateStr
  match timePart with
  | none => return DateTime.ofDate date
  | some tp =>
    -- 切出時區後綴
    let (clockStr, offsetMin) : String × Int :=
      if tp.endsWith "Z" then (sdropRight tp 1, 0)
      else
        -- 找最後一個 '+' 或 '-'（時鐘部分本身不含符號）
        let chars := tp.toList
        let idx := (chars.zipIdx.filter fun p => p.1 == '+' || p.1 == '-').getLast?
        match idx with
        | some (sign, i) =>
          let clock := String.ofList (chars.take i)
          let offStr := String.ofList (chars.drop (i + 1))
          match offStr.splitOn ":" with
          | [hs, ms] =>
            match parseNat? hs, parseNat? ms with
            | some h, some m =>
              let v : Int := h * 60 + m
              (clock, if sign == '-' then -v else v)
            | _, _ => (tp, 0)
          | [hs] =>
            match parseNat? hs with
            | some h => (clock, if sign == '-' then -(h * 60 : Int) else (h * 60 : Int))
            | none => (tp, 0)
          | _ => (tp, 0)
        | none => (tp, 0)
    -- 時鐘：HH:MM[:SS[.ffffff]]
    let (hms, micro) : String × Nat :=
      match clockStr.splitOn "." with
      | [h] => (h, 0)
      | [h, frac] =>
        let frac6 := stake (frac ++ "000000") 6
        (h, (parseNat? frac6).getD 0)
      | _ => (clockStr, 0)
    let hmsParts : Nat × Nat × Nat ← (match hms.splitOn ":" with
      | [hs, ms] => do
        let h ← parseNat? hs
        let m ← parseNat? ms
        return (h, m, 0)
      | [hs, ms, ss] => do
        let h ← parseNat? hs
        let m ← parseNat? ms
        let sec ← parseNat? ss
        return (h, m, sec)
      | _ => none : Option (Nat × Nat × Nat))
    let (hh, mm, ss) := hmsParts
    let time ← Time.mk? hh mm ss micro
    let dt : DateTime := ⟨date, time⟩
    return dt.fromOffset ⟨offsetMin⟩

/-! ### strftime / strptime 子集

支援 %Y %m %d %H %M %S %f %j %A %a %B %b %p %I %%（英文名稱）。
未知 % 代碼原樣輸出（strftime）/ 解析失敗（strptime）。 -/

def weekdayNames : Array String :=
  #["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
def weekdayNamesShort : Array String := #["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
def monthNames : Array String :=
  #["January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December"]
def monthNamesShort : Array String :=
  #["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

private def hour12 (h : Nat) : Nat := if h % 12 == 0 then 12 else h % 12

/-- strftime 子集（見上）。 -/
def DateTime.strftime (dt : DateTime) (fmt : String) : String := Id.run do
  let mut out := ""
  let chars := fmt.toList
  let mut i := 0
  while i < chars.length do
    let c := chars[i]!
    if c == '%' && i + 1 < chars.length then
      let code := chars[i + 1]!
      out := out ++ match code with
        | 'Y' => padYear dt.date.year
        | 'm' => pad 2 dt.date.month
        | 'd' => pad 2 dt.date.day
        | 'H' => pad 2 dt.time.hour
        | 'M' => pad 2 dt.time.minute
        | 'S' => pad 2 dt.time.second
        | 'f' => pad 6 dt.time.microsecond
        | 'j' => pad 3 dt.date.dayOfYear
        | 'A' => weekdayNames[dt.weekday]!
        | 'a' => weekdayNamesShort[dt.weekday]!
        | 'B' => monthNames[dt.date.month - 1]!
        | 'b' => monthNamesShort[dt.date.month - 1]!
        | 'p' => if dt.time.hour < 12 then "AM" else "PM"
        | 'I' => pad 2 (hour12 dt.time.hour)
        | '%' => "%"
        | _ => "%" ++ String.singleton code
      i := i + 2
    else
      out := out ++ String.singleton c
      i := i + 1
  return out

def Date.strftime (d : Date) (fmt : String) : String :=
  (DateTime.ofDate d).strftime fmt

/-- strptime 子集（見上）。未給的欄位照 Python 預設 1900-01-01 00:00:00。
    %j 與 %m/%d 同時出現時以 %j 為準（同 Python 的常見行為簡化版）。
    %A/%a 只驗證名稱存在，不核對星期是否吻合（Python 亦不核對）。 -/
def DateTime.strptime (s fmt : String) : Option DateTime := do
  let sc := s.toList.toArray
  let fc := fmt.toList.toArray
  let mut si := 0
  let mut fi := 0
  let mut year : Int := 1900
  let mut month : Nat := 1
  let mut day : Nat := 1
  let mut hour : Nat := 0
  let mut minute : Nat := 0
  let mut second : Nat := 0
  let mut micro : Nat := 0
  let mut doy : Option Nat := none
  let mut ok := true
  -- 讀至多 n 位數字，回傳值與消耗位數
  let readNum (si n : Nat) : Option (Nat × Nat) := Id.run do
    let mut v := 0
    let mut k := 0
    while k < n && si + k < sc.size && sc[si + k]!.isDigit do
      v := v * 10 + (sc[si + k]!.toNat - '0'.toNat)
      k := k + 1
    if k == 0 then return none else return some (v, k)
  let readName (si : Nat) (names : Array String) : Option (Nat × Nat) :=
    names.zipIdx.findSome? fun (name, idx) =>
      let nl := name.toList
      if (sc.extract si (si + nl.length)).toList == nl then some (idx, nl.length)
      else none
  while ok && fi < fc.size do
    if fc[fi]! == '%' && fi + 1 < fc.size then
      let code := fc[fi + 1]!
      fi := fi + 2
      match code with
      | 'Y' => match readNum si 4 with
        | some (v, k) => year := v; si := si + k
        | none => ok := false
      | 'm' => match readNum si 2 with
        | some (v, k) => month := v; si := si + k
        | none => ok := false
      | 'd' => match readNum si 2 with
        | some (v, k) => day := v; si := si + k
        | none => ok := false
      | 'H' => match readNum si 2 with
        | some (v, k) => hour := v; si := si + k
        | none => ok := false
      | 'M' => match readNum si 2 with
        | some (v, k) => minute := v; si := si + k
        | none => ok := false
      | 'S' => match readNum si 2 with
        | some (v, k) => second := v; si := si + k
        | none => ok := false
      | 'f' => match readNum si 6 with
        | some (v, k) => micro := v * 10 ^ (6 - k); si := si + k
        | none => ok := false
      | 'j' => match readNum si 3 with
        | some (v, k) => doy := some v; si := si + k
        | none => ok := false
      | 'I' => match readNum si 2 with
        | some (v, k) => hour := v % 12; si := si + k
        | none => ok := false
      | 'p' =>
        if (sc.extract si (si + 2)).toList == "AM".toList then si := si + 2
        else if (sc.extract si (si + 2)).toList == "PM".toList then
          hour := hour + 12; si := si + 2
        else ok := false
      | 'A' => match readName si weekdayNames with
        | some (_, k) => si := si + k
        | none => ok := false
      | 'a' => match readName si weekdayNamesShort with
        | some (_, k) => si := si + k
        | none => ok := false
      | 'B' => match readName si monthNames with
        | some (idx, k) => month := idx + 1; si := si + k
        | none => ok := false
      | 'b' => match readName si monthNamesShort with
        | some (idx, k) => month := idx + 1; si := si + k
        | none => ok := false
      | '%' =>
        if si < sc.size && sc[si]! == '%' then si := si + 1 else ok := false
      | _ => ok := false
    else
      if si < sc.size && sc[si]! == fc[fi]! then
        si := si + 1; fi := fi + 1
      else ok := false
  if !ok || si != sc.size then none
  else do
    let date ← match doy with
      | some j =>
        if 1 ≤ j && j ≤ (if isLeapYear year then 366 else 365) then
          some ((Date.mk? year 1 1).get!.addDays ((j : Int) - 1))
        else none
      | none => Date.mk? year month day
    let time ← Time.mk? hour minute second micro
    return ⟨date, time⟩

/-! ## 現在時間 -/

/-- 現在的 UTC 時間（秒精度）。
    Lean core 無 wall clock，故呼叫外部 `date -u +%s`（macOS/Linux 皆有）；
    若指令失敗則拋 IO 例外。微秒欄位恆為 0。 -/
def nowUtc : IO DateTime := do
  let out ← IO.Process.output { cmd := "date", args := #["-u", "+%s"] }
  if out.exitCode != 0 then
    throw (IO.userError s!"date -u +%s 失敗：{out.stderr}")
  match parseInt? out.stdout.trimAscii.toString with
  | some secs => return DateTime.fromTimestampMicros (secs * 1000000)
  | none => throw (IO.userError s!"無法解析 date 輸出：{out.stdout}")

/-- 今天的 UTC 日期。 -/
def todayUtc : IO Date := do
  return (← nowUtc).date

end Lib.DateTime
