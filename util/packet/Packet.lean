import Packet.Codec
import Packet.Addr
import Packet.Dns
import Packet.Layer
import Packet.Ethernet
import Packet.Ip
import Packet.Transport
import Packet.PcapFile
import Packet.Capture

/-! # Packet：scapy/pcap 風格的封包處理

- 封包建構：`ether dst src / ipv4 src dst / udp 12345 53 / dnsQuery "example.com"`
  （`Packet.Layer`，長度與 checksum 自動填）。
- 封包解析：`Stack.decode` / `Stack.decodeIp` / `Stack.decodeLink`，
  `Stack.summary` / `Stack.show` 顯示。
- pcap 檔案：`wrpcap` / `rdpcap`（classic pcap 讀寫、pcapng 讀，純 Lean）。
- 即時擷取/送出：`sniff` / `sendp` / `sr1` / `listDevices`
  （libpcap C shim，需先 `sh util/packet/build.sh`，擷取通常需 root 權限）。

協定範圍（v1）：Ether、VLAN、ARP、IPv4、IPv6、ICMP、ICMPv6、UDP、TCP、DNS、Raw。
-/
