# 22 封包處理：scapy / pcap

> **學完能做什麼**：用 Lean 造封包（Ether/IP/UDP/DNS 堆疊、checksum 自動填）、
> 解析封包、讀寫 pcap 檔、即時擷取與送出封包（libpcap）。
> 對應 Python 的 scapy + libpcap（tcpdump 背後那套）。

## 造一個封包

scapy 的招牌寫法是 `Ether()/IP()/UDP()/DNS()`，leanai 的 `Packet` 套件
（`util/packet/`）用同樣的 `/` 堆疊：

```lean
import Packet
open Packet

let pkt : Stack :=
  ether (mac! "aa:bb:cc:dd:ee:ff") (mac! "11:22:33:44:55:66") /
  ipv4 ⟨192, 168, 1, 2⟩ ⟨8, 8, 8, 8⟩ /
  udp 12345 53 /
  dnsQuery "example.com"

#eval pkt.summary
-- Ether 11:22:33:44:55:66 > aa:bb:cc:dd:ee:ff / IP 192.168.1.2 > 8.8.8.8
--   / UDP 12345 > 53 / DNS Q example.com A
#eval pkt.encode.size   -- 71
```

`encode` 時自動填：Ether 的 ethertype、IP 的 totalLength/proto/header
checksum、UDP 的 length 與含 pseudo-header 的 checksum。欄位若自己設了
`some 值` 就尊重你的值（例如偽造 checksum 做測試）。

`pkt.show` 逐層印欄位（仿 scapy 的 `show()`），`hexdump pkt.encode`
看原始 bytes。

## 解析封包

```lean
match Stack.decode pkt.encode with
| .ok p =>
  p.summary            -- 同上
  p.dns?               -- Option DnsMsg
  p.hasPort 53         -- true
| .error e => e        -- 截斷/格式錯誤回 Except，不 crash
```

逐層往下解：Ether →（VLAN）→ ARP/IPv4/IPv6 → ICMP/UDP/TCP →
（port 53 時嘗試 DNS）→ Raw。看不懂的 ethertype/proto 保留為 Raw，
資料不遺失；IP/UDP 長度之外的 padding 也另成 Raw 層。
`Stack.decodeIp` 從 IP 層起解，`Stack.decodeLink linktype` 依 pcap
linktype（1=Ethernet、101=raw IP、0=BSD loopback、113=Linux SLL）解。

其他 builder：`arpRequest sha spa tpa`、`icmpEcho id seq body`、
`tcp 40000 80 / rawStr "GET / HTTP/1.0\r\n\r\n"`、`vlan 100`、
`ipv6 src dst / icmpv6Echo 1 1`。位址解析：`MacAddr.parse?`、
`IPv4Addr.parse?`、`IPv6Addr.parse?`（支援 `::` 壓縮）。

## pcap 檔案

純 Lean，不需權限：

```lean
wrpcap "out.pcap" 1 caps                 -- classic pcap 寫入（µs 解析度）
let (linktype, caps) ← rdpcap "in.pcap"  -- classic / pcapng 自動判斷（pcapng 只讀）
for cap in caps do IO.println cap.summary
```

`Captured` 有 `tsSec`/`tsNanos`/`capLen`/`origLen`/`linktype`/`data`，
`cap.packet` 把 data 解成 `Stack`。離線過濾直接用 Lean predicate：
`caps.filter fun c => (c.packet.map (·.hasPort 53)).toOption.getD false`。

## 即時擷取與送出

需要 libpcap C shim 與權限（macOS 內建 libpcap、開 `/dev/bpf*` 需 sudo；
Ubuntu 先 `sudo apt install libpcap-dev`、擷取需 root 或 `CAP_NET_RAW`）：

```sh
sh util/packet/build.sh
lake build packetdemo
.lake/build/bin/packetdemo devices
sudo .lake/build/bin/packetdemo sniff en0 "udp port 53" 10
sudo .lake/build/bin/packetdemo arp en0 11:22:33:44:55:66 192.168.1.2 192.168.1.1
```

程式裡：

```lean
-- sniff：filter 是 tcpdump/BPF 語法，handler 回 false 停止
let stats ← sniff { iface := "en0", filter := "icmp", count := 5 }
  fun cap => do IO.println cap.summary; return true

-- sendp / sr1：送出、送出並等回應（matchFn 過濾，注意自己送的也可能被擷到）
sendp "en0" pkt
let reply ← sr1 "en0" arpPkt "arp" 3000
  (fun cap => (cap.packet.toOption.bind (·.arp?)).map (·.op == 2) |>.getD false)
```

## 限制（v1）

不做 TCP 串流重組、fragment 重組、802.11/radiotap、TLS 解密；
pcapng 只讀；ICMP 非 echo 類型沿用 echo 佈局；IPv6 extension header
保留為 Raw。完整說明見 `util/packet/README.tw.md`。

## 練習

1. 造一個 ICMP echo 封包，驗證 IP header checksum（`checksumValid`）。
2. 用 `wrpcap` 寫三個封包，再用 tcpdump/Wireshark 打開確認。
3. `sniff` 自己的 DNS 查詢（filter `udp port 53`），印出 `cap.packet` 的 DNS 問題名稱。
