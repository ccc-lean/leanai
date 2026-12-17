/-! # 封包位元組編解碼基礎（Packet.Codec）

提供封包處理最底層的工具：big/little-endian 整數讀寫（讀取越界回
`Except.error`，不 crash）、RFC 1071 internet checksum、hex 編解碼、
`hexdump` 顯示，以及 ASCII 字串與位元組的互轉。

本模組不 import 其他 Packet 模組，是整個 `Packet` 套件的地基。 -/

namespace Packet

/-! ## 整數讀取（越界回 error，訊息含 offset） -/

/-- 讀取 offset `i` 處的 1 byte。越界回 error。 -/
def getU8 (b : ByteArray) (i : Nat) : Except String Nat :=
  if h : i < b.size then
    .ok b[i].toNat
  else
    .error s!"getU8: offset {i} out of bounds (size {b.size})"

/-- 讀取 offset `i` 處的 big-endian 16-bit 整數。越界回 error。 -/
def getU16be (b : ByteArray) (i : Nat) : Except String Nat := do
  let hi ← getU8 b i
  let lo ← getU8 b (i + 1)
  return hi * 256 + lo

/-- 讀取 offset `i` 處的 little-endian 16-bit 整數。越界回 error。 -/
def getU16le (b : ByteArray) (i : Nat) : Except String Nat := do
  let lo ← getU8 b i
  let hi ← getU8 b (i + 1)
  return hi * 256 + lo

/-- 讀取 offset `i` 處的 big-endian 32-bit 整數。越界回 error。 -/
def getU32be (b : ByteArray) (i : Nat) : Except String Nat := do
  let a ← getU8 b i
  let b1 ← getU8 b (i + 1)
  let c ← getU8 b (i + 2)
  let d ← getU8 b (i + 3)
  return ((a * 256 + b1) * 256 + c) * 256 + d

/-- 讀取 offset `i` 處的 little-endian 32-bit 整數。越界回 error。 -/
def getU32le (b : ByteArray) (i : Nat) : Except String Nat := do
  let a ← getU8 b i
  let b1 ← getU8 b (i + 1)
  let c ← getU8 b (i + 2)
  let d ← getU8 b (i + 3)
  return ((d * 256 + c) * 256 + b1) * 256 + a

/-- 取出 offset `i` 起長度 `n` 的子位元組。越界回 error。 -/
def getBytes (b : ByteArray) (i n : Nat) : Except String ByteArray :=
  if i + n ≤ b.size then
    .ok (b.extract i (i + n))
  else
    .error s!"getBytes: offset {i} length {n} out of bounds (size {b.size})"

/-! ## 整數寫入（值取模截斷到欄位寬度） -/

/-- 把值截斷成 1 byte。 -/
def u8 (v : Nat) : ByteArray :=
  ByteArray.mk #[(v % 256).toUInt8]

/-- 把值截斷成 big-endian 16-bit（2 bytes）。 -/
def u16be (v : Nat) : ByteArray :=
  let v := v % 65536
  ByteArray.mk #[(v / 256).toUInt8, (v % 256).toUInt8]

/-- 把值截斷成 little-endian 16-bit（2 bytes）。 -/
def u16le (v : Nat) : ByteArray :=
  let v := v % 65536
  ByteArray.mk #[(v % 256).toUInt8, (v / 256).toUInt8]

/-- 把值截斷成 big-endian 32-bit（4 bytes）。 -/
def u32be (v : Nat) : ByteArray :=
  let v := v % 4294967296
  ByteArray.mk #[(v / 16777216).toUInt8, (v / 65536 % 256).toUInt8,
    (v / 256 % 256).toUInt8, (v % 256).toUInt8]

/-- 把值截斷成 little-endian 32-bit（4 bytes）。 -/
def u32le (v : Nat) : ByteArray :=
  let v := v % 4294967296
  ByteArray.mk #[(v % 256).toUInt8, (v / 256 % 256).toUInt8,
    (v / 65536 % 256).toUInt8, (v / 16777216).toUInt8]

/-! ## Internet checksum（RFC 1071） -/

/-- RFC 1071 internet checksum：把資料看成 big-endian 16-bit 字的序列
    （奇數長度時最後一個 byte 補零成高位元組），做 one's complement 加總
    後取反。回傳 16-bit 值，可直接以 `u16be` 寫入 checksum 欄位。
    例：`00 01 f2 03 f4 f5 f6 f7` 的 checksum 為 `0x220d`。 -/
