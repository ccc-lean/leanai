/-! # Font：TrueType（glyf）字型解析與子集化

供 `Office.Pdf` 嵌入 CJK 字型用：解析 sfnt 表目錄、cmap
（format 4 / 12）、hmtx 寬度、loca/glyf 輪廓，並產生子集字型
（只保留用到的 glyph，其餘清空；**不重映射 GID**，因此複合
glyph 的元件索引不需改寫，PDF 端以 CID = GID + Identity-H
編碼即可）。

支援範圍（誠實版）：

- glyf 型 TrueType（sfnt 版本 `0x00010000` 或 `true`），
  含 TrueType Collection（`.ttc`，取第一個 glyf face）。
- **不支援 CFF 型 OpenType**（`OTTO`，如 Noto CJK 的 .otf/.ttc
  官方版本）——解析會回傳明確錯誤。請改用 glyf 型 TTF，
  例如 `util/office/fonts/download.sh` 抓的 Noto Sans TC。
- 可變字型（variable font）以預設 instance 的輪廓嵌入，
  fvar/gvar 等表在子集化時丟棄。
- hinting（fpgm/prep/cvt）在子集化時丟棄，渲染器以
  無 hinting 方式繪製（現代 PDF 閱讀器可接受）。
- 不做 shaping（連字、阿拉伯文連寫等）；CJK 與拉丁文逐字元對映。 -/

namespace Office.Font

/-- 已解析的 TrueType 字型（原始位元組 + 表索引 + 度量）。 -/
structure Font where
  data : ByteArray
  /-- 表標籤 → (offset, length)。 -/
  tables : Array (String × Nat × Nat)
  numGlyphs : Nat
  unitsPerEm : Nat
  indexToLocFormat : Int
  numHMetrics : Nat
  ascent : Int
  descent : Int
  bbox : Int × Int × Int × Int
  capHeight : Int
  italicAngle : Float
  familyName : String
  /-- cmap 子表（format 4 或 12）的絕對 offset 與 format。 -/
  cmapOffset : Nat
  cmapFormat : Nat
deriving Inhabited

/-- 大端 u16。 -/
def u16 (d : ByteArray) (off : Nat) : Nat :=
  d[off]!.toNat * 256 + d[off + 1]!.toNat

/-- 大端 i16。 -/
def i16 (d : ByteArray) (off : Nat) : Int :=
  let v := u16 d off
  if v ≥ 32768 then (v : Int) - 65536 else v

/-- 大端 u32。 -/
def u32 (d : ByteArray) (off : Nat) : Nat :=
  u16 d off * 65536 + u16 d (off + 2)

/-- 大端 i32。 -/
def i32 (d : ByteArray) (off : Nat) : Int :=
  let v := u32 d off
  if v ≥ 2147483648 then (v : Int) - 4294967296 else v

private def tagAt (d : ByteArray) (off : Nat) : String :=
  String.ofList [Char.ofNat d[off]!.toNat, Char.ofNat d[off+1]!.toNat,
    Char.ofNat d[off+2]!.toNat, Char.ofNat d[off+3]!.toNat]

/-- 查表 (offset, length)。 -/
def Font.table? (f : Font) (tag : String) : Option (Nat × Nat) :=
  (f.tables.find? (·.1 == tag)).map (fun t => (t.2.1, t.2.2))

private def tableOf (tables : Array (String × Nat × Nat)) (tag : String) :
    Option (Nat × Nat) :=
  (tables.find? (·.1 == tag)).map (fun t => (t.2.1, t.2.2))

