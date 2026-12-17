import Packet.Codec
import Packet.Addr
import Packet.Dns

/-! # 封包層（Layer）與堆疊（Stack）：scapy 式的組裝／解析核心

對應 Python scapy 的 `Ether()/IP()/UDP()/DNS()` 寫法：

```lean
let pkt : Stack :=
  ether dst src / ipv4 src dst / udp 12345 53 / dnsQuery "example.com"
pkt.encode    -- ByteArray；ethertype／proto／長度／checksum 自動填
pkt.summary   -- "Ether .. > .. / IP .. > .. / UDP 12345 > 53 / DNS .."
pkt.show      -- 逐層多行欄位（仿 scapy show()）
Stack.decode bytes   -- Ethernet 起頭逐層解析，未知協定保留為 Raw
```

堆疊運算子 `/` 以 `HDiv` 實例實作（Layer/Layer、Stack/Layer、
Layer/Stack、Stack/Stack → Stack），不新增 notation，
因此一般 `Nat` 除法（`7 / 2 = 3`）完全不受影響。

自動填入規則：欄位為 `none` 時依下一層推斷／計算；
欄位為 `some v` 時尊重使用者給的值、不覆寫
（decode 時這些欄位會填入實際值，使 decode → encode roundtrip 穩定）。

已知限制：
- ICMP／ICMPv6 一律用 echo 佈局（type, code, checksum, id, seq, body）；
  其他 type 的第 4–7 byte 在 RFC 中語意不同（如 destination unreachable
  的 unused 欄位），在此仍以 id/seq 呈現，bytes 本身不遺失。
- IPv6 extension header（hop-by-hop、routing、fragment 等）不解析，
  整段 payload 保留為 Raw。
- TCP 上的 DNS 不處理 2-byte 長度前綴（RFC 1035 §4.2.2）；
  port 53 的 payload 直接嘗試 DNS decode，失敗保留 Raw。
- IPv4／TCP options 最多 40 bytes，超過截斷；encode 時補零至 4 的倍數。
- IPv4 fragment 不重組；非首片的 payload 依 proto 解析可能無意義，
  但 bytes 保留在對應層或 Raw 中。 -/

namespace Packet

/-! ## 各層結構 -/

/-- Ethernet II 標頭（14 bytes）。`ethertype = none` 時依下一層自動填。 -/
structure Ether where
  dst : MacAddr
  src : MacAddr
  ethertype : Option Nat := none
  deriving Inhabited

/-- 802.1Q VLAN tag（4 bytes：TPID 由前一層 Ether 的 ethertype 0x8100 表示，
    本層編碼 TCI + 內層 ethertype）。 -/
structure Vlan where
  pcp : Nat := 0
  dei : Bool := false
  vid : Nat := 0
  ethertype : Option Nat := none
  deriving Inhabited

/-- ARP（Ethernet/IPv4 形式，28 bytes）。op：1 = request、2 = reply。 -/
structure Arp where
  op : Nat := 1
  sha : MacAddr
  spa : IPv4Addr
  tha : MacAddr := MacAddr.zero
  tpa : IPv4Addr
  htype : Nat := 1
  ptype : Nat := 0x0800
  deriving Inhabited

/-- IPv4 標頭。`proto = none` 時依下一層自動填（icmp=1、tcp=6、udp=17）；
    `checksum = none` 時自動計算 header checksum。 -/
structure IPv4 where
  src : IPv4Addr
  dst : IPv4Addr
  ttl : Nat := 64
  id : Nat := 0
  tos : Nat := 0
  flagsFrag : Nat := 0
  proto : Option Nat := none
  options : ByteArray := ByteArray.empty
  checksum : Option Nat := none
  deriving Inhabited

/-- IPv6 標頭（40 bytes）。`nextHeader = none` 時依下一層自動填
    （tcp=6、udp=17、icmpv6=58）。 -/
structure IPv6 where
  src : IPv6Addr
  dst : IPv6Addr
  hopLimit : Nat := 64
  trafficClass : Nat := 0
  flowLabel : Nat := 0
  nextHeader : Option Nat := none
  deriving Inhabited

/-- ICMP（echo 佈局：type, code, checksum, id, seq, body）。
    type：8 = echo request、0 = echo reply。 -/
structure Icmp where
  type : Nat := 8
  code : Nat := 0
  id : Nat := 0
  seq : Nat := 0
  body : ByteArray := ByteArray.empty
  checksum : Option Nat := none
  deriving Inhabited

/-- ICMPv6（同 Icmp 佈局；type：128 = echo request、129 = echo reply）。
    checksum 含 IPv6 pseudo-header（堆疊中有 IPv6 層時）。 -/
structure Icmpv6 where
  type : Nat := 128
  code : Nat := 0
  id : Nat := 0
  seq : Nat := 0
  body : ByteArray := ByteArray.empty
  checksum : Option Nat := none
  deriving Inhabited