def checksum (data : ByteArray) : Nat := Id.run do
  let mut sum : Nat := 0
  for i in [0:data.size / 2] do
    sum := sum + data[2 * i]!.toNat * 256 + data[2 * i + 1]!.toNat
  if data.size % 2 == 1 then
    sum := sum + data[data.size - 1]!.toNat * 256
  -- one's complement 進位折回（重複折到 16-bit 為止；16 次對任何實際
  -- 大小的輸入都綽綽有餘）
  for _ in [0:16] do
    if sum > 0xffff then
      sum := (sum &&& 0xffff) + (sum >>> 16)
  return 0xffff - sum

/-- 驗證含 checksum 欄位的整段資料：checksum 正確時整段的
    `checksum` 應為 0。 -/
def checksumValid (data : ByteArray) : Bool :=
  checksum data == 0

/-! ## Hex 編解碼 -/

/-- 單一 hex 數字（0–15）對應的小寫字元。 -/
private def hexDigit (v : Nat) : Char :=
  #['0', '1', '2', '3', '4', '5', '6', '7',
    '8', '9', 'a', 'b', 'c', 'd', 'e', 'f'][v % 16]!

/-- 位元組轉小寫 hex 字串，無分隔符。例：`#[0xde, 0xad]` → `"dead"`。 -/
def toHex (b : ByteArray) : String := Id.run do
  let mut s : String := ""
  for byte in b do
    let v := byte.toNat
    s := s.push (hexDigit (v / 16)) |>.push (hexDigit v)
  return s

/-- 單一 hex 字元的值；非 hex 字元回 `none`。 -/
private def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

/-- hex 字串轉位元組。容忍空白與冒號分隔（如 `"de:ad be:ef"`），
    大小寫皆可。奇數個 hex 數字或含非法字元時回 error。 -/
def fromHex (s : String) : Except String ByteArray := do
  let digits := s.toList.filter (fun c => c != ' ' && c != ':' && c != '\t' && c != '\n')
  if digits.length % 2 == 1 then
    throw s!"fromHex: odd number of hex digits ({digits.length})"
  let mut out : ByteArray := ByteArray.empty
  let mut rest := digits
  while !rest.isEmpty do
    match rest with
    | hi :: lo :: tail =>
      match hexVal hi, hexVal lo with
      | some h, some l =>
        out := out.push (h * 16 + l).toUInt8
        rest := tail
      | _, _ => throw s!"fromHex: invalid hex digit in \"{s}\""
    | _ => throw s!"fromHex: odd number of hex digits ({digits.length})"
  return out

/-! ## ASCII 與 hexdump -/

/-- 字串轉位元組（UTF-8 編碼；純 ASCII 字串即其 ASCII 碼）。 -/
def asciiBytes (s : String) : ByteArray :=
  s.toUTF8

/-- 位元組轉字串；非可列印字元（不在 0x20–0x7e）以 `'.'` 代替。 -/
def bytesToAscii (b : ByteArray) : String := Id.run do
  let mut s : String := ""
  for byte in b do
    let v := byte.toNat
    s := s.push (if 0x20 ≤ v && v ≤ 0x7e then Char.ofNat v else '.')
  return s

/-- 把值格式化成固定寬度 `w` 的小寫 hex（左補零）。 -/
private def padHex (w v : Nat) : String := Id.run do
  let mut s : String := ""
  let mut x := v
  for _ in [0:w] do
    s := String.singleton (hexDigit x) ++ s
    x := x / 16
  return s

/-- 經典 hexdump 格式：每列 16 bytes，欄位依序為 offset（8 位 hex）、
    hex（空白分隔）、ASCII 預覽（以 `|...|` 包住）。空輸入回空字串。 -/
def hexdump (b : ByteArray) : String := Id.run do
  let mut out : String := ""
  let mut i : Nat := 0
  while i < b.size do
    let row := b.extract i (min (i + 16) b.size)
    let mut hexPart : String := ""
    for j in [0:row.size] do
      if j > 0 then hexPart := hexPart ++ " "
      hexPart := hexPart ++ padHex 2 row[j]!.toNat
    -- hex 欄固定寬 47 字元（16 個 byte × 2 + 15 個空白），不足補空白對齊
    while hexPart.length < 47 do
      hexPart := hexPart ++ " "
    out := out ++ padHex 8 i ++ "  " ++ hexPart ++ "  |" ++ bytesToAscii row ++ "|\n"
    i := i + 16
  return out

end Packet
