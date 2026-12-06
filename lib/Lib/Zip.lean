/-! # 極簡 ZIP 讀寫（僅支援 STORED／無壓縮）

PyTorch 的 `.pt`（`torch.save`，1.6 版之後）是一個只含無壓縮條目的 ZIP 檔：
`data.pkl`（pickle 描述）與 `data/0`、`data/1`…（原始 tensor 資料）。
本模組提供讀取（含 CRC32 驗證）與寫入 STORED 條目所需的最小功能，
不支援 DEFLATE／ZIP64／分割檔。 -/

namespace Lib.Zip

/-! ## CRC32（IEEE 802.3，反射版，同 zlib.crc32） -/

/-- CRC-32（多項式 0xEDB88320）。`"123456789"` 的結果為 `0xCBF43926`。 -/
def crc32 (data : ByteArray) : UInt32 := Id.run do
  let mut crc : UInt32 := 0xFFFFFFFF
  for b in data do
    crc := crc ^^^ (b.toUInt32)
    for _ in [0:8] do
      crc := if crc &&& 1 == 1 then (crc >>> 1) ^^^ 0xEDB88320 else crc >>> 1
  return crc ^^^ 0xFFFFFFFF

/-! ## 小端整數 -/

def u16le (b : ByteArray) (i : Nat) : Nat :=
  b[i]!.toNat + 256 * b[i + 1]!.toNat

def u32le (b : ByteArray) (i : Nat) : Nat :=
  b[i]!.toNat + 256 * (b[i + 1]!.toNat + 256 * (b[i + 2]!.toNat + 256 * b[i + 3]!.toNat))

/-- 先補零到需要的長度（`ByteArray.set!` 超界為靜默無效，寫入前必須確保長度）。 -/
def ensure (b : ByteArray) (need : Nat) : ByteArray :=
  if b.size < need then
    b ++ (ByteArray.mk (Array.replicate (need - b.size) 0))
  else b

def setU16le (b : ByteArray) (i : Nat) (v : Nat) : ByteArray :=
  let b := ensure b (i + 2)
  b.set! i (v % 256).toUInt8 |>.set! (i + 1) ((v / 256) % 256).toUInt8

def setU32le (b : ByteArray) (i : Nat) (v : Nat) : ByteArray :=
  (List.range 4).foldl (fun acc k =>
    (ensure acc (i + k + 1)).set! (i + k) ((v / 256 ^ k) % 256).toUInt8) b

/-! ## 讀取 -/

/-- ZIP 條目：名稱、壓縮方法（0 = STORED）、資料起始位置與長度。 -/
structure Entry where
  name : String
  method : Nat
  offset : Nat
  size : Nat
  deriving Repr, Inhabited

/-- 解析 ZIP：回傳中央目錄的條目與整份位元組（資料用 `slice` 取出）。
    有壓縮（DEFLATE 等）或 ZIP64 標記的檔案會回傳錯誤。 -/
def read (data : ByteArray) : Except String (Array Entry) := do
  -- 從檔尾往回找 EOCD（PK\x05\x06），最多往回 65557 位元組（註解上限）
  let n := data.size
  let mut eocd : Option Nat := none
  let lo := if n ≥ 66000 then n - 66000 else 0
  if n ≥ 22 then
    let mut i := n - 22
    while i ≥ lo do
      if data[i]! == 0x50 && data[i+1]! == 0x4B && data[i+2]! == 0x05 && data[i+3]! == 0x06 then
        eocd := some i
        break
      if i == 0 then break
      i := i - 1
  match eocd with
  | none => throw "Zip.read: 找不到 End of Central Directory（不是 ZIP 檔？）"
  | some e =>
    let count := u16le data (e + 10)
    let cdSize := u32le data (e + 12)
    let cdOff := u32le data (e + 16)
    if cdOff == 0xFFFFFFFF || count == 0xFFFF then
      throw "Zip.read: 不支援 ZIP64"
    unless cdOff + cdSize ≤ n do
      throw "Zip.read: 中央目錄超出檔案範圍"
    let mut out : Array Entry := #[]
    let mut p := cdOff
    for _ in [0:count] do
      unless p + 46 ≤ n do throw "Zip.read: 中央目錄條目不完整"
      unless data[p]! == 0x50 && data[p+1]! == 0x4B && data[p+2]! == 0x01 && data[p+3]! == 0x02 do
        throw "Zip.read: 中央目錄簽名錯誤"
      let method := u16le data (p + 10)
      let usize := u32le data (p + 24)
      let nameLen := u16le data (p + 28)
      let extraLen := u16le data (p + 30)
      let commentLen := u16le data (p + 32)
      let localOff := u32le data (p + 42)
      if p + 46 + nameLen > n then throw "Zip.read: 條目名稱不完整"
      let name := String.fromUTF8? (data.extract (p + 46) (p + 46 + nameLen))
        |>.getD ""
      if method ≠ 0 then
        throw s!"Zip.read: 條目 {name} 有壓縮（method={method}），不支援（PyTorch 的 .pt 應為無壓縮）"
      out := out.push { name, method, offset := localOff, size := usize }
      p := p + 46 + nameLen + extraLen + commentLen
    return out

