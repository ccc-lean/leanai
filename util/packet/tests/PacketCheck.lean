import Packet

/-
  PacketCheck — Packet 套件離線測試（不需權限、不需網路）。
  執行：lake env lean --run util/packet/tests/PacketCheck.lean
  即時擷取（sniff/sendp/sr1）不在此測，需 root 與真實介面，見 README。
-/

open Packet

def main : IO UInt32 := do
  let checksRef ← IO.mkRef (#[] : Array (String × Bool))
  let check : String → Bool → IO Unit := fun name cond =>
    checksRef.modify (·.push (name, cond))
  let dstMac := mac! "aa:bb:cc:dd:ee:ff"
  let srcMac := mac! "11:22:33:44:55:66"
  let srcIp : IPv4Addr := ⟨192, 168, 1, 2⟩
  let dstIp : IPv4Addr := ⟨8, 8, 8, 8⟩

  -- Codec
  check "checksum RFC1071" (checksum (← IO.ofExcept (fromHex "0001f203f4f5f6f7")) == 0x220d)
  check "hex roundtrip" ((fromHex (toHex (asciiBytes "leanai"))).toOption == some (asciiBytes "leanai"))
  check "getU16be oob" (getU16be (asciiBytes "a") 0).toOption.isNone

  -- Addr
  check "mac parse/show" (toString (mac! "AA-BB-CC-DD-EE-FF") == "aa:bb:cc:dd:ee:ff")
  check "ipv4 parse" (IPv4Addr.parse? "192.168.1.2" == some srcIp)
  check "ipv4 reject 256" (IPv4Addr.parse? "256.1.1.1").isNone
  check "ipv6 loopback" ((IPv6Addr.parse? "::1").map toString == some "::1")
  check "ipv6 compress" ((IPv6Addr.parse? "2001:db8:0:0:0:0:0:1").map toString == some "2001:db8::1")

  -- DNS 堆疊 roundtrip
  let dnsPkt : Stack :=
    ether dstMac srcMac / ipv4 srcIp dstIp / udp 12345 53 / dnsQuery "example.com"
  let dnsBytes := dnsPkt.encode
  check "dns pkt size" (dnsBytes.size == 71)
  check "dns summary" (dnsPkt.summary ==
    "Ether 11:22:33:44:55:66 > aa:bb:cc:dd:ee:ff / IP 192.168.1.2 > 8.8.8.8 / UDP 12345 > 53 / DNS Q example.com A")
  match Stack.decode dnsBytes with
  | .ok p =>
    check "dns roundtrip" (p.encode == dnsBytes)
    check "dns getter" ((p.dns?.bind (·.questions[0]?)).map (·.name) == some "example.com")
    check "hasPort 53" (p.hasPort 53)
    check "hasPort 80 false" (!p.hasPort 80)
  | .error _ => check "dns decode" false

  -- ARP
  let arpPkt : Stack := ether MacAddr.broadcast srcMac / arpRequest srcMac srcIp dstIp
  check "arp size 42" (arpPkt.encode.size == 42)
  match Stack.decode arpPkt.encode with
  | .ok p =>
    check "arp roundtrip" (p.encode == arpPkt.encode)
    check "arp op" ((p.arp?.map (·.op)) == some 1)
  | .error _ => check "arp decode" false

  -- ICMP echo checksum
  let icmpPkt : Stack :=
    ether dstMac srcMac / ipv4 srcIp dstIp / icmpEcho 0x1234 1 (asciiBytes "hello")
  match Stack.decode icmpPkt.encode with
  | .ok p =>
    check "icmp roundtrip" (p.encode == icmpPkt.encode)
    check "icmp id" ((p.icmp?.map (·.id)) == some 0x1234)
  | .error _ => check "icmp decode" false
  -- IPv4 header checksum 驗證（header 20 bytes，offset 14）
  check "ipv4 header checksum" (checksumValid (icmpPkt.encode.extract 14 34))

  -- TCP / VLAN / IPv6
  let tcpPkt : Stack :=
    ether dstMac srcMac / vlan 100 / ipv4 srcIp dstIp / tcp 40000 80 / rawStr "GET / HTTP/1.0\r\n\r\n"
  match Stack.decode tcpPkt.encode with
  | .ok p =>
    check "tcp+vlan roundtrip" (p.encode == tcpPkt.encode)
    check "vlan vid" ((p.vlan?.map (·.vid)) == some 100)
    check "tcp flags" ((p.tcp?.map Tcp.flagsString) == some "S")
    check "rawBytes" (bytesToAscii p.rawBytes == "GET / HTTP/1.0....")
  | .error _ => check "tcp decode" false
  let v6Pkt : Stack :=
    ether dstMac srcMac / ipv6 (IPv6Addr.parse? "fe80::1").get! (IPv6Addr.parse? "fe80::2").get! /
    udp 5353 5353 / rawStr "mdns"
  match Stack.decode v6Pkt.encode with
  | .ok p => check "ipv6 udp roundtrip" (p.encode == v6Pkt.encode)
  | .error _ => check "ipv6 decode" false

  -- decodeIp / decodeLink / 錯誤輸入
  let ipOnly : Stack := ipv4 srcIp dstIp / udp 1111 2222 / rawStr "x"
  match Stack.decodeIp ipOnly.encode with
  | .ok p => check "decodeIp roundtrip" (p.encode == ipOnly.encode)
  | .error _ => check "decodeIp" false
  check "decodeLink unknown" (Stack.decodeLink 999 dnsBytes).toOption.isNone
  check "decode truncated" (Stack.decode (dnsBytes.extract 0 20)).toOption.isNone
  check "decode empty" (Stack.decode ByteArray.empty).toOption.isNone

  -- pcap 檔案 roundtrip（純 bytes + 檔案）
  let cap : Captured :=
    { tsSec := 1700000000, tsNanos := 123456789, capLen := dnsBytes.size,
      origLen := dnsBytes.size, linktype := 1, data := dnsBytes }
  match decodeCaptureBytes (encodePcap 1 #[cap]) with
  | .ok (linktype, caps) =>
    check "pcap linktype" (linktype == 1)
    check "pcap count" (caps.size == 1)
    check "pcap ts us trunc" ((caps[0]?.map (·.tsNanos)) == some 123456000)
    check "pcap data" ((caps[0]?.map (·.data)) == some dnsBytes)
  | .error _ => check "pcap decode" false
  let user := (← IO.getEnv "USER").getD "user"
  let pcapPath := s!"/tmp/packet_check_{user}.pcap"
  wrpcap pcapPath 1 #[cap, cap]
  match ← rdpcap pcapPath with
  | .ok (_, caps) => check "wrpcap/rdpcap" (caps.size == 2)
  | .error _ => check "wrpcap/rdpcap" false
  check "pcap truncated" (decodeCaptureBytes (asciiBytes "not a pcap")).toOption.isNone

  -- Nat 除法不受 DSL 影響
  check "nat div" ((7 / 2 : Nat) == 3)

  let checks ← checksRef.get
  let failed := checks.filter (fun (_, ok) => !ok)
  for (name, ok) in checks do
    IO.println s!"{if ok then "PASS" else "FAIL"} {name}"
  IO.println s!"{checks.size - failed.size}/{checks.size} passed"
  return if failed.isEmpty then 0 else 1
