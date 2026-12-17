import Packet.Layer

/-! # IP 輔助：protocol 常數、位址分類、ICMP type 名稱 -/

namespace Packet

/-! ## IP protocol / nextHeader 常數 -/

/-- ICMP（IPv4 proto 1）。 -/
def protoIcmp : Nat := 1
/-- TCP（6）。 -/
def protoTcp : Nat := 6
/-- UDP（17）。 -/
def protoUdp : Nat := 17
/-- IPv6 encapsulation（41）。 -/
def protoIPv6 : Nat := 41
/-- GRE（47）。 -/
def protoGre : Nat := 47
/-- ESP（50）。 -/
def protoEsp : Nat := 50
/-- ICMPv6（IPv6 nextHeader 58）。 -/
def protoIcmpv6 : Nat := 58
/-- No next header（IPv6，59）。 -/
def protoNoNextHeader : Nat := 59
/-- OSPF（89）。 -/
def protoOspf : Nat := 89

/-- IP protocol 名稱（未知回 "unknown"）。 -/
def protoName (p : Nat) : String :=
  match p with
  | 1 => "ICMP"
  | 6 => "TCP"
  | 17 => "UDP"
  | 41 => "IPv6"
  | 47 => "GRE"
  | 50 => "ESP"
  | 58 => "ICMPv6"
  | 59 => "NoNextHeader"
  | 89 => "OSPF"
  | _ => "unknown"

/-! ## IPv4 位址分類 -/

/-- 是否為私有位址（RFC 1918：10/8、172.16/12、192.168/16）。 -/
def IPv4Addr.isPrivate (ip : IPv4Addr) : Bool :=
  ip.a == 10
    || (ip.a == 172 && ip.b.toNat >= 16 && ip.b.toNat <= 31)
    || (ip.a == 192 && ip.b == 168)

/-- 是否為 loopback（127/8）。 -/
def IPv4Addr.isLoopback (ip : IPv4Addr) : Bool := ip.a == 127

/-- 是否為 multicast（224.0.0.0/4）。 -/
def IPv4Addr.isMulticast (ip : IPv4Addr) : Bool :=
  ip.a.toNat >= 224 && ip.a.toNat <= 239

/-- 是否為 limited broadcast（255.255.255.255）。 -/
def IPv4Addr.isBroadcast (ip : IPv4Addr) : Bool :=
  ip.bytes == IPv4Addr.broadcast.bytes

/-- 是否為 link-local（169.254/16）。 -/
def IPv4Addr.isLinkLocal (ip : IPv4Addr) : Bool :=
  ip.a == 169 && ip.b == 254

/-- 是否為 unspecified（0.0.0.0）。 -/
def IPv4Addr.isUnspecified (ip : IPv4Addr) : Bool :=
  ip.bytes == IPv4Addr.any.bytes

/-! ## IPv6 位址分類 -/

/-- 是否為 link-local（fe80::/10）。 -/
def IPv6Addr.isLinkLocal (ip : IPv6Addr) : Bool :=
  ip.g0.toNat >= 0xfe80 && ip.g0.toNat <= 0xfebf

/-- 是否為 loopback（::1）。 -/
def IPv6Addr.isLoopback (ip : IPv6Addr) : Bool :=
  ip.bytes == IPv6Addr.loopback.bytes

/-- 是否為 multicast（ff00::/8）。 -/
def IPv6Addr.isMulticast (ip : IPv6Addr) : Bool :=
  ip.g0.toNat / 256 == 0xff

/-- 是否為 unique local（fc00::/7，含 fd00::/8）。 -/
def IPv6Addr.isUniqueLocal (ip : IPv6Addr) : Bool :=
  ip.g0.toNat / 256 == 0xfc || ip.g0.toNat / 256 == 0xfd

/-- 是否為 unspecified（::）。 -/
def IPv6Addr.isUnspecified (ip : IPv6Addr) : Bool :=
  ip.bytes == IPv6Addr.any.bytes

/-! ## ICMP type 名稱 -/

/-- ICMP type 名稱（未知回 "unknown"）。 -/
def icmpTypeName (t : Nat) : String :=
  match t with
  | 0 => "echo-reply"
  | 3 => "destination-unreachable"
  | 4 => "source-quench"
  | 5 => "redirect"
  | 8 => "echo-request"
  | 9 => "router-advertisement"
  | 10 => "router-solicitation"
  | 11 => "time-exceeded"
  | 12 => "parameter-problem"
  | 13 => "timestamp-request"
  | 14 => "timestamp-reply"
  | _ => "unknown"

/-- ICMPv6 type 名稱（未知回 "unknown"）。 -/
def icmpv6TypeName (t : Nat) : String :=
  match t with
  | 1 => "destination-unreachable"
  | 2 => "packet-too-big"
  | 3 => "time-exceeded"
  | 4 => "parameter-problem"
  | 128 => "echo-request"
  | 129 => "echo-reply"
  | 133 => "router-solicitation"
  | 134 => "router-advertisement"
  | 135 => "neighbor-solicitation"
  | 136 => "neighbor-advertisement"
  | 137 => "redirect"
  | _ => "unknown"

/-! ## 單層摘要（同 Layer.summary 對應分支） -/

/-- IPv4 單層一行摘要。 -/
def IPv4.summary (i : IPv4) : String := (Layer.ipv4 i).summary
/-- IPv6 單層一行摘要。 -/
def IPv6.summary (i : IPv6) : String := (Layer.ipv6 i).summary
/-- Icmp 單層一行摘要。 -/
def Icmp.summary (i : Icmp) : String := (Layer.icmp i).summary
/-- Icmpv6 單層一行摘要。 -/
def Icmpv6.summary (i : Icmpv6) : String := (Layer.icmpv6 i).summary

end Packet