/-- UDP 標頭（8 bytes）。`checksum = none` 時含 IP pseudo-header 自動計算
    （依堆疊中最近的 IP 層；無 IP 層時填 0，表示不使用 checksum）。 -/
structure Udp where
  srcPort : Nat
  dstPort : Nat
  checksum : Option Nat := none
  deriving Inhabited

/-- TCP 標頭。flags 預設 0x02（SYN）；常用值見 Packet.Transport 的 tcpSyn 等常數。
    `checksum = none` 時含 IP pseudo-header 自動計算
    （無 IP 層時只對 TCP 段本身計算）。 -/
structure Tcp where
  srcPort : Nat
  dstPort : Nat
  seq : Nat := 0
  ack : Nat := 0
  flags : Nat := 0x02
  window : Nat := 65535
  urgent : Nat := 0
  options : ByteArray := ByteArray.empty
  checksum : Option Nat := none
  deriving Inhabited

/-- 一個協定層。未知協定或無法解析的尾巴以 `raw` 保留，不遺失 bytes。 -/
inductive Layer where
  | ether (e : Ether)
  | vlan (v : Vlan)
  | arp (a : Arp)
  | ipv4 (i : IPv4)
  | ipv6 (i : IPv6)
  | icmp (i : Icmp)
  | icmpv6 (i : Icmpv6)
  | udp (u : Udp)
  | tcp (t : Tcp)
  | dns (d : DnsMsg)
  | raw (b : ByteArray)
  deriving Inhabited

/-- 封包堆疊：由外而內的層列表，如 `[Ether, IPv4, Udp, Dns]`。 -/
structure Stack where
  layers : List Layer
  deriving Inhabited

/-! ## Builders（回傳 Layer，供 `/` 堆疊） -/

/-- Ethernet 層；ethertype 依下一層自動填。 -/
def ether (dst src : MacAddr) : Layer := Layer.ether { dst, src }

/-- VLAN 層（vid 0–4095）。 -/
def vlan (vid : Nat) : Layer := Layer.vlan { vid }

/-- ARP request：who-has `tpa` tell `spa`。 -/
def arpRequest (sha : MacAddr) (spa tpa : IPv4Addr) : Layer :=
  Layer.arp { op := 1, sha, spa, tpa }

/-- ARP reply：`spa` is-at `sha`。 -/
def arpReply (sha : MacAddr) (spa : IPv4Addr) (tha : MacAddr) (tpa : IPv4Addr) : Layer :=
  Layer.arp { op := 2, sha, spa, tha, tpa }

/-- IPv4 層；proto／checksum／totalLength 自動填。 -/
def ipv4 (src dst : IPv4Addr) : Layer := Layer.ipv4 { src, dst }

/-- IPv6 層；nextHeader／payloadLength 自動填。 -/
def ipv6 (src dst : IPv6Addr) : Layer := Layer.ipv6 { src, dst }

/-- ICMP echo request（type 8）。 -/
def icmpEcho (id seq : Nat) (body : ByteArray := ByteArray.empty) : Layer :=
  Layer.icmp { type := 8, id, seq, body }

/-- ICMPv6 echo request（type 128）。 -/
def icmpv6Echo (id seq : Nat) (body : ByteArray := ByteArray.empty) : Layer :=
  Layer.icmpv6 { type := 128, id, seq, body }

/-- UDP 層；length／checksum 自動填。 -/
def udp (srcPort dstPort : Nat) : Layer := Layer.udp { srcPort, dstPort }

/-- TCP 層（預設 SYN）；dataOffset／checksum 自動填。 -/
def tcp (srcPort dstPort : Nat) : Layer := Layer.tcp { srcPort, dstPort }

/-- DNS 層（已組好的訊息）。 -/
def dns (m : DnsMsg) : Layer := Layer.dns m

/-- DNS 查詢層（qtype 預設 1 = A）。 -/
def dnsQuery (name : String) (qtype : Nat := 1) : Layer :=
  Layer.dns (DnsMsg.query name qtype)

/-- 原始 bytes 層。 -/
def raw (b : ByteArray) : Layer := Layer.raw b

/-- 原始字串層（ASCII bytes）。 -/
def rawStr (s : String) : Layer := Layer.raw (asciiBytes s)

/-! ## 堆疊運算子 `/`（HDiv 實例）

`ether .. / ipv4 .. / udp .. / rawStr ".."`：`/` 為左結合，
Stack/Layer 實例負責往後附加，結果型別為 Stack。
不新增 notation，Nat 等既有除法不受影響。 -/

instance : HDiv Layer Layer Stack := ⟨fun a b => ⟨[a, b]⟩⟩
instance : HDiv Stack Layer Stack := ⟨fun s l => ⟨s.layers ++ [l]⟩⟩
instance : HDiv Layer Stack Stack := ⟨fun l s => ⟨l :: s.layers⟩⟩
instance : HDiv Stack Stack Stack := ⟨fun a b => ⟨a.layers ++ b.layers⟩⟩

/-- 單層堆疊。 -/
def Stack.ofLayer (l : Layer) : Stack := ⟨[l]⟩

