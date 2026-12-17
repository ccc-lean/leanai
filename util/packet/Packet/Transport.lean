import Packet.Layer

/-! # 傳輸層輔助：TCP flag 常數、flags 字串、well-known port 名稱 -/

namespace Packet

/-! ## TCP flag 常數（可相加組合，如 tcpSyn + tcpAck） -/

/-- FIN（0x01）。 -/
def tcpFin : Nat := 0x01
/-- SYN（0x02）。 -/
def tcpSyn : Nat := 0x02
/-- RST（0x04）。 -/
def tcpRst : Nat := 0x04
/-- PSH（0x08）。 -/
def tcpPsh : Nat := 0x08
/-- ACK（0x10）。 -/
def tcpAck : Nat := 0x10
/-- URG（0x20）。 -/
def tcpUrg : Nat := 0x20
/-- ECE（0x40）。 -/
def tcpEce : Nat := 0x40
/-- CWR（0x80）。 -/
def tcpCwr : Nat := 0x80

/-- TCP flags 字母表示（如 SYN+ACK = "SA"）。 -/
def Tcp.flagsString (t : Tcp) : String := tcpFlagsString t.flags

/-- 是否帶有指定 flag（如 `t.hasFlag tcpSyn`）。 -/
def Tcp.hasFlag (t : Tcp) (flag : Nat) : Bool := t.flags &&& flag != 0

/-- Udp 單層一行摘要。 -/
def Udp.summary (u : Udp) : String := (Layer.udp u).summary

/-- Tcp 單層一行摘要（含 flags 字母）。 -/
def Tcp.summary (t : Tcp) : String := (Layer.tcp t).summary

/-! ## Well-known ports -/

/-- well-known port 的服務名稱（未知回 none）。 -/
def wellKnownPort (p : Nat) : Option String :=
  match p with
  | 21 => some "ftp"
  | 22 => some "ssh"
  | 23 => some "telnet"
  | 25 => some "smtp"
  | 53 => some "dns"
  | 67 => some "dhcp-server"
  | 68 => some "dhcp-client"
  | 69 => some "tftp"
  | 80 => some "http"
  | 110 => some "pop3"
  | 123 => some "ntp"
  | 143 => some "imap"
  | 161 => some "snmp"
  | 389 => some "ldap"
  | 443 => some "https"
  | 465 => some "smtps"
  | 514 => some "syslog"
  | 587 => some "submission"
  | 993 => some "imaps"
  | 995 => some "pop3s"
  | 3306 => some "mysql"
  | 3389 => some "rdp"
  | 5432 => some "postgresql"
  | 8080 => some "http-alt"
  | _ => none

/-- port 顯示字串：well-known 時 "53 (dns)"，否則 "12345"。 -/
def portString (p : Nat) : String :=
  match wellKnownPort p with
  | some name => s!"{p} ({name})"
  | none => toString p

end Packet
