import Lib.Zip
import Lib.Zlib
import Data.DataFrame

/-! # Xlsx：Excel .xlsx（OOXML）讀寫

對齊 Python openpyxl 的核心子集：多工作表、字串/數字/布林/空儲存格、
欄寬、表頭粗體，以及與 `Data.DataFrame` 的互轉。

實作說明：

- **寫入**：字串用 inlineStr（不需 sharedStrings 表），條目以 DEFLATE
  壓縮（`Lib.Zlib.zlibCompress` 去掉 zlib 頭尾即 raw deflate；
  壓不小時退回 STORED）。ZIP 容器在本模組內組裝，因為
  `Lib.Zip.write` 只支援 STORED；CRC32 與小端整數工具重用 `Lib.Zip`。
- **讀取**：自備 ZIP 中央目錄解析，支援 STORED 與 DEFLATE
  （`Lib.Zip.read` 拒絕壓縮條目，openpyxl 寫的檔案是壓縮的，
  故不能用）。XML 用事件式掃描器解析，支援 sharedStrings
  （含 rich text 多段 `<t>` 串接）、inlineStr、公式快取值（`t="str"`）、
  布林、錯誤值（轉字串）。樣式（粗體等）不還原。
- **數字**：寫入時用「最短可往返」十進位表示（1..17 位有效數字逐一
  試到 parse 回來相等為止）；讀取用 `Data.parseFloat?`，
  長小數可能差 1 ulp。