/-! ## Encode -/

/-- options 補零至 4 的倍數（最多 40 bytes，IPv4/TCP 標頭上限）。 -/
private def padOptions (b : ByteArray) : ByteArray :=
  let b := if b.size > 40 then b.extract 0 40 else b
  let r := b.size % 4
  if r == 0 then b
  else b ++ ByteArray.mk (Array.replicate (4 - r) 0)

/-- 依下一層推斷 ethertype；無下一層或未知層回 0。 -/
private def inferEthertype : Option Layer → Nat
  | some (Layer.arp _) => 0x0806
  | some (Layer.ipv4 _) => 0x0800
  | some (Layer.ipv6 _) => 0x86dd
  | some (Layer.vlan _) => 0x8100
  | _ => 0

/-- 依下一層推斷 IPv4 proto；未知層回 0。 -/
private def inferProto : Option Layer → Nat
  | some (Layer.icmp _) => 1
  | some (Layer.tcp _) => 6
  | some (Layer.udp _) => 17
  | some (Layer.icmpv6 _) => 58
  | _ => 0

/-- 依下一層推斷 IPv6 nextHeader；未知層回 59（no next header）。 -/
private def inferNextHeader : Option Layer → Nat
  | some (Layer.tcp _) => 6
  | some (Layer.udp _) => 17
  | some (Layer.icmpv6 _) => 58
  | some (Layer.icmp _) => 1
  | _ => 59

/-- pseudo-header 計算所需的 IP 上下文（堆疊中最近的 IP 層）。 -/
private inductive IpCtx where
  | v4 (src dst : IPv4Addr)
  | v6 (src dst : IPv6Addr)

/-- IPv4 pseudo-header（12 bytes）。 -/
private def pseudoV4 (src dst : IPv4Addr) (proto len : Nat) : ByteArray :=
  src.bytes ++ dst.bytes ++ u8 0 ++ u8 proto ++ u16be len

/-- IPv6 pseudo-header（40 bytes）。 -/
private def pseudoV6 (src dst : IPv6Addr) (nextHeader len : Nat) : ByteArray :=
  src.bytes ++ dst.bytes ++ u32be len ++ u8 0 ++ u8 0 ++ u8 0 ++ u8 nextHeader

/-- 依上下文組 pseudo-header；無 IP 層回 none。 -/
private def pseudoHeader : Option IpCtx → Nat → Nat → Option ByteArray
  | some (IpCtx.v4 src dst), proto, len => some (pseudoV4 src dst proto len)
  | some (IpCtx.v6 src dst), proto, len => some (pseudoV6 src dst proto len)
  | none, _, _ => none

/-- 逐層 encode；`ctx` 為最近的 IP 層（供 UDP/TCP/ICMPv6 checksum）。 -/
private def encodeLayers (ctx : Option IpCtx) : List Layer → ByteArray
  | [] => ByteArray.empty
  | Layer.ether e :: rest =>
    let et := e.ethertype.getD (inferEthertype rest.head?)
    e.dst.bytes ++ e.src.bytes ++ u16be et ++ encodeLayers ctx rest
  | Layer.vlan v :: rest =>
    let et := v.ethertype.getD (inferEthertype rest.head?)
    let tci := (v.pcp % 8) * 8192 + (if v.dei then 4096 else 0) + v.vid % 4096
    u16be tci ++ u16be et ++ encodeLayers ctx rest
  | Layer.arp a :: rest =>
    u16be a.htype ++ u16be a.ptype ++ u8 6 ++ u8 4 ++ u16be a.op
      ++ a.sha.bytes ++ a.spa.bytes ++ a.tha.bytes ++ a.tpa.bytes
      ++ encodeLayers ctx rest
  | Layer.ipv4 i :: rest =>
    let payload := encodeLayers (some (IpCtx.v4 i.src i.dst)) rest
    let opts := padOptions i.options
    let ihl := 5 + opts.size / 4
    let proto := i.proto.getD (inferProto rest.head?)
    let hdr : Nat → ByteArray := fun ck =>
      u8 (4 * 16 + ihl) ++ u8 i.tos ++ u16be (ihl * 4 + payload.size)
        ++ u16be i.id ++ u16be i.flagsFrag ++ u8 i.ttl ++ u8 proto
        ++ u16be ck ++ i.src.bytes ++ i.dst.bytes ++ opts
    let ck := i.checksum.getD (checksum (hdr 0))
    hdr ck ++ payload
  | Layer.ipv6 i :: rest =>
    let payload := encodeLayers (some (IpCtx.v6 i.src i.dst)) rest
    let nh := i.nextHeader.getD (inferNextHeader rest.head?)
    let word := 6 * 2 ^ 28 + (i.trafficClass % 256) * 2 ^ 20 + i.flowLabel % 2 ^ 20
    u32be word ++ u16be payload.size ++ u8 nh ++ u8 i.hopLimit
      ++ i.src.bytes ++ i.dst.bytes ++ payload
  | Layer.icmp i :: rest =>
    let data := i.body ++ encodeLayers ctx rest
    let msg : Nat → ByteArray := fun ck =>
      u8 i.type ++ u8 i.code ++ u16be ck ++ u16be i.id ++ u16be i.seq ++ data
    let ck := i.checksum.getD (checksum (msg 0))
    msg ck
  | Layer.icmpv6 i :: rest =>
    let data := i.body ++ encodeLayers ctx rest
    let msg : Nat → ByteArray := fun ck =>
      u8 i.type ++ u8 i.code ++ u16be ck ++ u16be i.id ++ u16be i.seq ++ data
    let ck := i.checksum.getD (match pseudoHeader ctx 58 (msg 0).size with
      | some pseudo => checksum (pseudo ++ msg 0)
      | none => checksum (msg 0))
    msg ck
  | Layer.udp u :: rest =>
    let payload := encodeLayers ctx rest
    let len := 8 + payload.size
    let seg : Nat → ByteArray := fun ck =>
      u16be u.srcPort ++ u16be u.dstPort ++ u16be len ++ u16be ck ++ payload
    let ck := u.checksum.getD (match pseudoHeader ctx 17 len with
      | some pseudo =>
        let c := checksum (pseudo ++ seg 0)
        if c == 0 then 0xffff else c   -- UDP：計算結果 0 以 0xffff 表示
      | none => 0)                     -- 無 IP 層：不使用 checksum
    seg ck
  | Layer.tcp t :: rest =>
    let payload := encodeLayers ctx rest
    let opts := padOptions t.options
    let words := 5 + opts.size / 4
    let seg : Nat → ByteArray := fun ck =>
      u16be t.srcPort ++ u16be t.dstPort ++ u32be t.seq ++ u32be t.ack
        ++ u16be (words * 4096 + t.flags % 256) ++ u16be t.window
        ++ u16be ck ++ u16be t.urgent ++ opts ++ payload
    let ck := t.checksum.getD (match pseudoHeader ctx 6 (seg 0).size with
      | some pseudo => checksum (pseudo ++ seg 0)
      | none => checksum (seg 0))
    seg ck
  | Layer.dns d :: rest => d.encode ++ encodeLayers ctx rest
  | Layer.raw b :: rest => b ++ encodeLayers ctx rest

