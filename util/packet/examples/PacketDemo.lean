import Packet

/-!
  PacketDemo — Packet 套件範例。

  用法：
  - `packetdemo`：離線示範（建構 DNS 封包、show、hexdump、wrpcap/rdpcap roundtrip）
  - `packetdemo devices`：列舉擷取介面
  - `packetdemo sniff <iface> [filter] [count]`：即時擷取（通常需 sudo）
  - `packetdemo arp <iface> <srcMac> <srcIp> <targetIp>`：送 ARP request 並等回應（需 sudo）
-/

open Packet

/-- 離線示範：不需權限、不需網路。 -/
def offlineDemo : IO Unit := do
  let pkt : Stack :=
    ether (mac! "aa:bb:cc:dd:ee:ff") (mac! "11:22:33:44:55:66") /
    ipv4 ⟨192, 168, 1, 2⟩ ⟨8, 8, 8, 8⟩ /
    udp 12345 53 /
    dnsQuery "example.com"
  IO.println pkt.summary
  IO.println pkt.show
  let bytes := pkt.encode
  IO.println s!"encoded {bytes.size} bytes:"
  IO.println (hexdump bytes)
  match Stack.decode bytes with
  | .ok parsed =>
    IO.println s!"decoded: {parsed.summary}"
    IO.println s!"roundtrip: {parsed.encode == bytes}"
  | .error e => IO.println s!"decode failed: {e}"
  -- pcap 檔案 roundtrip
  let cap : Captured :=
    { tsSec := 1700000000, tsNanos := 123456000, capLen := bytes.size,
      origLen := bytes.size, linktype := 1, data := bytes }
  let user := (← IO.getEnv "USER").getD "user"
  let pcapPath := s!"/tmp/packet_demo_{user}.pcap"
  wrpcap pcapPath 1 #[cap]
  match ← rdpcap pcapPath with
  | .ok (linktype, caps) =>
    IO.println s!"pcap: linktype={linktype} packets={caps.size}"
    for c in caps do IO.println c.summary
  | .error e => IO.println s!"rdpcap failed: {e}"

def main (args : List String) : IO UInt32 := do
  match args with
  | [] => offlineDemo; return 0
  | ["devices"] =>
    for d in ← listDevices do
      IO.println s!"{d.name}\t{d.description}"
    return 0
  | "sniff" :: iface :: rest =>
    let filter := rest.getD 0 ""
    let count := (rest.getD 1 "10").toNat?.getD 10
    let stats ← sniff { iface, filter, count } fun cap => do
      IO.println cap.summary
      return true
    IO.println s!"received={stats.received} dropped={stats.dropped} ifDropped={stats.ifDropped}"
    return 0
  | ["arp", iface, srcMac, srcIp, targetIp] =>
    match MacAddr.parse? srcMac, IPv4Addr.parse? srcIp, IPv4Addr.parse? targetIp with
    | some sha, some spa, some tpa =>
      let pkt : Stack :=
        ether MacAddr.broadcast sha / arpRequest sha spa tpa
      IO.println s!"sending: {pkt.summary}"
      match ← sr1 iface pkt "arp" 3000 (fun cap =>
          match cap.packet with
          | .ok p => (p.arp?.map (·.op == 2)).getD false
          | .error _ => false) with
      | some reply => IO.println s!"reply: {reply.summary}"
      | none => IO.println "no reply (timeout)"
      return 0
    | _, _, _ =>
      IO.eprintln "usage: packetdemo arp <iface> <srcMac> <srcIp> <targetIp>"
      return 1
  | _ =>
    IO.eprintln "usage: packetdemo [devices | sniff <iface> [filter] [count] | arp <iface> <srcMac> <srcIp> <targetIp>]"
    return 1