- **限制**：不支援公式求值（只讀快取值）、日期格式（Excel 日期是
  數字 + 樣式，讀回來是數字）、合併儲存格、圖片、圖表、條件格式。
  工作表名寫入時會清掉 Excel 禁用字元 `[]:*?/\` 並截斷至 31 字元。 -/

namespace Office.Xlsx

/-- 儲存格值。 -/
inductive Cell
  | empty
  | string (s : String)
  | number (x : Float)
  | bool (b : Bool)
deriving Repr, BEq, Inhabited

/-- 一張工作表：列優先的儲存格陣列（列可不等長，缺的視為空）。 -/
structure Sheet where
  name : String
  rows : Array (Array Cell) := #[]
  /-- 欄寬（Excel 字元寬度單位）；空陣列表示用預設寬。 -/
  colWidths : Array Float := #[]
  /-- 第一列是否粗體（寫入 styles.xml；讀取時不還原，恆為 false）。 -/
  headerBold : Bool := false
deriving Repr, Inhabited

/-- 活頁簿：一組工作表。 -/
structure Workbook where
  sheets : Array Sheet
deriving Repr, Inhabited

/-! ## 數字格式化（最短往返） -/

/-- 分解正有限浮點數：回傳 (m, k) 使 x = m × 2^k（m 為整數）。 -/
private def floatMantExp (x : Float) : Nat × Int := Id.run do
  let mut v := x
  let mut e : Int := 0
  while v >= 18446744073709551616.0 do
    v := v / 18446744073709551616.0
    e := e + 64
  while v < 1.0 do
    v := v * 18446744073709551616.0
    e := e - 64
  while v >= 2.0 do
    v := v / 2
    e := e + 1
  while v < 1.0 do
    v := v * 2
    e := e - 1
  -- v ∈ [1, 2)，v × 2^52 為小於 2^53 的整數
  let m := (v * 4503599627370496.0).toUInt64.toNat
  return (m, e - 52)

/-- 正有限浮點數的精確十進位數字：回傳 (digits, exp10)，
    使 x = 0.digits × 10^exp10，digits 無前導零。 -/
private def exactDigits (x : Float) : String × Int :=
  let (m, k) := floatMantExp x
  if k ≥ 0 then
    let ds := toString (m * 2 ^ k.toNat)
    (ds, ds.length)
  else
    let ds := toString (m * 5 ^ (-k).toNat)
    (ds, ds.length + k)

/-- 把精確數字串捨入到 `sig` 位有效數字（half-even），去尾零。 -/
private def roundDigits (ds : String) (exp10 : Int) (sig : Nat) :
    String × Int := Id.run do
  if ds.length ≤ sig then
    return (ds, exp10)
  let keep := (ds.take sig).toString
  let next := ds.toList[sig]!
  let restNonzero := (ds.toList.drop (sig + 1)).any (fun c => c != '0')
  let lastOdd := (keep.toList.getLast?.map (fun c => c.toNat % 2 == 1)).getD false
  let roundUp := next > '5' || (next == '5' && (restNonzero || lastOdd))
  let mut digits := keep
  let mut e := exp10
  if roundUp then
    let inc := (keep.toNat?.getD 0) + 1
    let incStr := toString inc
    if incStr.length > sig then
      digits := "1"
      e := e + 1
    else
      digits := String.ofList
        (List.replicate (sig - incStr.length) '0') ++ incStr
  -- 去尾零（至少留一位）
  let trimmed := digits.toList.reverse.dropWhile (fun c => c == '0')
  digits := if trimmed.isEmpty then "0"
    else String.ofList trimmed.reverse
  return (digits, e)

/-- 由 (digits, exp10) 組出十進位字串（x = 0.digits × 10^exp10）。 -/
private def formatDigits (digits : String) (exp10 : Int) : String :=
  if exp10 > 21 || exp10 < -3 then
    -- 科學記號 d.ddde±X
    let mant := if digits.length == 1 then digits
      else (digits.take 1).toString ++ "." ++
        String.ofList (digits.toList.drop 1)
    mant ++ "e" ++ toString (exp10 - 1)
  else if exp10 ≤ 0 then
    "0." ++ String.ofList (List.replicate (-exp10).toNat '0') ++ digits
  else if exp10 ≥ digits.length then
    digits ++ String.ofList
      (List.replicate (exp10 - digits.length).toNat '0')
  else
    (digits.take exp10.toNat).toString ++ "." ++
      String.ofList (digits.toList.drop exp10.toNat)

/-- 以 `sig` 位有效數字格式化（精確數字捨入）。 -/
private def fmtSigDigits (x : Float) (sig : Nat) : String :=
  if x == 0 then "0"
  else
    let sign := if x < 0 then "-" else ""
    let (ds, exp10) := exactDigits x.abs
    let (digits, e) := roundDigits ds exp10 sig
    sign ++ formatDigits digits e

/-- 2 的整數次冪（精確，範圍外自然溢出/下溢）。 -/
private def pow2i (t : Int) : Float := Id.run do
  let mut result : Float := 1
  let mut base : Float := if t ≥ 0 then 2 else 0.5
  let mut n := t.natAbs
  while n > 0 do
    if n % 2 == 1 then result := result * base
    base := base * base
    n := n / 2
  return result

/-- 精確解析十進位浮點數（正確捨入到最近的 double，half-even）。
    支援 `3.14`、`-2.5e3`、`.5`、`5.`。次正規數範圍退回近似算法。 -/
def parseDecimal? (s : String) : Option Float := do
  let t := s.trimAscii.toString
  let (neg, body) :=
    if t.startsWith "-" then (true, String.ofList (t.toList.drop 1))
    else if t.startsWith "+" then (false, String.ofList (t.toList.drop 1))
    else (false, t)
  let (mant, expo) ← match body.splitOn "e" with
    | [m] => some (m, (0 : Int))
    | [m, e] => (e.toInt?).map (fun ev => (m, ev))
    | _ => match body.splitOn "E" with
      | [m, e] => (e.toInt?).map (fun ev => (m, ev))
      | _ => none
  let dp := mant.splitOn "."
  if dp.length > 2 then none
  let ip := dp.headD ""
  let fp := if dp.length == 2 then dp[1]! else ""
  if ip.isEmpty && fp.isEmpty then none
  if !(ip.toList.all Char.isDigit) || !(fp.toList.all Char.isDigit) then none
  let digits := ip ++ fp
  let mut m := digits.toNat?.getD 0
  let mut e : Int := expo - fp.length
  if m == 0 then
    return if neg then -0.0 else 0.0
  while m % 10 == 0 do
    m := m / 10
    e := e + 1
  -- 值 = m × 10^e = num / den
  let (num, den) := if e ≥ 0 then (m * 10 ^ e.toNat, 1)
    else (m, 10 ^ (-e).toNat)
  -- 找位移 s 使 q = round(num × 2^s / den) ∈ [2^52, 2^53)
  let blDiff : Int := (Nat.log2 num : Int) - (Nat.log2 den : Int)
  let mut s : Int := 52 - blDiff
  let mut q : Nat := 0
  let mut rem : Nat := 0
  let mut divisor : Nat := 1
  -- 至多調整兩次
  for _ in [0:3] do
    if s ≥ 0 then
      let scaled := num <<< s.toNat
      q := scaled / den
      rem := scaled % den
      divisor := den
    else
      divisor := den <<< (-s).toNat
      q := num / divisor
      rem := num % divisor
    if q ≥ 2 ^ 53 then s := s - 1
    else if q < 2 ^ 52 then s := s + 1
    else break
  -- 捨入 half-even
  let twice := rem * 2
  if twice > divisor || (twice == divisor && q % 2 == 1) then
    q := q + 1
    if q == 2 ^ 53 then
      q := q / 2
      s := s - 1
  -- 值 = q × 2^(-s)；指數範圍檢查
  let expApprox : Int := 52 - s
  if expApprox > 1023 then
    return if neg then -(1.0 / 0.0) else (1.0 / 0.0)
  if expApprox < -1022 then
    -- 次正規/下溢：近似算法（Excel 數字幾乎不會落在這裡）
    let v := Float.ofNat m * (Float.pow 10 (Float.ofInt e))
    return if neg then -v else v
  let v := Float.ofNat q * pow2i (-s)
  return if neg then -v else v

/-- 最短可往返的十進位表示：有效數字由少到多試，
    第一個能 parse 回原值的即採用（上限 17 位）。 -/
def fmtNumber (x : Float) : String :=
  if x.isNaN || x.isInf then "0"  -- Excel 無 NaN/Inf，退化為 0（呼叫端應避免）
  else if x == x.floor && x.abs < 1e15 then
    toString x.toInt64.toInt
  else
    Id.run do
      for sig in [1:18] do
        let s := fmtSigDigits x sig
        if parseDecimal? s == some x then return s
      return fmtSigDigits x 17

/-! ## XML 跳脫與解析 -/

/-- XML 文字/屬性跳脫（屬性額外跳脫引號）。 -/
def xmlEscape (s : String) (attr : Bool := false) : String :=
  s.foldl (fun acc c =>
    match c with
    | '&' => acc ++ "&amp;"
    | '<' => acc ++ "&lt;"
    | '>' => acc ++ "&gt;"
    | '"' => if attr then acc ++ "&quot;" else acc.push c
    | '\'' => if attr then acc ++ "&apos;" else acc.push c
    | _ => acc.push c) ""

/-- XML 實體還原（含十進位/十六進位字元參照）。 -/
def xmlUnescape (s : String) : String := Id.run do
  let cs := s.toList
  let mut out : List Char := []
  let mut rest := cs
  while !rest.isEmpty do
    match rest with
    | '&' :: tail =>
      let (ent, tail') := tail.span (fun c => c != ';')
      if tail'.isEmpty then
        out := '&' :: out
        rest := tail
      else
        let name := String.ofList ent
        let ch : Option Char :=
          if name == "amp" then some '&'
          else if name == "lt" then some '<'
          else if name == "gt" then some '>'
          else if name == "quot" then some '"'
          else if name == "apos" then some '\''
          else if name.startsWith "#x" || name.startsWith "#X" then
            let hexVal (c : Char) : Option Nat :=
              if c.isDigit then some (c.toNat - 48)
              else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 87)
              else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 55)
              else none
            ((name.toList.drop 2).foldl
              (fun acc c => acc.bind fun v =>
                (hexVal c).map fun d => v * 16 + d)
              (some 0)).map Char.ofNat
          else if name.startsWith "#" then
            (String.ofList (name.toList.drop 1)).toNat?.map Char.ofNat
          else none
        match ch with
        | some c => out := c :: out
        | none => out := (';' :: ent.reverse) ++ ('&' :: out)
        rest := tail'.drop 1
    | c :: tail =>
      out := c :: out
      rest := tail
    | [] => rest := []
  return String.ofList out.reverse

/-- XML 事件。 -/
private inductive Ev
  | start (name : String) (attrs : Array (String × String)) (selfClose : Bool)
  | finish (name : String)
  | text (s : String)
deriving Repr, Inhabited

/-- 極簡 XML 事件掃描器：處理標籤、屬性（單/雙引號）、註解、PI、
    CDATA、DOCTYPE。不是完整的 XML parser（無 namespace 驗證、
    無 DTD 實體），但足夠解析 OOXML 部件。 -/
private partial def xmlEvents (s : String) : Array Ev :=
  go s.toList #[]
where
  go : List Char → Array Ev → Array Ev
    | [], acc => acc
    | '<' :: '!' :: '-' :: '-' :: rest, acc =>
      -- 註解 <!-- ... -->
      go (skipUntil rest ['-', '-', '>']) acc
    | '<' :: '!' :: '[' :: 'C' :: 'D' :: 'A' :: 'T' :: 'A' :: '[' :: rest, acc =>
      let (content, rest') := takeUntil rest [']', ']', '>']
      go rest' (acc.push (.text (String.ofList content)))
    | '<' :: '!' :: rest, acc =>
      -- DOCTYPE 等宣告：跳到 '>'
      go (skipUntil rest ['>']) acc
    | '<' :: '?' :: rest, acc =>
      go (skipUntil rest ['?', '>']) acc
    | '<' :: '/' :: rest, acc =>
      let (name, rest') := rest.span (fun c => c != '>' && !c.isWhitespace)
      go (skipUntil rest' ['>']) (acc.push (.finish (String.ofList name)))
    | '<' :: rest, acc =>
      let (name, rest₁) := rest.span
        (fun c => !c.isWhitespace && c != '>' && c != '/')
      let (attrs, selfClose, rest₂) := parseAttrs rest₁ #[]
      let acc := acc.push (.start (String.ofList name) attrs selfClose)
      go rest₂ (if selfClose then acc.push (.finish (String.ofList name)) else acc)
    | rest, acc =>
      let (txt, rest') := rest.span (fun c => c != '<')
      if txt.isEmpty then go rest' acc
      else go rest' (acc.push (.text (xmlUnescape (String.ofList txt))))
  skipUntil : List Char → List Char → List Char
    | [], _ => []
    | cs@(_ :: tail), pat =>
      if cs.take pat.length == pat then cs.drop pat.length
      else skipUntil tail pat
  takeUntil : List Char → List Char → List Char × List Char
    | [], _ => ([], [])
    | cs@(c :: tail), pat =>
      if cs.take pat.length == pat then ([], cs.drop pat.length)
      else
        let (a, b) := takeUntil tail pat
        (c :: a, b)
  parseAttrs : List Char → Array (String × String) →
      Array (String × String) × Bool × List Char
    | [], acc => (acc, false, [])
    | '>' :: rest, acc => (acc, false, rest)
    | '/' :: '>' :: rest, acc => (acc, true, rest)
    | c :: rest, acc =>
      if c.isWhitespace then parseAttrs rest acc
      else
        let (name, rest₁) := (c :: rest).span
          (fun ch => ch != '=' && !ch.isWhitespace && ch != '>' && ch != '/')
        let rest₂ := rest₁.dropWhile (fun ch => ch.isWhitespace)
        match rest₂ with
        | '=' :: rest₃ =>
          let rest₄ := rest₃.dropWhile (fun ch => ch.isWhitespace)
          match rest₄ with
          | q :: rest₅ =>
            if q == '"' || q == '\'' then
              let (val, rest₆) := rest₅.span (fun ch => ch != q)
              parseAttrs (rest₆.drop 1)
                (acc.push (String.ofList name,
                  xmlUnescape (String.ofList val)))
            else parseAttrs rest₄ acc
          | [] => (acc, false, [])
        | _ => parseAttrs rest₂ (acc.push (String.ofList name, ""))

private def attr? (attrs : Array (String × String)) (name : String) :
    Option String :=
  (attrs.find? (fun p => p.1 == name)).map Prod.snd

/-- 去掉 namespace 前綴（`x:sheet` → `sheet`）。 -/
private def localName (name : String) : String :=
  match name.splitOn ":" with
  | _ :: rest@(_ :: _) => String.intercalate ":" rest
  | _ => name

/-! ## ZIP 容器（STORED + DEFLATE）

`Lib.Zip` 只支援 STORED；xlsx 讀取必須處理 openpyxl 寫的 DEFLATE
條目，故在此自備中央目錄解析與寫入，壓縮/解壓用 `Lib.Zlib`。 -/

/-- raw DEFLATE 壓縮：zlib 串流去掉 2 位元組頭與 4 位元組 Adler-32。 -/
private def deflateRaw (data : ByteArray) : ByteArray :=
  let z := Lib.Zlib.zlibCompress data.data
  ByteArray.mk (z.extract 2 (z.size - 4))

/-- raw DEFLATE 解壓。 -/
private def inflateRaw (data : ByteArray) : Except String ByteArray := do
  let out ← Lib.Zlib.inflateLoop data 0 #[]
  return ByteArray.mk out

/-- 寫 ZIP：每條目 DEFLATE，壓不小於原檔時退回 STORED。 -/
private def zipWrite (files : Array (String × ByteArray)) : ByteArray :=
  Id.run do
    let mut body : ByteArray := ByteArray.empty
    let mut central : ByteArray := ByteArray.empty
    for (name, data) in files do
      let nameB := name.toUTF8
      let crc := (Lib.Zip.crc32 data).toNat
      let deflated := deflateRaw data
      let (method, payload) :=
        if deflated.size < data.size then (8, deflated) else (0, data)
      let off := body.size
      let mut lh : ByteArray := ByteArray.empty
      lh := lh.push 0x50 |>.push 0x4B |>.push 0x03 |>.push 0x04
      lh := Lib.Zip.setU16le lh 4 20
      lh := Lib.Zip.setU16le lh 6 0x800  -- 旗標 bit 11：檔名 UTF-8
      lh := Lib.Zip.setU16le lh 8 method
      lh := Lib.Zip.setU32le lh 14 crc
      lh := Lib.Zip.setU32le lh 18 payload.size
      lh := Lib.Zip.setU32le lh 22 data.size
      lh := Lib.Zip.setU16le lh 26 nameB.size
      lh := Lib.Zip.setU16le lh 28 0
      body := body ++ lh ++ nameB ++ payload
      let mut ce : ByteArray := ByteArray.empty
      ce := ce.push 0x50 |>.push 0x4B |>.push 0x01 |>.push 0x02
      ce := Lib.Zip.setU16le ce 4 20
      ce := Lib.Zip.setU16le ce 6 20
      ce := Lib.Zip.setU16le ce 8 0x800
      ce := Lib.Zip.setU16le ce 10 method
      ce := Lib.Zip.setU32le ce 16 crc
      ce := Lib.Zip.setU32le ce 20 payload.size
      ce := Lib.Zip.setU32le ce 24 data.size
      ce := Lib.Zip.setU16le ce 28 nameB.size
      ce := Lib.Zip.setU32le ce 42 off
      central := central ++ ce ++ nameB
    let cdOff := body.size
    let mut eocd : ByteArray := ByteArray.empty
    eocd := eocd.push 0x50 |>.push 0x4B |>.push 0x05 |>.push 0x06
    eocd := Lib.Zip.setU16le eocd 8 files.size
    eocd := Lib.Zip.setU16le eocd 10 files.size
    eocd := Lib.Zip.setU32le eocd 12 central.size
    eocd := Lib.Zip.setU32le eocd 16 cdOff
    eocd := Lib.Zip.setU16le eocd 20 0
    return body ++ central ++ eocd

/-- 讀 ZIP 全部條目（名稱 → 解壓後內容）。支援 STORED 與 DEFLATE，
    含 data descriptor（大小以中央目錄為準）。 -/
private def zipRead (data : ByteArray) :
    Except String (Array (String × ByteArray)) := do
  let n := data.size
  if n < 22 then throw "xlsx: 檔案太小，不是 ZIP"
  -- 找 EOCD
  let mut eocd : Option Nat := none
  let lo := if n ≥ 66000 then n - 66000 else 0
  let mut i := n - 22
  while i ≥ lo do
    if data[i]! == 0x50 && data[i+1]! == 0x4B &&
       data[i+2]! == 0x05 && data[i+3]! == 0x06 then
      eocd := some i
      break
    if i == 0 then break
    i := i - 1
  let e ← match eocd with
    | some e => pure e
    | none => throw "xlsx: 找不到 ZIP 中央目錄"
  let count := Lib.Zip.u16le data (e + 10)
  let cdOff := Lib.Zip.u32le data (e + 16)
  if count == 0xFFFF || cdOff == 0xFFFFFFFF then
    throw "xlsx: 不支援 ZIP64"
  let mut out : Array (String × ByteArray) := #[]
  let mut p := cdOff
  for _ in [0:count] do
    unless p + 46 ≤ n do throw "xlsx: 中央目錄不完整"
    unless data[p]! == 0x50 && data[p+1]! == 0x4B &&
           data[p+2]! == 0x01 && data[p+3]! == 0x02 do
      throw "xlsx: 中央目錄簽名錯誤"
    let method := Lib.Zip.u16le data (p + 10)
    let crc := Lib.Zip.u32le data (p + 16)
    let csize := Lib.Zip.u32le data (p + 20)
    let nameLen := Lib.Zip.u16le data (p + 28)
    let extraLen := Lib.Zip.u16le data (p + 30)
    let commentLen := Lib.Zip.u16le data (p + 32)
    let localOff := Lib.Zip.u32le data (p + 42)
    let name := (String.fromUTF8?
      (data.extract (p + 46) (p + 46 + nameLen))).getD ""
    -- 本地檔頭定位資料起點（名稱/extra 長度可能與中央目錄不同）
    unless localOff + 30 ≤ n do throw s!"xlsx: 條目 {name} 本地檔頭超出範圍"
    let lNameLen := Lib.Zip.u16le data (localOff + 26)
    let lExtraLen := Lib.Zip.u16le data (localOff + 28)
    let start := localOff + 30 + lNameLen + lExtraLen
    unless start + csize ≤ n do throw s!"xlsx: 條目 {name} 資料超出範圍"
    let payload := data.extract start (start + csize)
    let content ←
      if method == 0 then pure payload
      else if method == 8 then inflateRaw payload
      else throw s!"xlsx: 條目 {name} 壓縮方法 {method} 不支援"
    if crc != 0 && crc != (Lib.Zip.crc32 content).toNat then
      throw s!"xlsx: 條目 {name} CRC32 不符"
    out := out.push (name, content)
    p := p + 46 + nameLen + extraLen + commentLen
  return out

/-! ## 儲存格位址（A1 記法） -/

/-- 欄索引（0 起）→ 欄名（A, B, …, Z, AA, …）。 -/
def colName (col : Nat) : String := Id.run do
  let mut n := col + 1
  let mut cs : List Char := []
  while n > 0 do
    n := n - 1
    cs := Char.ofNat (65 + n % 26) :: cs
    n := n / 26
  return String.ofList cs

/-- 解析 A1 位址 → (列, 欄)（皆 0 起）。 -/
def parseRef (r : String) : Option (Nat × Nat) :=
  let cs := r.toList
  let (letters, digits) := cs.span (fun c => c.isAlpha)
  if letters.isEmpty || digits.isEmpty then none
  else
    let col := letters.foldl
      (fun acc c => acc * 26 + (c.toUpper.toNat - 64)) 0
    match (String.ofList digits).toNat? with
    | some row => if row ≥ 1 && col ≥ 1 then some (row - 1, col - 1) else none
    | none => none

/-! ## 寫入 -/

/-- 清理工作表名：去掉 Excel 禁用字元、截斷 31 字元、空名補 Sheet。 -/
def sanitizeSheetName (name : String) : String :=
  let cleaned := name.toList.filter
    (fun c => !"[]:*?/\\".toList.contains c)
  let truncated := String.ofList (cleaned.take 31)
  if truncated.isEmpty then "Sheet" else truncated

private def cellXml (row col : Nat) (bold : Bool) : Cell → String
  | .empty => ""
  | .string s =>
    s!"<c r=\"{colName col}{row + 1}\" t=\"inlineStr\"" ++
    (if bold then " s=\"1\"" else "") ++
    s!"><is><t xml:space=\"preserve\">{xmlEscape s}</t></is></c>"
  | .number x =>
    s!"<c r=\"{colName col}{row + 1}\"" ++
    (if bold then " s=\"1\"" else "") ++
    s!"><v>{fmtNumber x}</v></c>"
  | .bool b =>
    s!"<c r=\"{colName col}{row + 1}\" t=\"b\"" ++
    (if bold then " s=\"1\"" else "") ++
    s!"><v>{if b then "1" else "0"}</v></c>"

private def sheetXml (sh : Sheet) : String := Id.run do
  let mut out := "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" ++
    "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
  if !sh.colWidths.isEmpty then
    out := out ++ "<cols>"
    for i in [0:sh.colWidths.size] do
      out := out ++ s!"<col min=\"{i + 1}\" max=\"{i + 1}\" " ++
        s!"width=\"{fmtNumber sh.colWidths[i]!}\" customWidth=\"1\"/>"
    out := out ++ "</cols>"
  out := out ++ "<sheetData>"
  for r in [0:sh.rows.size] do
    let row := sh.rows[r]!
    let bold := sh.headerBold && r == 0
    let cells := (List.range row.size).foldl
      (fun acc c => acc ++ cellXml r c bold row[c]!) ""
    out := out ++ s!"<row r=\"{r + 1}\">" ++ cells ++ "</row>"
  out := out ++ "</sheetData></worksheet>"
  return out

private def stylesXml : String :=
  "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" ++
  "<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">" ++
  "<fonts count=\"2\">" ++
  "<font><sz val=\"11\"/><name val=\"Calibri\"/></font>" ++
  "<font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font>" ++
  "</fonts>" ++
  "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill>" ++
  "<fill><patternFill patternType=\"gray125\"/></fill></fills>" ++
  "<borders count=\"1\"><border/></borders>" ++
  "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>" ++
  "<cellXfs count=\"2\">" ++
  "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" ++
  "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/>" ++
  "</cellXfs>" ++
  "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles>" ++
  "</styleSheet>"

/-- 活頁簿 → xlsx 位元組。 -/
def writeBytes (wb : Workbook) : ByteArray :=
  let sheets := if wb.sheets.isEmpty then #[{ name := "Sheet1" }] else wb.sheets
  let n := sheets.size
  let contentTypes := Id.run do
    let mut s := "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" ++
      "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" ++
      "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" ++
      "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" ++
      "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>"
    for i in [0:n] do
      s := s ++ s!"<Override PartName=\"/xl/worksheets/sheet{i + 1}.xml\" " ++
        "ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
    s := s ++ "<Override PartName=\"/xl/styles.xml\" " ++
      "ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>" ++
      "</Types>"
    return s
  let rootRels :=
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" ++
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" ++
    "<Relationship Id=\"rId1\" " ++
    "Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" " ++
    "Target=\"xl/workbook.xml\"/></Relationships>"
  let workbookXml := Id.run do
    let mut s := "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" ++
      "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" " ++
      "xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">" ++
      "<sheets>"
    for i in [0:n] do
      s := s ++ s!"<sheet name=\"{xmlEscape (sanitizeSheetName sheets[i]!.name) true}\" " ++
        s!"sheetId=\"{i + 1}\" r:id=\"rId{i + 1}\"/>"
    s := s ++ "</sheets></workbook>"
    return s
  let workbookRels := Id.run do
    let mut s := "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" ++
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
    for i in [0:n] do
      s := s ++ s!"<Relationship Id=\"rId{i + 1}\" " ++
        "Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" " ++
        s!"Target=\"worksheets/sheet{i + 1}.xml\"/>"
    s := s ++ s!"<Relationship Id=\"rId{n + 1}\" " ++
      "Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" " ++
      "Target=\"styles.xml\"/></Relationships>"
    return s
  let parts : Array (String × ByteArray) := Id.run do
    let mut parts : Array (String × ByteArray) := #[
      ("[Content_Types].xml", contentTypes.toUTF8),
      ("_rels/.rels", rootRels.toUTF8),
      ("xl/workbook.xml", workbookXml.toUTF8),
      ("xl/_rels/workbook.xml.rels", workbookRels.toUTF8),
      ("xl/styles.xml", stylesXml.toUTF8)]
    for i in [0:n] do
      parts := parts.push
        (s!"xl/worksheets/sheet{i + 1}.xml", (sheetXml sheets[i]!).toUTF8)
    return parts
  zipWrite parts

/-- 寫 xlsx 檔。 -/
def writeFile (path : String) (wb : Workbook) : IO Unit :=
  IO.FS.writeBinFile path (writeBytes wb)

/-! ## 讀取 -/

/-- 解析 sharedStrings.xml：每個 `<si>` 串接其所有 `<t>`（略過注音 rPh）。 -/
private def parseSharedStrings (xml : String) : Array String := Id.run do
  let mut out : Array String := #[]
  let mut cur : Option String := none
  let mut inT := false
  let mut inRPh := false
  for ev in xmlEvents xml do
    match ev with
    | .start name _ _ =>
      match localName name with
      | "si" => cur := some ""
      | "t" => inT := true
      | "rPh" => inRPh := true
      | _ => pure ()
    | .finish name =>
      match localName name with
      | "si" =>
        out := out.push (cur.getD "")
        cur := none
      | "t" => inT := false
      | "rPh" => inRPh := false
      | _ => pure ()
    | .text s =>
      if inT && !inRPh then
        cur := cur.map (· ++ s)
  return out

/-- 解析 workbook.xml 的工作表清單：(名稱, r:id)。 -/
private def parseWorkbookSheets (xml : String) :
    Array (String × Option String) := Id.run do
  let mut out : Array (String × Option String) := #[]
  for ev in xmlEvents xml do
    match ev with
    | .start name attrs _ =>
      if localName name == "sheet" then
        out := out.push ((attr? attrs "name").getD "Sheet",
          attr? attrs "r:id" <|> attr? attrs "id")
    | _ => pure ()
  return out

/-- 解析 rels：Id → Target（正規化為 zip 內路徑）。 -/
private def parseRels (xml : String) : Array (String × String) := Id.run do
  let mut out : Array (String × String) := #[]
  for ev in xmlEvents xml do
    match ev with
    | .start name attrs _ =>
      if localName name == "Relationship" then
        match attr? attrs "Id", attr? attrs "Target" with
        | some id, some target =>
          let path :=
            if target.startsWith "/" then
              String.ofList (target.toList.drop 1)
            else if target.startsWith "xl/" then target
            else "xl/" ++ target
          out := out.push (id, path)
        | _, _ => pure ()
    | _ => pure ()
  return out

/-- 解析單張工作表 XML。 -/
private def parseSheet (name : String) (xml : String)
    (shared : Array String) : Sheet := Id.run do
  let mut cells : Array (Nat × Nat × Cell) := #[]
  let mut widths : Array Float := #[]
  let mut curRow : Nat := 0
  let mut nextCol : Nat := 0
  -- 目前儲存格狀態
  let mut inCell := false
  let mut cellPos : Nat × Nat := (0, 0)
  let mut cellType : String := "n"
  let mut vText : String := ""
  let mut isText : String := ""
  let mut inV := false
  let mut inIs := false
  let mut inT := false
  for ev in xmlEvents xml do
    match ev with
    | .start ename attrs _ =>
      match localName ename with
      | "col" =>
        match (attr? attrs "min").bind String.toNat?,
              (attr? attrs "width").bind Data.parseFloat? with
        | some minCol, some w =>
          let maxCol := ((attr? attrs "max").bind String.toNat?).getD minCol
          for c in [minCol:maxCol + 1] do
            while widths.size < c do widths := widths.push 0
            widths := widths.set! (c - 1) w
        | _, _ => pure ()
      | "row" =>
        curRow := match (attr? attrs "r").bind String.toNat? with
          | some r => r - 1
          | none => curRow
        nextCol := 0
      | "c" =>
        inCell := true
        cellType := (attr? attrs "t").getD "n"
        vText := ""
        isText := ""
        cellPos := match (attr? attrs "r").bind parseRef with
          | some pos => pos
          | none => (curRow, nextCol)
        nextCol := cellPos.2 + 1
      | "v" => inV := true
      | "is" => inIs := true
      | "t" => inT := true
      | _ => pure ()
    | .finish ename =>
      match localName ename with
      | "v" => inV := false
      | "is" => inIs := false
      | "t" => inT := false
      | "row" => curRow := curRow + 1
      | "c" =>
        if inCell then
          let cell : Cell :=
            match cellType with
            | "s" =>
              match vText.toNat? with
              | some idx => .string (shared[idx]?.getD "")
              | none => .empty
            | "inlineStr" => .string isText
            | "str" => .string vText
            | "b" => .bool (vText == "1" || vText == "true")
            | "e" => .string vText
            | _ =>
              if vText.isEmpty then .empty
              else match parseDecimal? vText with
                | some x => .number x
                | none => .string vText
          cells := cells.push (cellPos.1, cellPos.2, cell)
          inCell := false
      | _ => pure ()
    | .text s =>
      if inV then vText := vText ++ s
      else if inIs && inT then isText := isText ++ s
  -- 稀疏 → 矩形（至最大列/欄）
  let maxRow := cells.foldl (fun acc c => max acc (c.1 + 1)) 0
  let maxCol := cells.foldl (fun acc c => max acc (c.2.1 + 1)) 0
  let mut rows : Array (Array Cell) :=
    Array.replicate maxRow (Array.replicate maxCol Cell.empty)
  for (r, c, cell) in cells do
    rows := rows.set! r ((rows[r]!).set! c cell)
  return { name, rows, colWidths := widths }

/-- xlsx 位元組 → 活頁簿。 -/
def readBytes (data : ByteArray) : Except String Workbook := do
  let parts ← zipRead data
  let findPart (path : String) : Option String :=
    (parts.find? (fun p => p.1 == path)).bind
      (fun p => String.fromUTF8? p.2)
  let workbookXml ← match findPart "xl/workbook.xml" with
    | some x => pure x
    | none => throw "xlsx: 缺少 xl/workbook.xml"
  let shared := match findPart "xl/sharedStrings.xml" with
    | some x => parseSharedStrings x
    | none => #[]
  let rels := match findPart "xl/_rels/workbook.xml.rels" with
    | some x => parseRels x
    | none => #[]
  let sheetInfos := parseWorkbookSheets workbookXml
  let mut sheets : Array Sheet := #[]
  for i in [0:sheetInfos.size] do
    let (name, rid) := sheetInfos[i]!
    let path := match rid.bind (fun id =>
        (rels.find? (fun p => p.1 == id)).map Prod.snd) with
      | some p => p
      | none => s!"xl/worksheets/sheet{i + 1}.xml"
    match findPart path with
    | some xml => sheets := sheets.push (parseSheet name xml shared)
    | none => throw s!"xlsx: 缺少工作表部件 {path}"
  return { sheets }

/-- 讀 xlsx 檔。 -/
def readFile (path : String) : IO Workbook := do
  let data ← IO.FS.readBinFile path
  match readBytes data with
  | .ok wb => return wb
  | .error msg => throw (IO.userError msg)

/-! ## DataFrame 橋接 -/

/-- DataFrame → 工作表（第一列欄位名、粗體表頭、依內容估欄寬）。
    缺值 → 空儲存格；int 欄位以數字寫入（超過 2^53 會失精）。 -/
def sheetOfDataFrame (df : Data.DataFrame) (name : String := "Sheet1") :
    Sheet := Id.run do
  let header := df.columns.map Cell.string
  let mut rows : Array (Array Cell) := #[header]
  for i in [0:df.nrows] do
    let mut row : Array Cell := #[]
    for (_, col) in df.cols do
      row := row.push (match col.cell i with
        | .float (some x) => .number x
        | .int (some x) => .number (Float.ofInt x)
        | .string (some s) => .string s
        | .bool (some b) => .bool b
        | _ => .empty)
    rows := rows.push row
  -- 欄寬：表頭與前 100 列內容長度估計，夾在 [8, 40]
  let mut widths : Array Float := #[]
  for j in [0:df.ncols] do
    let mut w := df.columns[j]!.length.toFloat + 2
    for i in [0:min df.nrows 100] do
      let len := match rows[i + 1]![j]! with
        | .string s => s.length.toFloat
        | .number x => (fmtNumber x).length.toFloat
        | .bool _ => 5
        | .empty => 0
      w := max w (len + 2)
    widths := widths.push (min (max w 8) 40)
  return { name, rows, colWidths := widths, headerBold := true }

/-- 工作表 → DataFrame：第一列為欄位名，其餘列依儲存格型別推斷欄位型別
    （全布林 → bool；全數字且皆整數 → int；全數字 → float；其餘 string；
    空儲存格 → 缺值）。欄位名重複時自動加 `_1`、`_2` 後綴。 -/
def dataFrameOfSheet (sh : Sheet) : Except String Data.DataFrame := do
  if sh.rows.isEmpty then throw "xlsx: 工作表是空的，無法轉 DataFrame"
  let header := sh.rows[0]!
  let ncols := header.size
  if ncols == 0 then throw "xlsx: 第一列沒有欄位名"
  let mut names : Array String := #[]
  for j in [0:ncols] do
    let base := match header[j]! with
      | .string s => if s.isEmpty then s!"col{j + 1}" else s
      | .number x => fmtNumber x
      | .bool b => if b then "true" else "false"
      | .empty => s!"col{j + 1}"
    let mut name := base
    let mut k := 1
    while names.contains name do
      name := s!"{base}_{k}"
      k := k + 1
    names := names.push name
  let dataRows := sh.rows.extract 1 sh.rows.size
  let mut cols : Array (String × Data.Column) := #[]
  for j in [0:ncols] do
    let vals := dataRows.map (fun r => r[j]?.getD Cell.empty)
    let present := vals.filter (fun c => c != Cell.empty)
    let allBool := !present.isEmpty && present.all
      (fun c => match c with | .bool _ => true | _ => false)
    let allNum := !present.isEmpty && present.all
      (fun c => match c with | .number _ => true | _ => false)
    let allInt := allNum && present.all (fun c => match c with
      | .number x => x == x.floor && x.abs < 9.007199254740992e15
      | _ => false)
    let col : Data.Column :=
      if allBool then
        .bool (vals.map fun c => match c with
          | .bool b => some b | _ => none)
      else if allInt then
        .int (vals.map fun c => match c with
          | .number x => some x.toInt64.toInt | _ => none)
      else if allNum then
        .float (vals.map fun c => match c with
          | .number x => some x | _ => none)
      else
        .string (vals.map fun c => match c with
          | .string s => some s
          | .number x => some (fmtNumber x)
          | .bool b => some (if b then "true" else "false")
          | .empty => none)
    cols := cols.push (names[j]!, col)
  Data.DataFrame.ofColumns cols

/-- DataFrame 直接寫成 xlsx（單工作表）。 -/
def writeDataFrame (path : String) (df : Data.DataFrame)
    (sheetName : String := "Sheet1") : IO Unit :=
  writeFile path { sheets := #[sheetOfDataFrame df sheetName] }

/-- 讀 xlsx 的第 `sheetIdx` 張工作表為 DataFrame。 -/
def readDataFrame (path : String) (sheetIdx : Nat := 0) :
    IO Data.DataFrame := do
  let wb ← readFile path
  match wb.sheets[sheetIdx]? with
  | none => throw (IO.userError s!"xlsx: 沒有第 {sheetIdx} 張工作表")
  | some sh =>
    match dataFrameOfSheet sh with
    | .ok df => return df
    | .error msg => throw (IO.userError msg)

end Office.Xlsx