/-- 堆疊 encode 為 bytes；ethertype／proto／長度／checksum 自動填
    （欄位為 some 時尊重使用者值）。 -/
def Stack.encode (s : Stack) : ByteArray := encodeLayers none s.layers

/-! ## Decode -/

/-- 非空 bytes 包成 Raw 層列表（空則無層）。 -/
private def rawLayers (b : ByteArray) : List Layer :=
  if b.size == 0 then [] else [Layer.raw b]

/-- port 53 時嘗試 DNS decode，失敗保留 Raw。 -/
private def dnsOrRaw (srcPort dstPort : Nat) (payload : ByteArray) : List Layer :=
  if srcPort == 53 || dstPort == 53 then
    match DnsMsg.decode payload with
    | .ok d => [Layer.dns d]
    | .error _ => rawLayers payload
  else rawLayers payload

/-- ICMP 解析（echo 佈局；至少 4 bytes，id/seq 缺漏補 0）。 -/
private def decodeIcmp (payload : ByteArray) : Except String (List Layer) := do
  if payload.size < 4 then throw s!"ICMP 截斷：{payload.size} bytes（至少 4）"
  let type ← getU8 payload 0
  let code ← getU8 payload 1
  let ck ← getU16be payload 2
  let id ← if payload.size >= 6 then getU16be payload 4 else pure 0
  let seq ← if payload.size >= 8 then getU16be payload 6 else pure 0
  let body := if payload.size > 8 then payload.extract 8 payload.size else ByteArray.empty
  return [Layer.icmp { type, code, id, seq, body, checksum := some ck }]

/-- ICMPv6 解析（同 ICMP 佈局）。 -/
private def decodeIcmpv6 (payload : ByteArray) : Except String (List Layer) := do
  if payload.size < 4 then throw s!"ICMPv6 截斷：{payload.size} bytes（至少 4）"
  let type ← getU8 payload 0
  let code ← getU8 payload 1
  let ck ← getU16be payload 2
  let id ← if payload.size >= 6 then getU16be payload 4 else pure 0
  let seq ← if payload.size >= 8 then getU16be payload 6 else pure 0
  let body := if payload.size > 8 then payload.extract 8 payload.size else ByteArray.empty
  return [Layer.icmpv6 { type, code, id, seq, body, checksum := some ck }]

