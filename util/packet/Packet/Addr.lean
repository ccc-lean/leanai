import Packet.Codec

/-! # 網路位址型別（Packet.Addr）

MAC、IPv4、IPv6 位址的結構、文字解析（`parse?`）、顯示（`ToString`）
與位元組互轉。解析失敗回 `none`，不 crash；`ofBytes?` 要求位元組長度
恰好符合位址長度（MAC 6、IPv4 4、IPv6 16），否則回 `none`。 -/

namespace Packet

/-! ## 解析小工具 -/

/-- 解析 1–2 位 hex 數字成 byte 值（0–255）；格式不符回 `none`。 -/
private def parseHexByte (s : String) : Option Nat := do
  if s.isEmpty || s.length > 2 then none
  let bs ← (fromHex (if s.length == 1 then "0" ++ s else s)).toOption
  if bs.size == 1 then some bs[0]!.toNat else none

/-- 解析 1–4 位 hex 數字成 16-bit 值（0–65535）；格式不符回 `none`。 -/
private def parseHexGroup (s : String) : Option Nat := do
  if s.isEmpty || s.length > 4 then none
  let padded := String.ofList (List.replicate (4 - s.length) '0') ++ s
  let bs ← (fromHex padded).toOption
  (getU16be bs 0).toOption

/-- 解析十進位 byte（0–255）；空字串、非數字或超出範圍回 `none`。 -/
private def parseDecByte (s : String) : Option Nat := do
  if s.isEmpty || s.length > 3 then none
  if !s.toList.all Char.isDigit then none
  let v ← s.toNat?
  if v ≤ 255 then some v else none

/-- 值（0–255）格式化成 2 位小寫 hex。 -/
private def hex2 (v : Nat) : String :=
  toHex (u8 v)

/-- 值格式化成小寫 hex，不補零（0 → `"0"`）。 -/
private def hexNat (v : Nat) : String :=
  String.ofList (Nat.toDigits 16 v)

/-! ## MAC 位址 -/

/-- Ethernet MAC 位址（6 bytes）。 -/
structure MacAddr where
  a : UInt8
  b : UInt8
  c : UInt8
  d : UInt8
  e : UInt8
  f : UInt8
  deriving BEq, Repr, Inhabited

namespace MacAddr

/-- 解析 `"aa:bb:cc:dd:ee:ff"` 格式；也容忍 `'-'` 分隔與大寫 hex。
    每段 1–2 位 hex，必須恰好 6 段。 -/
def parse? (s : String) : Option MacAddr := do
  let parts := if s.contains '-' then s.splitOn "-" else s.splitOn ":"
  match parts with
  | [p1, p2, p3, p4, p5, p6] =>
    let a ← parseHexByte p1
    let b ← parseHexByte p2
    let c ← parseHexByte p3
    let d ← parseHexByte p4
    let e ← parseHexByte p5
    let f ← parseHexByte p6
    return ⟨a.toUInt8, b.toUInt8, c.toUInt8, d.toUInt8, e.toUInt8, f.toUInt8⟩
  | _ => none

/-- 小寫冒號格式，如 `"aa:bb:cc:dd:ee:ff"`。 -/
instance : ToString MacAddr where
  toString m :=
    ":".intercalate [hex2 m.a.toNat, hex2 m.b.toNat, hex2 m.c.toNat,
      hex2 m.d.toNat, hex2 m.e.toNat, hex2 m.f.toNat]

/-- 6 bytes 的位元組表示（網路順序）。 -/
def bytes (m : MacAddr) : ByteArray :=
  ByteArray.mk #[m.a, m.b, m.c, m.d, m.e, m.f]

/-- 從恰好 6 bytes 建立 MAC 位址；長度不符回 `none`。 -/
def ofBytes? (b : ByteArray) : Option MacAddr :=
  if b.size == 6 then some ⟨b[0]!, b[1]!, b[2]!, b[3]!, b[4]!, b[5]!⟩ else none

/-- 廣播位址 `ff:ff:ff:ff:ff:ff`。 -/
def broadcast : MacAddr := ⟨0xff, 0xff, 0xff, 0xff, 0xff, 0xff⟩

/-- 全零位址 `00:00:00:00:00:00`。 -/
def zero : MacAddr := ⟨0, 0, 0, 0, 0, 0⟩

end MacAddr

/-! ## IPv4 位址 -/

/-- IPv4 位址（4 bytes）。 -/
structure IPv4Addr where
  a : UInt8
  b : UInt8
  c : UInt8
  d : UInt8
  deriving BEq, Repr, Inhabited

namespace IPv4Addr

/-- 解析 `"192.168.1.1"` 點分十進位格式；必須恰好 4 段、每段 0–255。 -/
def parse? (s : String) : Option IPv4Addr := do
  match s.splitOn "." with
  | [p1, p2, p3, p4] =>
    let a ← parseDecByte p1
    let b ← parseDecByte p2
    let c ← parseDecByte p3
    let d ← parseDecByte p4
    return ⟨a.toUInt8, b.toUInt8, c.toUInt8, d.toUInt8⟩
  | _ => none

/-- 點分十進位格式，如 `"192.168.1.1"`。 -/
instance : ToString IPv4Addr where
  toString ip := s!"{ip.a.toNat}.{ip.b.toNat}.{ip.c.toNat}.{ip.d.toNat}"

/-- 4 bytes 的位元組表示（網路順序）。 -/
def bytes (ip : IPv4Addr) : ByteArray :=
  ByteArray.mk #[ip.a, ip.b, ip.c, ip.d]

