# packet: scapy/pcap-style packet handling

Python has scapy for crafting packets and libpcap for capturing them;
leanai's counterpart is `util/packet` (lean_lib `Packet`): pure-Lean
packet build/parse and pcap file I/O, plus live capture/inject via a
libpcap C shim. See [README.tw.md](README.tw.md) for the full guide.

```lean
import Packet
open Packet

let pkt : Stack :=
  ether (mac! "aa:bb:cc:dd:ee:ff") (mac! "11:22:33:44:55:66") /
  ipv4 ⟨192, 168, 1, 2⟩ ⟨8, 8, 8, 8⟩ /
  udp 12345 53 /
  dnsQuery "example.com"

pkt.summary   -- Ether .. / IP 192.168.1.2 > 8.8.8.8 / UDP 12345 > 53 / DNS Q example.com A
pkt.encode    -- ByteArray; ethertype/proto/lengths/checksums auto-filled
Stack.decode pkt.encode
```

- Protocols (v1): Ether, VLAN, ARP, IPv4, IPv6, ICMP, ICMPv6, UDP, TCP, DNS, Raw.
  Unknown ethertypes/protocols are preserved as Raw; truncated input
  returns `Except.error` instead of crashing.
- pcap files are pure Lean: `wrpcap` (classic) / `rdpcap` (classic + pcapng read).
- Live capture (`sniff` / `sendp` / `sr1` / `listDevices`) needs the shim:
  `sh util/packet/build.sh && lake build packetdemo`
  (macOS ships libpcap; Ubuntu: `sudo apt install libpcap-dev`).
  Capture/inject usually needs root (macOS `/dev/bpf*`, Linux `CAP_NET_RAW`).
- Offline tests: `lake env lean --run util/packet/tests/PacketCheck.lean` (36 checks).
- Tutorial: [doc/tutorial/22-packet.md](../../doc/tutorial/22-packet.md).