/-- UDP 解析：以 length 欄位切 payload，超出部分（padding）另成 Raw。 -/
private def decodeUdp (payload : ByteArray) : Except String (List Layer) := do
  if payload.size < 8 then throw s!"UDP 截斷：{payload.size} bytes（至少 8）"
  let srcPort ← getU16be payload 0
  let dstPort ← getU16be payload 2
  let len ← getU16be payload 4
  let ck ← getU16be payload 6
  if len < 8 then throw s!"UDP length 不合法：{len}（至少 8）"
  if len > payload.size then
    throw s!"UDP 截斷：length {len} > 實際 {payload.size} bytes"
  let body := payload.extract 8 len
  let trailing := payload.extract len payload.size
  return Layer.udp { srcPort, dstPort, checksum := some ck }
    :: (dnsOrRaw srcPort dstPort body ++ rawLayers trailing)

/-- TCP 解析：以 dataOffset 切標頭，options 原樣保留。 -/
private def decodeTcp (payload : ByteArray) : Except String (List Layer) := do
  if payload.size < 20 then throw s!"TCP 截斷：{payload.size} bytes（至少 20）"
  let srcPort ← getU16be payload 0
  let dstPort ← getU16be payload 2
  let seq ← getU32be payload 4
  let ack ← getU32be payload 8
  let offsetFlags ← getU16be payload 12
  let words := offsetFlags / 4096
  let flags := offsetFlags % 256
  if words < 5 then throw s!"TCP dataOffset 不合法：{words} words（至少 5）"
  if words * 4 > payload.size then
    throw s!"TCP 截斷：標頭 {words * 4} bytes > 實際 {payload.size} bytes"
  let window ← getU16be payload 14
  let ck ← getU16be payload 16
  let urgent ← getU16be payload 18
  let options := payload.extract 20 (words * 4)
  let body := payload.extract (words * 4) payload.size
  let t : Tcp := { srcPort, dstPort, seq, ack, flags, window, urgent, options, checksum := some ck }
  return Layer.tcp t :: dnsOrRaw srcPort dstPort body

/-- 依 IPv4 proto 解析 payload；未知 proto 保留 Raw。 -/
private def decodeProtoV4 (proto : Nat) (payload : ByteArray) :
    Except String (List Layer) :=
  match proto with
  | 1 => decodeIcmp payload
  | 6 => decodeTcp payload
  | 17 => decodeUdp payload
  | _ => return rawLayers payload

/-- 依 IPv6 nextHeader 解析 payload；extension header 等未知值保留 Raw。 -/
private def decodeProtoV6 (nextHeader : Nat) (payload : ByteArray) :
    Except String (List Layer) :=
  match nextHeader with
  | 58 => decodeIcmpv6 payload
  | 6 => decodeTcp payload
  | 17 => decodeUdp payload
  | _ => return rawLayers payload

/-- IPv4 解析：以 totalLength 切 payload，超出部分（padding）另成 Raw。 -/
private def decodeIpv4 (payload : ByteArray) : Except String (List Layer) := do
  if payload.size < 20 then throw s!"IPv4 截斷：{payload.size} bytes（至少 20）"
  let vihl ← getU8 payload 0
  if vihl / 16 != 4 then throw s!"IPv4 version 不合法：{vihl / 16}"
  let ihl := vihl % 16
  if ihl < 5 then throw s!"IPv4 IHL 不合法：{ihl} words（至少 5）"
  if ihl * 4 > payload.size then
    throw s!"IPv4 截斷：標頭 {ihl * 4} bytes > 實際 {payload.size} bytes"
  let tos ← getU8 payload 1
  let total ← getU16be payload 2
  if total < ihl * 4 then
    throw s!"IPv4 totalLength 不合法：{total} < 標頭 {ihl * 4} bytes"
  if total > payload.size then
    throw s!"IPv4 截斷：totalLength {total} > 實際 {payload.size} bytes"
  let id ← getU16be payload 4
  let flagsFrag ← getU16be payload 6
  let ttl ← getU8 payload 8
  let proto ← getU8 payload 9
  let ck ← getU16be payload 10
  let some src := IPv4Addr.ofBytes? (payload.extract 12 16)
    | throw "IPv4 src 位址解析失敗"
  let some dst := IPv4Addr.ofBytes? (payload.extract 16 20)
    | throw "IPv4 dst 位址解析失敗"
  let options := payload.extract 20 (ihl * 4)
  let body := payload.extract (ihl * 4) total
  let trailing := payload.extract total payload.size
  let inner ← decodeProtoV4 proto body
  let ip : IPv4 := { src, dst, ttl, id, tos, flagsFrag, proto := some proto, options, checksum := some ck }
  return Layer.ipv4 ip :: (inner ++ rawLayers trailing)

