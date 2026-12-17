import Packet.Codec
import Packet.Layer

/-! # pcap／pcapng 檔案讀寫（純 Lean）

classic pcap：寫入固定 little-endian、µs 解析度；讀取支援
little／big-endian × µs／ns 四種 magic。
pcapng：僅讀取，支援 SHB／IDB／EPB／SPB，其餘 block 跳過；
`if_tsresol` option 決定 EPB 時間戳換算（預設 10⁻⁶ 秒）。
截斷或格式錯誤一律回 `Except.error`，不 crash。
v1 不做串流，大檔案逐筆 append。 -/

namespace Packet

/-- 一筆擷取到的封包（pcap／pcapng 的一筆記錄，或即時擷取的一筆）。
    `capLen` 為實際擷取長度（= `data.size`），`origLen` 為線上原始長度，
    兩者不同表示擷取時被 snaplen 截斷。`linktype` 為 pcap LINKTYPE
    （1 = Ethernet）。時間戳拆成秒與奈秒，避免浮點。 -/
structure Captured where
  tsSec : Nat
  tsNanos : Nat
  capLen : Nat
  origLen : Nat
  linktype : Nat
  data : ByteArray
  deriving Inhabited

/-- 把擷取的原始位元組依 linktype 解碼成協定層堆疊。 -/
def Captured.packet (c : Captured) : Except String Stack :=
  Stack.decodeLink c.linktype c.data

/-- 位元組前綴的十六進位字串（decode 失敗時顯示用）。 -/
private def hexPrefix (data : ByteArray) (n : Nat) : String := Id.run do
  let digits := "0123456789abcdef".toList.toArray
  let mut s := ""
  for i in [0 : min n data.size] do
    let b := data[i]!.toNat
    s := s.push digits[b / 16]! |>.push digits[b % 16]!
  return s

/-- `Captured` 的 Repr（`ByteArray` 無內建 Repr，故手寫；data 只顯示長度與 hex 前綴）。 -/
instance : Repr Captured where
  reprPrec c _ :=
    s!"Captured(tsSec={c.tsSec}, tsNanos={c.tsNanos}, capLen={c.capLen}, " ++
    s!"origLen={c.origLen}, linktype={c.linktype}, data=<{c.data.size} bytes {hexPrefix c.data 16}>)"

/-- 一行摘要：時間戳、擷取長度、封包 summary；
    decode 失敗時改顯示錯誤與資料的 hex 前綴。 -/
def Captured.summary (c : Captured) : String :=
  let ns := toString c.tsNanos
  let pad := String.ofList (List.replicate (9 - ns.length) '0')
  let ts := s!"{c.tsSec}.{pad}{ns}"
  match c.packet with
  | .ok pkt => s!"{ts} capLen={c.capLen} {pkt.summary}"
  | .error e => s!"{ts} capLen={c.capLen} decode error: {e} data={hexPrefix c.data 16}"

/-! ## classic pcap 寫入 -/

/-- 編碼 classic pcap：little-endian、µs 解析度（檔頭 bytes `d4 c3 b2 a1`）、
    version 2.4、thiszone／sigfigs 0、snaplen 262144、network = `linktype`。
    每筆寫 ts_sec、ts_usec（`tsNanos / 1000`，奈秒部分截斷）、
    incl_len（取 `data.size`，保證檔案自洽）、orig_len 與資料。 -/
def encodePcap (linktype : Nat) (caps : Array Captured) : ByteArray := Id.run do
  let mut out : ByteArray :=
    ByteArray.mk #[0xd4, 0xc3, 0xb2, 0xa1] ++
    u16le 2 ++ u16le 4 ++ u32le 0 ++ u32le 0 ++
    u32le 262144 ++ u32le linktype
  for c in caps do
    out := out ++ u32le c.tsSec ++ u32le (c.tsNanos / 1000) ++
      u32le c.data.size ++ u32le c.origLen ++ c.data
  return out

/-! ## classic pcap 讀取 -/

/-- 依 endian 讀 u16／u32（`isLE = true` 為 little-endian）。 -/
private def getU16 (isLE : Bool) (b : ByteArray) (i : Nat) : Except String Nat :=
  if isLE then getU16le b i else getU16be b i

private def getU32 (isLE : Bool) (b : ByteArray) (i : Nat) : Except String Nat :=
  if isLE then getU32le b i else getU32be b i

