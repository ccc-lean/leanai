# packet：scapy/pcap 風格的封包處理

Python 有 scapy 造封包、libpcap 擷封包；leanai 的對應是 `util/packet`
（lean_lib `Packet`）。純 Lean 的封包建構/解析與 pcap 檔案讀寫，加上
libpcap C shim 的即時擷取/送出。

## 快速開始

```lean
import Packet
open Packet

let pkt : Stack :=
  ether (mac! "aa:bb:cc:dd:ee:ff") (mac! "11:22:33:44:55:66") /
  ipv4 ⟨192, 168, 1, 2⟩ ⟨8, 8, 8, 8⟩ /
  udp 12345 53 /
  dnsQuery "example.com"

pkt.summary   -- Ether 11:22:.. > aa:bb:.. / IP 192.168.1.2 > 8.8.8.8 / UDP 12345 > 53 / DNS Q example.com A
pkt.show      -- 逐層欄位（仿 scapy show()）
pkt.encode    -- ByteArray；ethertype/proto/長度/checksum 自動填
Stack.decode pkt.encode  -- Except String Stack，逐層解析
```

即時擷取（需 libpcap 與權限，見下）：

```lean
let stats ← sniff { iface := "en0", filter := "udp port 53", count := 10 }
  fun cap => do IO.println cap.summary; return true
let reply ← sr1 "en0" arpPkt "arp" 3000   -- 送出並等回應
```

pcap 檔案（純 Lean，不需權限）：

```lean
wrpcap "out.pcap" 1 caps          -- classic pcap 寫入
let (linktype, caps) ← rdpcap "in.pcap"   -- classic / pcapng 自動判斷
```

## 模組

| 模組 | 內容 |
|---|---|
| `Packet.Codec` | endian 讀寫、internet checksum、hex/hexdump |
| `Packet.Addr` | MAC / IPv4 / IPv6 位址解析與顯示 |
| `Packet.Dns` | DNS 訊息編解碼（含名稱壓縮指標解析） |
| `Packet.Layer` | `Layer`/`Stack`、`/` 堆疊 DSL、encode/decode、summary/show、getters |
| `Packet.Ethernet` | ethertype 常數、`mac!`、ARP/Ether helper |
| `Packet.Ip` | proto 常數、位址分類、ICMP type 名稱 |
| `Packet.Transport` | TCP flag 常數與顯示、well-known port |
| `Packet.PcapFile` | `Captured`、classic pcap 讀寫、pcapng 讀取 |
| `Packet.Capture` | `sniff`/`sendp`/`sr1`/`listDevices`（libpcap FFI） |

協定（v1）：Ether、VLAN、ARP、IPv4、IPv6、ICMP、ICMPv6、UDP、TCP、DNS、Raw。
未知 ethertype/proto 或解析失敗的 payload 保留為 Raw，不遺失資料；
截斷輸入回 `Except.error`，不 crash。

## 建置與權限

純 Lean 部分零相依：`lake build Packet`。
即時擷取需 libpcap C shim（比照 ffmpeg 模式）：

```sh
sh util/packet/build.sh     # macOS 內建 libpcap；Ubuntu: sudo apt install libpcap-dev
lake build packetdemo
.lake/build/bin/packetdemo              # 離線示範（不需權限）
.lake/build/bin/packetdemo devices      # 列舉介面
sudo .lake/build/bin/packetdemo sniff en0 "udp port 53" 10
sudo .lake/build/bin/packetdemo arp en0 <srcMac> <srcIp> <targetIp>
```

擷取/送出通常需要權限：macOS 開 `/dev/bpf*` 需 root（或安裝 ChmodBPF
讓 admin 群組可用）；Linux 需 root 或 `CAP_NET_RAW`（`setcap cap_net_raw+ep`）。

## 測試

```sh
lake env lean --run util/packet/tests/PacketCheck.lean   # 36 項離線檢查
```

## 已知限制（v1）

- 不做 TCP 串流重組、IPv4 fragment 重組、802.11/radiotap、TLS 解密。
- pcapng 只讀不寫；classic pcap 寫入為 µs 解析度（ns 時間戳截斷）。
- ICMP/ICMPv6 非 echo 類型沿用 echo 佈局（id/seq 位置）；TCP 上的 DNS
  不處理 2-byte 長度前綴；IPv6 extension header 保留為 Raw。
- `sr1` 自己送出的封包也可能被擷取到，用 matchFn 過濾。
- 離線過濾用 Lean predicate（如 `fun p => p.hasPort 53`）；
  BPF filter 語法（tcpdump 式）僅即時擷取時交給 libpcap。