/-- IPv6 解析：以 payloadLength 切 payload，超出部分另成 Raw。 -/
private def decodeIpv6 (payload : ByteArray) : Except String (List Layer) := do
  if payload.size < 40 then throw s!"IPv6 截斷：{payload.size} bytes（至少 40）"
  let word ← getU32be payload 0
  if word / 2 ^ 28 != 6 then throw s!"IPv6 version 不合法：{word / 2 ^ 28}"
  let trafficClass := (word / 2 ^ 20) % 256
  let flowLabel := word % 2 ^ 20
  let payloadLen ← getU16be payload 4
  let nextHeader ← getU8 payload 6
  let hopLimit ← getU8 payload 7
  if 40 + payloadLen > payload.size then
    throw s!"IPv6 截斷：payloadLength {payloadLen} > 實際 {payload.size - 40} bytes"
  let some src := IPv6Addr.ofBytes? (payload.extract 8 24)
    | throw "IPv6 src 位址解析失敗"
  let some dst := IPv6Addr.ofBytes? (payload.extract 24 40)
    | throw "IPv6 dst 位址解析失敗"
  let body := payload.extract 40 (40 + payloadLen)
  let trailing := payload.extract (40 + payloadLen) payload.size
  let inner ← decodeProtoV6 nextHeader body
  let ip : IPv6 := { src, dst, hopLimit, trafficClass, flowLabel, nextHeader := some nextHeader }
  return Layer.ipv6 ip :: (inner ++ rawLayers trailing)

/-- ARP 解析（Ethernet/IPv4 形式）；hlen/plen 非 6/4 時整段保留 Raw。 -/
private def decodeArp (payload : ByteArray) : Except String (List Layer) := do
  if payload.size < 28 then throw s!"ARP 截斷：{payload.size} bytes（至少 28）"
  let htype ← getU16be payload 0
  let ptype ← getU16be payload 2
  let hlen ← getU8 payload 4
  let plen ← getU8 payload 5
  if hlen != 6 || plen != 4 then return rawLayers payload
  let op ← getU16be payload 6
  let some sha := MacAddr.ofBytes? (payload.extract 8 14)
    | throw "ARP sha 位址解析失敗"
  let some spa := IPv4Addr.ofBytes? (payload.extract 14 18)
    | throw "ARP spa 位址解析失敗"
  let some tha := MacAddr.ofBytes? (payload.extract 18 24)
    | throw "ARP tha 位址解析失敗"
  let some tpa := IPv4Addr.ofBytes? (payload.extract 24 28)
    | throw "ARP tpa 位址解析失敗"
  let trailing := payload.extract 28 payload.size
  return Layer.arp { op, sha, spa, tha, tpa, htype, ptype } :: rawLayers trailing

/-- 依 ethertype 解析 payload（fuel 防遞迴過深；VLAN 可巢狀）。
    未知 ethertype 保留 Raw。 -/
private def decodeEthertype : Nat → Nat → ByteArray → Except String (List Layer)
  | 0, _, payload => return rawLayers payload
  | fuel + 1, ethertype, payload =>
    match ethertype with
    | 0x8100 => do
      if payload.size < 4 then throw s!"VLAN 截斷：{payload.size} bytes（至少 4）"
      let tci ← getU16be payload 0
      let innerEt ← getU16be payload 2
      let inner ← decodeEthertype fuel innerEt (payload.extract 4 payload.size)
      let v : Vlan := { pcp := tci / 8192, dei := ((tci / 4096) % 2 == 1), vid := tci % 4096, ethertype := some innerEt }
      return Layer.vlan v :: inner
    | 0x0806 => decodeArp payload
    | 0x0800 => decodeIpv4 payload
    | 0x86dd => decodeIpv6 payload
    | _ => return rawLayers payload

/-- Ethernet 起頭解析：Ether →（Vlan）→ Arp/IPv4/IPv6 → … → Raw。
    截斷或格式錯誤回 `Except.error`，不 crash。 -/
def Stack.decode (bytes : ByteArray) : Except String Stack := do
  if bytes.size < 14 then throw s!"Ethernet 截斷：{bytes.size} bytes（至少 14）"
  let some dst := MacAddr.ofBytes? (bytes.extract 0 6)
    | throw "Ethernet dst 位址解析失敗"
  let some src := MacAddr.ofBytes? (bytes.extract 6 12)
    | throw "Ethernet src 位址解析失敗"
  let ethertype ← getU16be bytes 12
  let inner ← decodeEthertype (bytes.size + 2) ethertype (bytes.extract 14 bytes.size)
  return ⟨Layer.ether { dst, src, ethertype := some ethertype } :: inner⟩

/-- IP 起頭解析（無 Ethernet 標頭），依 version nibble 分 IPv4/IPv6。 -/
def Stack.decodeIp (bytes : ByteArray) : Except String Stack := do
  if bytes.size < 1 then throw "IP 截斷：0 bytes"
  let v ← getU8 bytes 0
  match v / 16 with
  | 4 => return ⟨← decodeIpv4 bytes⟩
  | 6 => return ⟨← decodeIpv6 bytes⟩
  | n => throw s!"IP version 不合法：{n}（應為 4 或 6）"

/-- 依 pcap linktype 解析：
    1 = Ethernet、101/12 = raw IP、0 = BSD loopback（4-byte AF header 後接 IP）、
    113 = Linux SLL（16-byte header，ethertype 在 offset 14）。
    其他 linktype 回 error。 -/