/-- classic pcap 記錄迴圈（fuel = 剩餘位元組數，保證終止）。 -/
private def decodePcapLoop (data : ByteArray) (isLE isNs : Bool) (linktype : Nat) :
    Nat → Nat → Array Captured → Except String (Nat × Array Captured)
  | 0, _, _ => .error "pcap: internal fuel exhausted"
  | fuel + 1, off, acc =>
    if off == data.size then
      .ok (linktype, acc)
    else if off + 16 > data.size then
      .error s!"pcap: truncated record header at offset {off}"
    else do
      let tsSec ← getU32 isLE data off
      let tsFrac ← getU32 isLE data (off + 4)
      let inclLen ← getU32 isLE data (off + 8)
      let origLen ← getU32 isLE data (off + 12)
      if off + 16 + inclLen > data.size then
        .error s!"pcap: truncated record data at offset {off} (incl_len={inclLen})"
      let bytes ← getBytes data (off + 16) inclLen
      let cap : Captured :=
        { tsSec := tsSec
          tsNanos := if isNs then tsFrac else tsFrac * 1000
          capLen := inclLen
          origLen := origLen
          linktype := linktype
          data := bytes }
      decodePcapLoop data isLE isNs linktype fuel (off + 16 + inclLen) (acc.push cap)

/-- 解碼 classic pcap，回傳 `(linktype, 封包陣列)`。
    以檔頭四個 bytes 判斷格式：
    `a1 b2 c3 d4` = BE µs、`d4 c3 b2 a1` = LE µs、
    `a1 b2 3c 4d` = BE ns、`4d 3c b2 a1` = LE ns。 -/
def decodePcapBytes (data : ByteArray) : Except String (Nat × Array Captured) := do
  if data.size < 24 then
    .error s!"pcap: file too short ({data.size} bytes, need 24-byte global header)"
  let m0 ← getU8 data 0
  let m1 ← getU8 data 1
  let m2 ← getU8 data 2
  let m3 ← getU8 data 3
  let (isLE, isNs) ←
    if m0 == 0xa1 && m1 == 0xb2 && m2 == 0xc3 && m3 == 0xd4 then .ok (false, false)
    else if m0 == 0xd4 && m1 == 0xc3 && m2 == 0xb2 && m3 == 0xa1 then .ok (true, false)
    else if m0 == 0xa1 && m1 == 0xb2 && m2 == 0x3c && m3 == 0x4d then .ok (false, true)
    else if m0 == 0x4d && m1 == 0x3c && m2 == 0xb2 && m3 == 0xa1 then .ok (true, true)
    else .error s!"pcap: bad magic {hexPrefix data 4}"
  let linktype ← getU32 isLE data 20
  decodePcapLoop data isLE isNs linktype (data.size + 1) 24 #[]

/-! ## pcapng 讀取 -/

/-- pcapng 一個 interface（IDB）的狀態：linktype 與時間戳解析度。
    解析度以 `(isPow2, exp)` 表示：`isPow2 = false` 時一 tick = 10⁻ᵉˣᵖ 秒，
    `true` 時一 tick = 2⁻ᵉˣᵖ 秒（`if_tsresol` 高位元為 1 的情形）。 -/
private structure Iface where
  linktype : Nat
  tsPow2 : Bool
  tsExp : Nat
  deriving Inhabited

/-- 把 EPB 的 64-bit tick 數換算成 `(tsSec, tsNanos)`。 -/
private def ticksToTs (iface : Iface) (ticks : Nat) : Nat × Nat :=
  let totalNanos :=
    if iface.tsPow2 then
      ticks * 1000000000 / 2 ^ iface.tsExp
    else if iface.tsExp ≤ 9 then
      ticks * 10 ^ (9 - iface.tsExp)
    else
      ticks / 10 ^ (iface.tsExp - 9)
  (totalNanos / 1000000000, totalNanos % 1000000000)

/-- 解析 IDB 的 options 區（`start` 到 `stop`），找 `if_tsresol`（code 9）。
    回傳 `(isPow2, exp)`，沒有該 option 時為預設 `(false, 6)`。 -/
