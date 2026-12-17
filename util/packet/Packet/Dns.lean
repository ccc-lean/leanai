import Packet.Codec
import Packet.Addr

/-! # DNS 訊息編解碼（Packet.Dns）

DNS（RFC 1035）訊息的結構與編解碼：`DnsMsg.encode` 逐 label 寫出名稱
（不做壓縮）；`DnsMsg.decode` 支援名稱壓縮指標，並防指標迴圈與越界，
截斷或格式錯誤一律回 `Except.error`，不 crash。 -/

namespace Packet

/-! ## 常見記錄型別常數 -/

/-- A 記錄（IPv4 位址）。 -/
def dnsTypeA : Nat := 1

/-- NS 記錄（名稱伺服器）。 -/
def dnsTypeNS : Nat := 2

/-- CNAME 記錄（別名）。 -/
def dnsTypeCNAME : Nat := 5

/-- MX 記錄（郵件交換）。 -/
def dnsTypeMX : Nat := 15

/-- TXT 記錄（文字）。 -/
def dnsTypeTXT : Nat := 16

/-- AAAA 記錄（IPv6 位址）。 -/
def dnsTypeAAAA : Nat := 28

/-- 記錄型別的顯示名稱；未知型別顯示為 `TYPE<n>`。 -/
def dnsTypeName (t : Nat) : String :=
  if t == dnsTypeA then "A"
  else if t == dnsTypeNS then "NS"
  else if t == dnsTypeCNAME then "CNAME"
  else if t == dnsTypeMX then "MX"
  else if t == dnsTypeTXT then "TXT"
  else if t == dnsTypeAAAA then "AAAA"
  else s!"TYPE{t}"

/-! ## 訊息結構 -/

/-- DNS 查詢問題（question section 的一筆）。 -/
structure DnsQuestion where
  name : String
  qtype : Nat
  qclass : Nat := 1
  deriving Repr, Inhabited

/-- DNS 資源記錄（answer / authority / additional section 的一筆）。
    `rdata` 為原始位元組，依 `rtype` 用 `a?` / `aaaa?` / `cname?` 解讀。 -/
structure DnsRR where
  name : String
  rtype : Nat
  rclass : Nat := 1
  ttl : Nat := 0
  rdata : ByteArray
  deriving Inhabited

/-- `ByteArray` 沒有內建 `Repr`，故手寫：rdata 以 hex 顯示。 -/
instance : Repr DnsRR where
  reprPrec rr _ :=
    "{ name := " ++ repr rr.name ++ ", rtype := " ++ repr rr.rtype ++
    ", rclass := " ++ repr rr.rclass ++ ", ttl := " ++ repr rr.ttl ++
    ", rdata := 0x" ++ toHex rr.rdata ++ " }"

/-- DNS 訊息：標頭旗標加四個 section。預設值為一筆標準查詢
    （`qr = false`、`rd = true`）。 -/
structure DnsMsg where
  id : Nat := 0
  qr : Bool := false
  opcode : Nat := 0
  aa : Bool := false
  tc : Bool := false
  rd : Bool := true
  ra : Bool := false
  rcode : Nat := 0
  questions : Array DnsQuestion := #[]
  answers : Array DnsRR := #[]
  authorities : Array DnsRR := #[]
  additionals : Array DnsRR := #[]
  deriving Repr, Inhabited

/-! ## 名稱編解碼 -/

/-- 編碼網域名稱：逐 label 寫「長度 byte + label 位元組」，尾端補零。
    空名稱與 `"."` 編成單一零 byte（根）；label 超過 63 bytes 截斷。
    不做名稱壓縮。 -/
private def encodeName (name : String) : ByteArray := Id.run do
  let labels := (name.splitOn ".").filter (fun l => !l.isEmpty)
  let mut out : ByteArray := ByteArray.empty
  for label in labels do
    let bs := (asciiBytes label).extract 0 (min label.length 63)
    out := out ++ u8 bs.size ++ bs
  return out ++ u8 0

/-- 解碼名稱的遞迴核心（以 fuel 防壓縮指標迴圈）。
    `pos` 為目前讀取位置；`labels` 為已讀到的 label；`next` 為名稱在
    原始串流中結束後的位置（遇到壓縮指標時定為指標之後，否則為尾端
    零之後）。回傳點分名稱與 `next` 位置。 -/