/-- 從 name 表取 family 名（nameID 1，優先 platform 3 UTF-16BE）。 -/
private def familyNameOf (d : ByteArray)
    (tables : Array (String × Nat × Nat)) : String := Id.run do
  match tableOf tables "name" with
  | none => return "EmbeddedFont"
  | some (off, _) =>
    let count := u16 d (off + 2)
    let storage := off + u16 d (off + 4)
    let mut best : String := ""
    for i in [0:count] do
      let recOff := off + 6 + 12 * i
      let platform := u16 d recOff
      let nameId := u16 d (recOff + 6)
      let len := u16 d (recOff + 8)
      let strOff := storage + u16 d (recOff + 10)
      if nameId == 1 && strOff + len ≤ d.size then
        if platform == 3 || platform == 0 then
          let mut s := ""
          let mut j := 0
          while j + 1 < len do
            s := s.push (Char.ofNat (u16 d (strOff + j)))
            j := j + 2
          if !s.isEmpty then best := s
        else if platform == 1 && best.isEmpty then
          let mut s := ""
          for j in [0:len] do
            s := s.push (Char.ofNat d[strOff + j]!.toNat)
          best := s
    return if best.isEmpty then "EmbeddedFont" else best

/-- 解析字型位元組。只接受 glyf 型 TrueType（含 .ttc 第一 face）。 -/
def parse (data : ByteArray) : Except String Font := do
  if data.size < 12 then throw "Font.parse: 檔案太小"
  let mut base := 0
  if tagAt data 0 == "ttcf" then
    -- TrueType Collection：取第一個 face 的 offset
    if data.size < 16 then throw "Font.parse: TTC 不完整"
    base := u32 data 12
    if base + 12 > data.size then throw "Font.parse: TTC face offset 超界"
  let version := u32 data base
  if tagAt data base == "OTTO" then
    throw "Font.parse: CFF 型 OpenType（OTTO）不支援，請改用 glyf 型 TTF（如 Noto Sans TC）"
  unless version == 0x00010000 || tagAt data base == "true" do
    throw s!"Font.parse: 不是 TrueType sfnt（版本 {version}）"
  let numTables := u16 data (base + 4)
  let mut tables : Array (String × Nat × Nat) := #[]
  for i in [0:numTables] do
    let recOff := base + 12 + 16 * i
    if recOff + 16 > data.size then throw "Font.parse: 表目錄超界"
    tables := tables.push
      (tagAt data recOff, u32 data (recOff + 8), u32 data (recOff + 12))
  for req in ["head", "hhea", "maxp", "hmtx", "cmap", "loca", "glyf"] do
    unless (tableOf tables req).isSome do
      throw s!"Font.parse: 缺少必要表 {req}（CFF 字型無 glyf/loca）"
  let (headOff, _) := (tableOf tables "head").get!
  let (hheaOff, _) := (tableOf tables "hhea").get!
  let (maxpOff, _) := (tableOf tables "maxp").get!
  let (cmapOff, _) := (tableOf tables "cmap").get!
  -- cmap：選 format 12 優先，其次 format 4（platform 3/0）
  let nSub := u16 data (cmapOff + 2)
  let mut chosen : Option (Nat × Nat) := none  -- (format, absOffset)
  for i in [0:nSub] do
    let recOff := cmapOff + 4 + 8 * i
    let platform := u16 data recOff
    let subOff := cmapOff + u32 data (recOff + 4)
    if subOff + 2 ≤ data.size && (platform == 3 || platform == 0) then
      let fmt := u16 data subOff
      if fmt == 12 then chosen := some (12, subOff)
      else if fmt == 4 && chosen.isNone then chosen := some (4, subOff)
  let (cmapFormat, cmapSub) ← match chosen with
    | some v => pure v
    | none => throw "Font.parse: cmap 無 format 4/12 子表"
  let (os2Off, capHeight) := match tableOf tables "OS/2" with
    | some (o, len) =>
      (o, if len ≥ 90 then i16 data (o + 88) else 0)
    | none => (0, 0)
  let _ := os2Off
  let italicAngle := match tableOf tables "post" with
    | some (o, _) => (i32 data (o + 4)).toFloat / 65536
    | none => 0
  return {
    data, tables
    numGlyphs := u16 data (maxpOff + 4)
    unitsPerEm := u16 data (headOff + 18)
    indexToLocFormat := i16 data (headOff + 50)
    numHMetrics := u16 data (hheaOff + 34)
    ascent := i16 data (hheaOff + 4)
    descent := i16 data (hheaOff + 6)
    bbox := (i16 data (headOff + 36), i16 data (headOff + 38),
             i16 data (headOff + 40), i16 data (headOff + 42))
    capHeight, italicAngle
    familyName := familyNameOf data tables
    cmapOffset := cmapSub, cmapFormat }