/-- 取出條目的原始資料（依本地檔頭定位，並驗證 STORED 與 CRC32）。 -/
def slice (data : ByteArray) (e : Entry) : Except String ByteArray := do
  let n := data.size
  unless e.offset + 30 ≤ n do throw s!"Zip.slice: 條目 {e.name} 的本地檔頭超出範圍"
  unless data[e.offset]! == 0x50 && data[e.offset+1]! == 0x4B &&
         data[e.offset+2]! == 0x03 && data[e.offset+3]! == 0x04 do
    throw s!"Zip.slice: 條目 {e.name} 的本地檔頭簽名錯誤"
  let method := u16le data (e.offset + 8)
  let nameLen := u16le data (e.offset + 26)
  let extraLen := u16le data (e.offset + 28)
  unless method == 0 do
    throw s!"Zip.slice: 條目 {e.name} 有壓縮（method={method}），不支援"
  let start := e.offset + 30 + nameLen + extraLen
  unless start + e.size ≤ n do
    throw s!"Zip.slice: 條目 {e.name} 的資料超出範圍"
  let body := data.extract start (start + e.size)
  let crcHeader := u32le data (e.offset + 14)
  if crcHeader != 0 && crcHeader != (crc32 body).toNat then
    throw s!"Zip.slice: 條目 {e.name} CRC32 不符"
  return body

/-! ## 寫入（全部 STORED） -/

/-- 要寫入的 ZIP 條目。 -/
structure FileEntry where
  name : String
  data : ByteArray

/-- 產生 ZIP 檔（所有條目無壓縮；與 `torch.save` 的輸出同為 STORED）。 -/
def write (files : Array FileEntry) : ByteArray := Id.run do
  let mut body : ByteArray := ByteArray.empty
  let mut central : ByteArray := ByteArray.empty
  let mut count := 0
  for f in files do
    let name := f.name.toUTF8
    let c := crc32 f.data
    let off := body.size
    -- 本地檔頭：簽名、版本 20、無旗標、STORED、時間日期 0、CRC、大小、名稱
    let mut lh : ByteArray := ByteArray.empty
    lh := lh.push 0x50 |>.push 0x4B |>.push 0x03 |>.push 0x04
    lh := setU16le lh 4 20
    lh := setU32le lh 14 c.toNat
    lh := setU32le lh 18 f.data.size
    lh := setU32le lh 22 f.data.size
    lh := setU16le lh 26 name.size
    lh := setU16le lh 28 0            -- extra 欄長度（本地檔頭固定 30 bytes）
    body := body ++ lh ++ name ++ f.data
    -- 中央目錄條目
    let mut ce : ByteArray := ByteArray.empty
    ce := ce.push 0x50 |>.push 0x4B |>.push 0x01 |>.push 0x02
    ce := setU16le ce 4 20          -- 建立版本
    ce := setU16le ce 6 20          -- 解壓版本
    ce := setU16le ce 8 0           -- 旗標
    ce := setU16le ce 10 0          -- STORED
    ce := setU32le ce 16 c.toNat
    ce := setU32le ce 20 f.data.size
    ce := setU32le ce 24 f.data.size
    ce := setU16le ce 28 name.size
    ce := setU32le ce 42 off
    central := central ++ ce ++ name
    count := count + 1
  let cdOff := body.size
  let mut out := body ++ central
  -- EOCD
  let mut eocd : ByteArray := ByteArray.empty
  eocd := eocd.push 0x50 |>.push 0x4B |>.push 0x05 |>.push 0x06
  eocd := setU16le eocd 8 count
  eocd := setU16le eocd 10 count
  eocd := setU32le eocd 12 central.size
  eocd := setU32le eocd 16 cdOff
  eocd := setU16le eocd 20 0            -- 註解長度（EOCD 固定 22 bytes）
  out := out ++ eocd
  return out

end Lib.Zip