private def readNameAux (b : ByteArray) : Nat → Nat → List String → Option Nat →
    Except String (String × Nat)
  | 0, _, _, _ => .error "DNS name: compression pointer loop or name too long"
  | fuel + 1, pos, labels, next => do
    let len ← getU8 b pos
    if len == 0 then
      return (".".intercalate labels, next.getD (pos + 1))
    else if len ≥ 0xc0 then
      -- 壓縮指標：14-bit offset 指向訊息內先前出現的名稱
      let lo ← getU8 b (pos + 1)
      let ptr := (len % 0x40) * 256 + lo
      if ptr ≥ b.size then
        throw s!"DNS name: compression pointer {ptr} out of bounds (size {b.size})"
      readNameAux b fuel ptr labels (next.or (some (pos + 2)))
    else if len ≥ 0x40 then
      throw s!"DNS name: reserved label type 0x{toHex (u8 len)} at offset {pos}"
    else
      let raw ← getBytes b (pos + 1) len
      let label := (String.fromUTF8? raw).getD (bytesToAscii raw)
      readNameAux b fuel (pos + 1 + len) (labels ++ [label]) next

/-- 從 offset `pos` 解碼名稱（支援壓縮指標）。
    回傳名稱與名稱之後的位置。 -/
private def readName (b : ByteArray) (pos : Nat) : Except String (String × Nat) :=
  -- fuel 上限：每步至少消耗一個 label 或一次指標跳躍，合法名稱的步數
  -- 不超過訊息長度加 label 數上限；取寬鬆值即可防迴圈。
  readNameAux b (b.size + 512) pos [] none

/-! ## 訊息編碼 -/

namespace DnsMsg

/-- 編碼成 DNS wire format：12-byte 標頭（旗標與四個 section 的筆數）
    加各 section。名稱不壓縮；數值欄位取模截斷到欄位寬度。 -/
def encode (m : DnsMsg) : ByteArray := Id.run do
  let flags : Nat :=
    (if m.qr then 0x8000 else 0) + (m.opcode % 16) * 0x800 +
    (if m.aa then 0x0400 else 0) + (if m.tc then 0x0200 else 0) +
    (if m.rd then 0x0100 else 0) + (if m.ra then 0x0080 else 0) +
    (m.rcode % 16)
  let mut out : ByteArray :=
    u16be m.id ++ u16be flags ++
    u16be m.questions.size ++ u16be m.answers.size ++
    u16be m.authorities.size ++ u16be m.additionals.size
  for q in m.questions do
    out := out ++ encodeName q.name ++ u16be q.qtype ++ u16be q.qclass
  for sec in [m.answers, m.authorities, m.additionals] do
    for rr in sec do
      out := out ++ encodeName rr.name ++ u16be rr.rtype ++ u16be rr.rclass ++
        u32be rr.ttl ++ u16be rr.rdata.size ++ rr.rdata
  return out

/-! ## 訊息解碼 -/

/-- 依序解碼 `count` 筆 question（內部輔助）。 -/
private def parseQuestions (b : ByteArray) :
    Nat → Nat → Array DnsQuestion → Except String (Array DnsQuestion × Nat)
  | 0, pos, acc => .ok (acc, pos)
  | count + 1, pos, acc => do
    let (name, pos) ← readName b pos
    let qtype ← getU16be b pos
    let qclass ← getU16be b (pos + 2)
    parseQuestions b count (pos + 4) (acc.push { name, qtype, qclass })

/-- 依序解碼 `count` 筆資源記錄（內部輔助）。 -/
private def parseRRs (b : ByteArray) :
    Nat → Nat → Array DnsRR → Except String (Array DnsRR × Nat)
  | 0, pos, acc => .ok (acc, pos)
  | count + 1, pos, acc => do
    let (name, pos) ← readName b pos
    let rtype ← getU16be b pos
    let rclass ← getU16be b (pos + 2)
    let ttl ← getU32be b (pos + 4)
    let rdlen ← getU16be b (pos + 8)
    let rdata ← getBytes b (pos + 10) rdlen
    parseRRs b count (pos + 10 + rdlen)
      (acc.push { name, rtype, rclass, ttl, rdata })