/-- 從檔案載入字型。 -/
def loadFile (path : String) : IO (Except String Font) := do
  try
    let data ← IO.FS.readBinFile path
    return parse data
  catch e =>
    return .error s!"Font.loadFile {path}: {e}"

/-- Unicode codepoint → GID（找不到回 0 = .notdef）。 -/
def Font.glyphId (f : Font) (cp : Nat) : Nat := Id.run do
  let d := f.data
  let off := f.cmapOffset
  if f.cmapFormat == 12 then
    let nGroups := u32 d (off + 12)
    let mut lo := 0
    let mut hi := nGroups
    while lo < hi do
      let mid := (lo + hi) / 2
      let g := off + 16 + 12 * mid
      let startCp := u32 d g
      let endCp := u32 d (g + 4)
      if cp < startCp then hi := mid
      else if cp > endCp then lo := mid + 1
      else return u32 d (g + 8) + (cp - startCp)
    return 0
  else
    -- format 4（BMP）
    if cp > 0xFFFF then return 0
    let segCount := u16 d (off + 6) / 2
    let endOff := off + 14
    let startOff := endOff + 2 * segCount + 2
    let deltaOff := startOff + 2 * segCount
    let rangeOff := deltaOff + 2 * segCount
    let mut lo := 0
    let mut hi := segCount
    while lo < hi do
      let mid := (lo + hi) / 2
      if cp > u16 d (endOff + 2 * mid) then lo := mid + 1
      else hi := mid
    if lo ≥ segCount then return 0
    let startCp := u16 d (startOff + 2 * lo)
    if cp < startCp then return 0
    let delta := i16 d (deltaOff + 2 * lo)
    let rangeOffset := u16 d (rangeOff + 2 * lo)
    if rangeOffset == 0 then
      return (cp + delta.toNat) % 65536
    else
      let glyphIndexOff :=
        rangeOff + 2 * lo + rangeOffset + 2 * (cp - startCp)
      let gid := u16 d glyphIndexOff
      if gid == 0 then return 0
      return (gid + delta.toNat) % 65536

/-- GID 的 advance width（字型單位）。 -/
def Font.advanceWidth (f : Font) (gid : Nat) : Nat :=
  match f.table? "hmtx" with
  | none => f.unitsPerEm
  | some (off, _) =>
    let idx := min gid (f.numHMetrics - 1)
    u16 f.data (off + 4 * idx)

/-- 文字寬度（pt），逐字元以 hmtx 計算。 -/
def Font.textWidth (f : Font) (size : Float) (s : String) : Float :=
  s.foldl (fun acc c =>
    acc + (f.advanceWidth (f.glyphId c.toNat)).toFloat *
      size / f.unitsPerEm.toFloat) 0

/-- glyph 的原始輪廓位元組（空 glyph 回空）。 -/
def Font.glyphData (f : Font) (gid : Nat) : ByteArray := Id.run do
  if gid ≥ f.numGlyphs then return ByteArray.empty
  let (locaOff, _) := (f.table? "loca").get!
  let (glyfOff, _) := (f.table? "glyf").get!
  let (start, stop) :=
    if f.indexToLocFormat == 0 then
      (u16 f.data (locaOff + 2 * gid) * 2,
       u16 f.data (locaOff + 2 * (gid + 1)) * 2)
    else
      (u32 f.data (locaOff + 4 * gid), u32 f.data (locaOff + 4 * (gid + 1)))
  if stop ≤ start then return ByteArray.empty
  return f.data.extract (glyfOff + start) (glyfOff + stop)