def Stack.decodeLink (linktype : Nat) (bytes : ByteArray) : Except String Stack :=
  match linktype with
  | 1 => Stack.decode bytes
  | 101 => Stack.decodeIp bytes
  | 12 => Stack.decodeIp bytes
  | 0 =>
    if bytes.size < 4 then
      throw s!"BSD loopback 截斷：{bytes.size} bytes（至少 4）"
    else Stack.decodeIp (bytes.extract 4 bytes.size)
  | 113 => do
    if bytes.size < 16 then throw s!"Linux SLL 截斷：{bytes.size} bytes（至少 16）"
    let ethertype ← getU16be bytes 14
    let inner ← decodeEthertype (bytes.size + 2) ethertype (bytes.extract 16 bytes.size)
    return ⟨inner⟩
  | n => throw s!"不支援的 linktype：{n}"

/-! ## Summary / Show -/

/-- TCP flags 字母表示（如 SYN+ACK = "SA"；順序 F S R P A U E C）。 -/
def tcpFlagsString (flags : Nat) : String :=
  let bit (mask : Nat) (c : String) : String := if flags &&& mask != 0 then c else ""
  bit 0x01 "F" ++ bit 0x02 "S" ++ bit 0x04 "R" ++ bit 0x08 "P"
    ++ bit 0x10 "A" ++ bit 0x20 "U" ++ bit 0x40 "E" ++ bit 0x80 "C"

/-- 單層一行摘要。 -/
def Layer.summary : Layer → String
  | Layer.ether e => s!"Ether {e.src} > {e.dst}"
  | Layer.vlan v => s!"VLAN {v.vid}"
  | Layer.arp a =>
    match a.op with
    | 1 => s!"ARP who-has {a.tpa} tell {a.spa}"
    | 2 => s!"ARP {a.spa} is-at {a.sha}"
    | n => s!"ARP op{n} {a.spa} > {a.tpa}"
  | Layer.ipv4 i => s!"IP {i.src} > {i.dst}"
  | Layer.ipv6 i => s!"IPv6 {i.src} > {i.dst}"
  | Layer.icmp i =>
    match i.type with
    | 8 => s!"ICMP echo-request id={i.id} seq={i.seq}"
    | 0 => s!"ICMP echo-reply id={i.id} seq={i.seq}"
    | t => s!"ICMP type={t} code={i.code}"
  | Layer.icmpv6 i =>
    match i.type with
    | 128 => s!"ICMPv6 echo-request id={i.id} seq={i.seq}"
    | 129 => s!"ICMPv6 echo-reply id={i.id} seq={i.seq}"
    | t => s!"ICMPv6 type={t} code={i.code}"
  | Layer.udp u => s!"UDP {u.srcPort} > {u.dstPort}"
  | Layer.tcp t => s!"TCP {t.srcPort} > {t.dstPort} [{tcpFlagsString t.flags}]"
  | Layer.dns d => d.summary
  | Layer.raw b => s!"Raw({b.size})"

/-- 堆疊一行摘要，各層以 " / " 連接。 -/
def Stack.summary (s : Stack) : String :=
  String.intercalate " / " (s.layers.map Layer.summary)

/-- 定寬十六進位（小寫，不含 0x 前綴）。 -/
private def hexPad : Nat → Nat → String
  | 0, _ => ""
  | w + 1, n =>
    let digits := "0123456789abcdef".toList
    hexPad w (n / 16) ++ String.singleton (digits.getD (n % 16) '0')

/-- Option Nat 的十六進位顯示（none 顯示 auto）。 -/
private def optHex (w : Nat) : Option Nat → String
  | some n => "0x" ++ hexPad w n
  | none => "auto"

/-- Option Nat 的十進位顯示（none 顯示 auto）。 -/
private def optNatStr : Option Nat → String
  | some n => toString n
  | none => "auto"