/-- 解碼 DNS wire format。支援名稱壓縮指標；截斷、指標越界或迴圈
    一律回 error，不 crash。尾端多餘位元組忽略。 -/
def decode (b : ByteArray) : Except String DnsMsg := do
  let id ← getU16be b 0
  let flags ← getU16be b 2
  let qd ← getU16be b 4
  let an ← getU16be b 6
  let ns ← getU16be b 8
  let ar ← getU16be b 10
  let (questions, pos) ← parseQuestions b qd 12 #[]
  let (answers, pos) ← parseRRs b an pos #[]
  let (authorities, pos) ← parseRRs b ns pos #[]
  let (additionals, _) ← parseRRs b ar pos #[]
  return {
    id
    qr := flags / 0x8000 % 2 == 1
    opcode := flags / 0x800 % 16
    aa := flags / 0x400 % 2 == 1
    tc := flags / 0x200 % 2 == 1
    rd := flags / 0x100 % 2 == 1
    ra := flags / 0x80 % 2 == 1
    rcode := flags % 16
    questions, answers, authorities, additionals }

/-- 建立一筆標準查詢訊息（`rd = true`，單一 question）。 -/
def query (name : String) (qtype : Nat := 1) (id : Nat := 0x1234) : DnsMsg :=
  { id, questions := #[{ name, qtype }] }

end DnsMsg

/-! ## 資源記錄的 rdata 解讀 -/

namespace DnsRR

/-- A 記錄的 IPv4 位址（`rtype = 1` 且 rdata 恰 4 bytes 時）。 -/
def a? (rr : DnsRR) : Option IPv4Addr :=
  if rr.rtype == dnsTypeA then IPv4Addr.ofBytes? rr.rdata else none

/-- AAAA 記錄的 IPv6 位址（`rtype = 28` 且 rdata 恰 16 bytes 時）。 -/
def aaaa? (rr : DnsRR) : Option IPv6Addr :=
  if rr.rtype == dnsTypeAAAA then IPv6Addr.ofBytes? rr.rdata else none

/-- 解碼 rdata 內的未壓縮名稱（內部輔助）；遇到壓縮指標回 `none`，
    因為指標是相對整個訊息的 offset，單看 rdata 無法解讀。 -/
private def plainNameAux (b : ByteArray) : Nat → Nat → List String → Option String
  | 0, _, _ => none
  | fuel + 1, pos, labels => do
    let len ← (getU8 b pos).toOption
    if len == 0 then
      some (".".intercalate labels)
    else if len ≥ 0x40 then
      none
    else
      let raw ← (getBytes b (pos + 1) len).toOption
      let label := (String.fromUTF8? raw).getD (bytesToAscii raw)
      plainNameAux b fuel (pos + 1 + len) (labels ++ [label])

/-- CNAME 記錄的目標名稱（`rtype = 5` 時）。
    注意：rdata 內的名稱若使用壓縮指標（相對整個訊息），此處無法解讀，
    回 `none`；`DnsMsg.decode` 保留的 rdata 原始位元組不受影響。 -/
def cname? (rr : DnsRR) : Option String :=
  if rr.rtype == dnsTypeCNAME then
    plainNameAux rr.rdata (rr.rdata.size + 64) 0 []
  else none

end DnsRR

/-- 一行摘要，如 `"DNS Q example.com A"` 或
    `"DNS R example.com A 1.2.3.4"`。 -/
def DnsMsg.summary (m : DnsMsg) : String :=
  if !m.qr then
    match m.questions[0]? with
    | some q => s!"DNS Q {q.name} {dnsTypeName q.qtype}"
    | none => "DNS Q"
  else
    match m.answers[0]? with
    | some rr =>
      let value :=
        match rr.a?, rr.aaaa?, rr.cname? with
        | some ip, _, _ => toString ip
        | _, some ip, _ => toString ip
        | _, _, some target => target
        | _, _, _ => toHex rr.rdata
      s!"DNS R {rr.name} {dnsTypeName rr.rtype} {value}"
    | none =>
      match m.questions[0]? with
      | some q =>
        if m.rcode == 0 then s!"DNS R {q.name} {dnsTypeName q.qtype} (no answer)"
        else s!"DNS R {q.name} {dnsTypeName q.qtype} rcode={m.rcode}"
      | none => s!"DNS R rcode={m.rcode}"


end Packet