/-- 複合 glyph 的元件 GID 清單（簡單 glyph 回空）。 -/
def Font.compositeComponents (f : Font) (gid : Nat) : Array Nat :=
  Id.run do
    let g := f.glyphData gid
    if g.size < 10 || i16 g 0 ≥ 0 then return #[]
    let mut comps : Array Nat := #[]
    let mut off := 10
    let mut more := true
    while more && off + 4 ≤ g.size do
      let flags := u16 g off
      comps := comps.push (u16 g (off + 2))
      off := off + 4
      off := off + (if flags &&& 0x0001 != 0 then 4 else 2)  -- ARG_1_AND_2_ARE_WORDS
      if flags &&& 0x0008 != 0 then off := off + 2        -- WE_HAVE_A_SCALE
      else if flags &&& 0x0040 != 0 then off := off + 4   -- X_AND_Y_SCALE
      else if flags &&& 0x0080 != 0 then off := off + 8   -- 2X2
      more := flags &&& 0x0020 != 0                       -- MORE_COMPONENTS
    return comps

/-! ## 子集化 -/

private def putU16 (out : ByteArray) (v : Nat) : ByteArray :=
  out.push (UInt8.ofNat (v / 256 % 256)) |>.push (UInt8.ofNat (v % 256))

private def putI16 (out : ByteArray) (v : Int) : ByteArray :=
  putU16 out (v % 65536).toNat

private def putU32 (out : ByteArray) (v : Nat) : ByteArray :=
  putU16 (putU16 out (v / 65536 % 65536)) (v % 65536)

private def pad4 (b : ByteArray) : ByteArray := Id.run do
  let mut out := b
  while out.size % 4 != 0 do out := out.push 0
  return out

/-- 表 checksum（4 位元組大端字組和）。 -/
private def checksum (b : ByteArray) : Nat := Id.run do
  let p := pad4 b
  let mut sum := 0
  let mut i := 0
  while i < p.size do
    sum := (sum + u32 p i) % 4294967296
    i := i + 4
  return sum

/-- 重建 cmap（format 12，只含用到的對映）。 -/
private def buildCmap (pairs : Array (Nat × Nat)) : ByteArray := Id.run do
  -- pairs: (codepoint, gid)，已排序去重；合併連續段
  let mut groups : Array (Nat × Nat × Nat) := #[]
  for (cp, gid) in pairs do
    match groups.back? with
    | some (s, e, g) =>
      if cp == e + 1 && gid == g + (cp - s) then
        groups := groups.set! (groups.size - 1) (s, cp, g)
      else groups := groups.push (cp, cp, gid)
    | none => groups := groups.push (cp, cp, gid)
  let subLen := 16 + 12 * groups.size
  let mut out : ByteArray := ByteArray.empty
  out := putU16 out 0          -- version
  out := putU16 out 1          -- numTables
  out := putU16 out 3          -- platformID
  out := putU16 out 10         -- encodingID (full Unicode)
  out := putU32 out 12         -- subtable offset
  out := putU16 out 12         -- format
  out := putU16 out 0          -- reserved
  out := putU32 out subLen
  out := putU32 out 0          -- language
  out := putU32 out groups.size
  for (s, e, g) in groups do
    out := putU32 out s
    out := putU32 out e
    out := putU32 out g
  return out

/-- 最小 post 表（format 3.0，無 glyph 名）。 -/
private def buildPost : ByteArray := Id.run do
  let mut out : ByteArray := ByteArray.empty
  out := putU32 out 0x00030000
  out := putU32 out 0          -- italicAngle
  out := putI16 out (-100)     -- underlinePosition
  out := putI16 out 50         -- underlineThickness
  out := putU32 out 0          -- isFixedPitch
  out := putU32 out 0
  out := putU32 out 0
  out := putU32 out 0
  out := putU32 out 0
  return out