/-- 從恰好 4 bytes 建立 IPv4 位址；長度不符回 `none`。 -/
def ofBytes? (b : ByteArray) : Option IPv4Addr :=
  if b.size == 4 then some ⟨b[0]!, b[1]!, b[2]!, b[3]!⟩ else none

/-- 廣播位址 `255.255.255.255`。 -/
def broadcast : IPv4Addr := ⟨255, 255, 255, 255⟩

/-- 本機迴路位址 `127.0.0.1`。 -/
def loopback : IPv4Addr := ⟨127, 0, 0, 1⟩

/-- 未指定位址 `0.0.0.0`。 -/
def any : IPv4Addr := ⟨0, 0, 0, 0⟩

end IPv4Addr

/-! ## IPv6 位址 -/

/-- IPv6 位址（8 組 16-bit，共 16 bytes）。 -/
structure IPv6Addr where
  g0 : UInt16
  g1 : UInt16
  g2 : UInt16
  g3 : UInt16
  g4 : UInt16
  g5 : UInt16
  g6 : UInt16
  g7 : UInt16
  deriving BEq, Repr, Inhabited

namespace IPv6Addr

/-- 8 組值依序排成的陣列（內部輔助）。 -/
private def groups (ip : IPv6Addr) : Array Nat :=
  #[ip.g0.toNat, ip.g1.toNat, ip.g2.toNat, ip.g3.toNat,
    ip.g4.toNat, ip.g5.toNat, ip.g6.toNat, ip.g7.toNat]

/-- 從恰好 8 組值建立 IPv6 位址；組數不符回 `none`（內部輔助）。 -/
private def ofGroups? (gs : List Nat) : Option IPv6Addr :=
  match gs with
  | [a, b, c, d, e, f, g, h] =>
    some ⟨a.toUInt16, b.toUInt16, c.toUInt16, d.toUInt16,
      e.toUInt16, f.toUInt16, g.toUInt16, h.toUInt16⟩
  | _ => none

/-- 解析以 `':'` 分隔的 hex 組清單；空字串視為零組（`::` 的一側）。
    任一組格式不符回 `none`（內部輔助）。 -/
private def parseGroups (s : String) : Option (List Nat) :=
  if s.isEmpty then some []
  else (s.splitOn ":").mapM parseHexGroup

/-- 解析 IPv6 位址，支援完整格式（`2001:db8:0:0:0:0:2:1`）與
    `::` 壓縮（`2001:db8::2:1`、`::1`、`fe80::`）。`::` 最多出現一次，
    且必須至少壓縮一組零。不支援內嵌 IPv4（如 `::ffff:1.2.3.4`）。 -/
def parse? (s : String) : Option IPv6Addr := do
  match s.splitOn "::" with
  | [whole] =>
    -- 無壓縮：必須恰好 8 組
    let gs ← parseGroups whole
    if gs.length == 8 then ofGroups? gs else none
  | [left, right] =>
    let lg ← parseGroups left
    let rg ← parseGroups right
    -- `::` 至少代表一組零，故兩側合計至多 7 組
    if lg.length + rg.length ≤ 7 then
      ofGroups? (lg ++ List.replicate (8 - lg.length - rg.length) 0 ++ rg)
    else none
  | _ => none

/-- 標準文字格式：小寫 hex 不補零，最長的連續零段（至少 2 組，
    同長取最先出現者）壓縮成 `::`。全零為 `"::"`。 -/
instance : ToString IPv6Addr where
  toString ip := Id.run do
    let gs := ip.groups
    -- 找最長連續零段
    let mut bestStart : Nat := 0
    let mut bestLen : Nat := 0
    let mut curStart : Nat := 0
    let mut curLen : Nat := 0
    for i in [0:8] do
      if gs[i]! == 0 then
        if curLen == 0 then curStart := i
        curLen := curLen + 1
        if curLen > bestLen then
          bestLen := curLen
          bestStart := curStart
      else
        curLen := 0
    let part (lo hi : Nat) : String :=
      ":".intercalate ((List.range (hi - lo)).map (fun k => hexNat gs[lo + k]!))
    if bestLen < 2 then
      return part 0 8
    else if bestLen == 8 then
      return "::"
    else if bestStart == 0 then
      return "::" ++ part bestLen 8
    else if bestStart + bestLen == 8 then
      return part 0 bestStart ++ "::"
    else
      return part 0 bestStart ++ "::" ++ part (bestStart + bestLen) 8

/-- 16 bytes 的位元組表示（網路順序，每組 big-endian）。 -/
def bytes (ip : IPv6Addr) : ByteArray :=
  ip.groups.foldl (fun acc g => acc ++ u16be g) ByteArray.empty

/-- 從恰好 16 bytes 建立 IPv6 位址；長度不符回 `none`。 -/
def ofBytes? (b : ByteArray) : Option IPv6Addr := do
  if b.size != 16 then none
  let gs ← (List.range 8).mapM (fun i => (getU16be b (2 * i)).toOption)
  ofGroups? gs

/-- 本機迴路位址 `::1`。 -/
def loopback : IPv6Addr := ⟨0, 0, 0, 0, 0, 0, 0, 1⟩

/-- 未指定位址 `::`。 -/
def any : IPv6Addr := ⟨0, 0, 0, 0, 0, 0, 0, 0⟩

end IPv6Addr

end Packet