private def parseTsResol (data : ByteArray) (isLE : Bool) :
    Nat → Nat → Nat → Except String (Bool × Nat)
  | 0, _, _ => .error "pcapng: internal fuel exhausted"
  | fuel + 1, pos, stop =>
    if pos == stop then
      .ok (false, 6)
    else if pos + 4 > stop then
      .error s!"pcapng: truncated IDB option header at offset {pos}"
    else do
      let code ← getU16 isLE data pos
      let len ← getU16 isLE data (pos + 2)
      if code == 0 then
        .ok (false, 6)
      else
        let padded := (len + 3) / 4 * 4
        if pos + 4 + padded > stop then
          .error s!"pcapng: truncated IDB option value at offset {pos}"
        else if code == 9 && len ≥ 1 then
          let v ← getU8 data (pos + 4)
          .ok (v ≥ 128, v % 128)
        else
          parseTsResol data isLE fuel (pos + 4 + padded) stop

/-- pcapng block 迴圈狀態。`endian` 在讀到第一個 SHB 前為 `none`；
    新的 SHB 會重設 interface 清單（新 section）。 -/
private structure NgState where
  endian : Option Bool
  ifaces : Array Iface
  firstLinktype : Option Nat
  caps : Array Captured
  deriving Inhabited

/-- pcapng block 迴圈（fuel = 剩餘位元組數，保證終止）。
    每個 block 檢查 total length 前後一致、4 位元組對齊、不超出檔案。 -/