/-- 單層多行欄位顯示（仿 scapy show()）。 -/
def Layer.show : Layer → String
  | Layer.ether e =>
    s!"###[ Ethernet ]###\n  dst = {e.dst}\n  src = {e.src}\n  type = {optHex 4 e.ethertype}"
  | Layer.vlan v =>
    s!"###[ 802.1Q ]###\n  pcp = {v.pcp}\n  dei = {v.dei}\n  vid = {v.vid}\n  type = {optHex 4 v.ethertype}"
  | Layer.arp a =>
    s!"###[ ARP ]###\n  op = {a.op}\n  sha = {a.sha}\n  spa = {a.spa}\n  tha = {a.tha}\n  tpa = {a.tpa}\n  htype = {a.htype}\n  ptype = {optHex 4 (some a.ptype)}"
  | Layer.ipv4 i =>
    s!"###[ IP ]###\n  src = {i.src}\n  dst = {i.dst}\n  ttl = {i.ttl}\n  id = {i.id}\n  tos = {i.tos}\n  flagsFrag = {optHex 4 (some i.flagsFrag)}\n  proto = {optNatStr i.proto}\n  options = {i.options.size} bytes\n  checksum = {optHex 4 i.checksum}"
  | Layer.ipv6 i =>
    s!"###[ IPv6 ]###\n  src = {i.src}\n  dst = {i.dst}\n  hopLimit = {i.hopLimit}\n  trafficClass = {i.trafficClass}\n  flowLabel = {i.flowLabel}\n  nextHeader = {optNatStr i.nextHeader}"
  | Layer.icmp i =>
    s!"###[ ICMP ]###\n  type = {i.type}\n  code = {i.code}\n  id = {i.id}\n  seq = {i.seq}\n  body = {i.body.size} bytes\n  checksum = {optHex 4 i.checksum}"
  | Layer.icmpv6 i =>
    s!"###[ ICMPv6 ]###\n  type = {i.type}\n  code = {i.code}\n  id = {i.id}\n  seq = {i.seq}\n  body = {i.body.size} bytes\n  checksum = {optHex 4 i.checksum}"
  | Layer.udp u =>
    s!"###[ UDP ]###\n  srcPort = {u.srcPort}\n  dstPort = {u.dstPort}\n  checksum = {optHex 4 u.checksum}"
  | Layer.tcp t =>
    s!"###[ TCP ]###\n  srcPort = {t.srcPort}\n  dstPort = {t.dstPort}\n  seq = {t.seq}\n  ack = {t.ack}\n  flags = {tcpFlagsString t.flags} ({optHex 2 (some t.flags)})\n  window = {t.window}\n  urgent = {t.urgent}\n  options = {t.options.size} bytes\n  checksum = {optHex 4 t.checksum}"
  | Layer.dns d => s!"###[ DNS ]###\n  {d.summary}"
  | Layer.raw b => s!"###[ Raw ]###\n  {b.size} bytes"

/-- 堆疊逐層多行顯示（仿 scapy show()）。 -/
def Stack.show (s : Stack) : String :=
  String.intercalate "\n" (s.layers.map Layer.show)

instance : ToString Stack := ⟨Stack.summary⟩

/-! ## Getters -/

/-- 第一層 Ether（若有）。 -/
def Stack.ether? (s : Stack) : Option Ether :=
  s.layers.findSome? fun
    | Layer.ether e => some e
    | _ => none

/-- 第一層 Vlan（若有）。 -/
def Stack.vlan? (s : Stack) : Option Vlan :=
  s.layers.findSome? fun
    | Layer.vlan v => some v
    | _ => none

/-- 第一層 Arp（若有）。 -/
def Stack.arp? (s : Stack) : Option Arp :=
  s.layers.findSome? fun
    | Layer.arp a => some a
    | _ => none

/-- 第一層 IPv4（若有）。 -/
def Stack.ipv4? (s : Stack) : Option IPv4 :=
  s.layers.findSome? fun
    | Layer.ipv4 i => some i
    | _ => none

/-- 第一層 IPv6（若有）。 -/
def Stack.ipv6? (s : Stack) : Option IPv6 :=
  s.layers.findSome? fun
    | Layer.ipv6 i => some i
    | _ => none

/-- 第一層 Icmp（若有）。 -/
def Stack.icmp? (s : Stack) : Option Icmp :=
  s.layers.findSome? fun
    | Layer.icmp i => some i
    | _ => none

/-- 第一層 Icmpv6（若有）。 -/
def Stack.icmpv6? (s : Stack) : Option Icmpv6 :=
  s.layers.findSome? fun
    | Layer.icmpv6 i => some i
    | _ => none

/-- 第一層 Udp（若有）。 -/
def Stack.udp? (s : Stack) : Option Udp :=
  s.layers.findSome? fun
    | Layer.udp u => some u
    | _ => none

/-- 第一層 Tcp（若有）。 -/
def Stack.tcp? (s : Stack) : Option Tcp :=
  s.layers.findSome? fun
    | Layer.tcp t => some t
    | _ => none

/-- 第一層 DnsMsg（若有）。 -/
def Stack.dns? (s : Stack) : Option DnsMsg :=
  s.layers.findSome? fun
    | Layer.dns d => some d
    | _ => none

/-- 合併所有 Raw 層的 bytes。 -/
def Stack.rawBytes (s : Stack) : ByteArray :=
  s.layers.foldl (fun acc l => match l with
    | Layer.raw b => acc ++ b
    | _ => acc) ByteArray.empty

/-- 是否有 UDP 層且任一端 port 為 `p`。 -/
def Stack.hasUdpPort (p : Nat) (s : Stack) : Bool :=
  s.layers.any fun
    | Layer.udp u => u.srcPort == p || u.dstPort == p
    | _ => false

/-- 是否有 TCP 層且任一端 port 為 `p`。 -/
def Stack.hasTcpPort (p : Nat) (s : Stack) : Bool :=
  s.layers.any fun
    | Layer.tcp t => t.srcPort == p || t.dstPort == p
    | _ => false

/-- 是否有 UDP 或 TCP 層且任一端 port 為 `p`。 -/
def Stack.hasPort (p : Nat) (s : Stack) : Bool :=
  s.hasUdpPort p || s.hasTcpPort p

end Packet
