import Packet.Layer

/-! # Ethernet 輔助：ethertype 常數、MAC 字串便利函數、Ether/Arp 摘要

Layer.lean 已提供堆疊層級的 summary/show；本檔補上單層結構的
summary/show 與常用常數，供單獨操作 Ether/Arp 時使用。 -/

namespace Packet

/-! ## Ethertype 常數 -/

/-- IPv4（0x0800）。 -/
def ethertypeIPv4 : Nat := 0x0800
/-- ARP（0x0806）。 -/
def ethertypeArp : Nat := 0x0806
/-- IPv6（0x86dd）。 -/
def ethertypeIPv6 : Nat := 0x86dd
/-- 802.1Q VLAN tag（0x8100）。 -/
def ethertypeVlan : Nat := 0x8100
/-- PPPoE discovery（0x8863）。 -/
def ethertypePPPoEDiscovery : Nat := 0x8863
/-- PPPoE session（0x8864）。 -/
def ethertypePPPoESession : Nat := 0x8864
/-- LLDP（0x88cc）。 -/
def ethertypeLLDP : Nat := 0x88cc
/-- MPLS unicast（0x8847）。 -/
def ethertypeMpls : Nat := 0x8847

/-- ethertype 名稱（未知回 "unknown"）。 -/
def ethertypeName (et : Nat) : String :=
  match et with
  | 0x0800 => "IPv4"
  | 0x0806 => "ARP"
  | 0x86dd => "IPv6"
  | 0x8100 => "802.1Q VLAN"
  | 0x8863 => "PPPoE discovery"
  | 0x8864 => "PPPoE session"
  | 0x88cc => "LLDP"
  | 0x8847 => "MPLS"
  | _ => "unknown"

/-! ## MAC 字串便利函數 -/

/-- 由字串解析 MAC（如 "aa:bb:cc:dd:ee:ff"），失敗回 none。 -/
def mac? (s : String) : Option MacAddr := MacAddr.parse? s

/-- 由字串解析 MAC，失敗回 `MacAddr.zero`。
    本專案不用 `panic!`，故強制版以 zero 為失敗值；
    需要區分失敗時請用 `mac?`。 -/
def mac! (s : String) : MacAddr := (mac? s).getD MacAddr.zero

/-- `mac!` 的別名（語意更明確：失敗回 zero）。 -/
def macOrZero (s : String) : MacAddr := mac! s

/-! ## Ether / Arp 單層摘要與判斷 -/

/-- Ether 單層一行摘要（同 Layer.summary 的 Ether 分支）。 -/
def Ether.summary (e : Ether) : String := (Layer.ether e).summary

/-- Ether 單層多行顯示。 -/
def Ether.show (e : Ether) : String := (Layer.ether e).show

/-- Arp 單層一行摘要（who-has / is-at）。 -/
def Arp.summary (a : Arp) : String := (Layer.arp a).summary

/-- Arp 單層多行顯示。 -/
def Arp.show (a : Arp) : String := (Layer.arp a).show

/-- Vlan 單層一行摘要。 -/
def Vlan.summary (v : Vlan) : String := (Layer.vlan v).summary

/-- 目的 MAC 是否為 broadcast（ff:ff:ff:ff:ff:ff）。 -/
def Ether.isBroadcast (e : Ether) : Bool :=
  e.dst.bytes == MacAddr.broadcast.bytes

/-- 目的 MAC 是否為 multicast（第一個 byte 最低位為 1；含 broadcast）。 -/
def Ether.isMulticast (e : Ether) : Bool :=
  e.dst.a.toNat % 2 == 1

/-- 是否為 ARP request（op = 1）。 -/
def Arp.isRequest (a : Arp) : Bool := a.op == 1

/-- 是否為 ARP reply（op = 2）。 -/
def Arp.isReply (a : Arp) : Bool := a.op == 2

/-- 是否為 gratuitous ARP（spa = tpa，宣佈自身位址）。 -/
def Arp.isGratuitous (a : Arp) : Bool :=
  a.spa.bytes == a.tpa.bytes

end Packet