private def decodePcapngLoop (data : ByteArray) :
    Nat → Nat → NgState → Except String (Nat × Array Captured)
  | 0, _, _ => .error "pcapng: internal fuel exhausted"
  | fuel + 1, off, st =>
    if off == data.size then
      match st.endian with
      | none => .error "pcapng: missing section header block"
      | some _ => .ok (st.firstLinktype.getD 1, st.caps)
    else if off + 12 > data.size then
      .error s!"pcapng: truncated block header at offset {off}"
    else do
      -- SHB 的 block type bytes 固定為 0a 0d 0d 0a（兩種 endian 相同），
      -- 先以此判斷，再由 byte-order magic 決定本 section 的 endian。
      let t0 ← getU8 data off
      let t1 ← getU8 data (off + 1)
      let t2 ← getU8 data (off + 2)
      let t3 ← getU8 data (off + 3)
      let isShb := t0 == 0x0a && t1 == 0x0d && t2 == 0x0d && t3 == 0x0a
      let isLE ←
        if isShb then
          if off + 16 > data.size then
            .error s!"pcapng: truncated section header block at offset {off}"
          else do
            let b0 ← getU8 data (off + 8)
            let b1 ← getU8 data (off + 9)
            let b2 ← getU8 data (off + 10)
            let b3 ← getU8 data (off + 11)
            -- byte-order magic 0x1A2B3C4D：LE 檔中 bytes 為 4d 3c 2b 1a，BE 為 1a 2b 3c 4d
            if b0 == 0x4d && b1 == 0x3c && b2 == 0x2b && b3 == 0x1a then .ok true
            else if b0 == 0x1a && b1 == 0x2b && b2 == 0x3c && b3 == 0x4d then .ok false
            else .error s!"pcapng: bad byte-order magic at offset {off + 8}"
        else
          match st.endian with
          | some e => .ok e
          | none => .error "pcapng: first block is not a section header block"
      let blockType ← getU32 isLE data off
      let totalLen ← getU32 isLE data (off + 4)
      if totalLen < 12 || totalLen % 4 != 0 then
        .error s!"pcapng: invalid block total length {totalLen} at offset {off}"
      if off + totalLen > data.size then
        .error s!"pcapng: truncated block at offset {off} (length {totalLen})"
      let trailing ← getU32 isLE data (off + totalLen - 4)
      if trailing != totalLen then
        .error s!"pcapng: block length mismatch at offset {off} ({totalLen} vs {trailing})"
      let bodyStart := off + 8
      let bodyEnd := off + totalLen - 4
      let bodyLen := bodyEnd - bodyStart
      let st' ←
        if isShb then
          -- 新 section：endian 更新、interface 清單重設
          .ok { st with endian := some isLE, ifaces := #[] }
        else if blockType == 1 then do
          -- IDB：linktype u16、reserved u16、snaplen u32、options…
          if bodyLen < 8 then
            .error s!"pcapng: truncated interface description block at offset {off}"
          let linktype ← getU16 isLE data bodyStart
          let (tsPow2, tsExp) ←
            parseTsResol data isLE (bodyLen + 1) (bodyStart + 8) bodyEnd
          let iface : Iface := { linktype, tsPow2, tsExp }
          .ok { st with
            ifaces := st.ifaces.push iface
            firstLinktype := st.firstLinktype.or (some linktype) }
        else if blockType == 6 then do
          -- EPB：interface id、timestamp 高/低 32-bit、capLen、origLen、data…
          if bodyLen < 20 then
            .error s!"pcapng: truncated enhanced packet block at offset {off}"
          let ifaceId ← getU32 isLE data bodyStart
          let tsHigh ← getU32 isLE data (bodyStart + 4)
          let tsLow ← getU32 isLE data (bodyStart + 8)
          let capLen ← getU32 isLE data (bodyStart + 12)
          let origLen ← getU32 isLE data (bodyStart + 16)
          let some iface := st.ifaces[ifaceId]? |
            .error s!"pcapng: EPB references unknown interface {ifaceId} at offset {off}"
          if capLen > bodyLen - 20 then
            .error s!"pcapng: EPB capLen {capLen} exceeds block at offset {off}"
          let bytes ← getBytes data (bodyStart + 20) capLen
          let (tsSec, tsNanos) := ticksToTs iface (tsHigh * 4294967296 + tsLow)
          let cap : Captured :=
            { tsSec, tsNanos, capLen, origLen, linktype := iface.linktype, data := bytes }
          .ok { st with caps := st.caps.push cap }
        else if blockType == 3 then do
          -- SPB：origLen u32、data…（屬於 interface 0、無時間戳）
          if bodyLen < 4 then
            .error s!"pcapng: truncated simple packet block at offset {off}"
          let origLen ← getU32 isLE data bodyStart
          let capLen := min origLen (bodyLen - 4)
          let bytes ← getBytes data (bodyStart + 4) capLen
          let linktype := (st.ifaces[0]?.map Iface.linktype).getD 1
          let cap : Captured :=
            { tsSec := 0, tsNanos := 0, capLen, origLen, linktype, data := bytes }
          .ok { st with caps := st.caps.push cap }
        else
          -- 其他 block（NRB、ISB、自訂 block…）跳過
          .ok st
      decodePcapngLoop data fuel (off + totalLen) st'

/-- 解碼 pcapng，回傳 `(第一個 IDB 的 linktype（無 IDB 時 1）, 封包陣列)`。
    支援 SHB（byte-order magic 判斷 endian）、IDB（含 `if_tsresol`）、
    EPB、SPB；多 interface 時每筆 `Captured.linktype` 依各自 IDB。 -/
def decodePcapngBytes (data : ByteArray) : Except String (Nat × Array Captured) :=
  if data.size == 0 then
    .error "pcapng: empty file"
  else
    decodePcapngLoop data (data.size + 1) 0
      { endian := none, ifaces := #[], firstLinktype := none, caps := #[] }

/-- 依檔頭 magic 自動分派 classic pcap／pcapng 解碼。 -/
def decodeCaptureBytes (data : ByteArray) : Except String (Nat × Array Captured) := do
  if data.size < 4 then
    .error s!"capture: file too short ({data.size} bytes)"
  let m0 ← getU8 data 0
  let m1 ← getU8 data 1
  let m2 ← getU8 data 2
  let m3 ← getU8 data 3
  if m0 == 0x0a && m1 == 0x0d && m2 == 0x0d && m3 == 0x0a then
    decodePcapngBytes data
  else
    decodePcapBytes data

/-! ## 檔案 IO -/

/-- 把封包陣列寫成 classic pcap 檔（LE、µs；見 `encodePcap`）。 -/
def wrpcap (path : String) (linktype : Nat) (caps : Array Captured) : IO Unit :=
  IO.FS.writeBinFile (System.FilePath.mk path) (encodePcap linktype caps)

/-- 讀取 pcap／pcapng 檔（依 magic 自動分派），回傳 `(linktype, 封包陣列)`。
    檔案不存在或格式錯誤都回 `Except.error`，不丟例外。 -/
def rdpcap (path : String) : IO (Except String (Nat × Array Captured)) := do
  try
    let bytes ← IO.FS.readBinFile (System.FilePath.mk path)
    return decodeCaptureBytes bytes
  catch e =>
    return .error s!"rdpcap {path}: {e}"

end Packet