/-- 子集化：保留 `used` GID（含 .notdef 與複合元件閉包），
    其餘 glyph 清空；不重映射 GID。`pairs` 為 (codepoint, gid)
    對映，供重建 cmap。回傳新的 TTF 位元組。 -/
def Font.subset (f : Font) (used : Array Nat)
    (pairs : Array (Nat × Nat)) : ByteArray := Id.run do
  -- 複合元件閉包
  let mut keep : Array Bool := Array.replicate f.numGlyphs false
  keep := keep.set! 0 true
  let mut stack : Array Nat := used
  while !stack.isEmpty do
    let gid := stack.back!
    stack := stack.pop
    if gid < f.numGlyphs && !keep[gid]! then
      keep := keep.set! gid true
      stack := stack ++ f.compositeComponents gid
  -- glyf + loca（long format）
  let mut glyf : ByteArray := ByteArray.empty
  let mut loca : ByteArray := ByteArray.empty
  for gid in [0:f.numGlyphs] do
    loca := putU32 loca glyf.size
    if keep[gid]! then
      glyf := pad4 (glyf ++ f.glyphData gid)
  loca := putU32 loca glyf.size
  -- head：複製並改 indexToLocFormat=1、清 checkSumAdjustment
  let (headOff, headLen) := (f.table? "head").get!
  let mut head := f.data.extract headOff (headOff + headLen)
  head := head.set! 8 0 |>.set! 9 0 |>.set! 10 0 |>.set! 11 0
  head := head.set! 50 0 |>.set! 51 1
  let copyTable (tag : String) : ByteArray :=
    match f.table? tag with
    | some (o, l) => f.data.extract o (o + l)
    | none => ByteArray.empty
  let mut newTables : Array (String × ByteArray) := #[
    ("OS/2", copyTable "OS/2"),
    ("cmap", buildCmap pairs),
    ("glyf", glyf),
    ("head", head),
    ("hhea", copyTable "hhea"),
    ("hmtx", copyTable "hmtx"),
    ("loca", loca),
    ("maxp", copyTable "maxp"),
    ("post", buildPost)]
  newTables := newTables.filter (fun t => !t.2.isEmpty)
  -- 組裝 sfnt
  let n := newTables.size
  let mut log2 := 0
  while (2 ^ (log2 + 1)) ≤ n do log2 := log2 + 1
  let searchRange := 16 * 2 ^ log2
  let mut out : ByteArray := ByteArray.empty
  out := putU32 out 0x00010000
  out := putU16 out n
  out := putU16 out searchRange
  out := putU16 out log2
  out := putU16 out (16 * n - searchRange)
  let headerSize := 12 + 16 * n
  let mut offset := headerSize
  let mut entries : Array (String × Nat × Nat × Nat) := #[]
  for (tag, bytes) in newTables do
    entries := entries.push (tag, checksum bytes, offset, bytes.size)
    offset := offset + (pad4 bytes).size
  for (tag, cs, off, len) in entries do
    out := out ++ tag.toUTF8
    out := putU32 out cs
    out := putU32 out off
    out := putU32 out len
  for (_, bytes) in newTables do
    out := out ++ pad4 bytes
  -- checkSumAdjustment
  let adjustment := (0xB1B0AFBA + 4294967296 - checksum out) % 4294967296
  let headEntry := (entries.find? (·.1 == "head")).get!
  let adjOff := headEntry.2.2.1 + 8
  out := out.set! adjOff (UInt8.ofNat (adjustment / 16777216 % 256))
  out := out.set! (adjOff + 1) (UInt8.ofNat (adjustment / 65536 % 256))
  out := out.set! (adjOff + 2) (UInt8.ofNat (adjustment / 256 % 256))
  out := out.set! (adjOff + 3) (UInt8.ofNat (adjustment % 256))
  return out

end Office.Font
