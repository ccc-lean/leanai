# design12：packet（scapy/pcap）設計與決策紀錄

2026-12-17 規劃、確認、實作。目標：leanai 補上 Python scapy + libpcap
對應功能（造封包、解析、pcap 檔、即時擷取/送出）。

## 決策（D1–D6，使用者確認）

- **D1 位置與命名**：`util/packet/` + lean_lib `Packet`（模組 `Packet.*`，
  避開 `Net` 與 Lean 內建 `Std.Net` 衝突）。過程中曾改頂層 `net/`，後恢復 `util/`。
- **D2 原生後端**：libpcap C shim（`c/leanai_packet_shim.c` + `build.sh` +
  lakefile `packetShimO` target，比照 ffmpeg）。macOS 內建 libpcap；
  Linux 需 libpcap-dev。不用 Rust pcap crate（多一層相依，底層仍是 libpcap），
  不用 raw socket（Linux AF_PACKET 與 macOS BPF 兩套實作）。
- **D3 堆疊 DSL**：`ether .. / ipv4 .. / udp .. / dnsQuery ..`。
  實作不用新 notation：四個 `HDiv` 實例（Layer/Stack 兩兩組合 → Stack），
  `/` 左結合往後附加；實測不影響 Nat 除法。
- **D4 v1 協定**：Ether、VLAN、ARP、IPv4、IPv6、ICMP、ICMPv6、UDP、TCP、DNS、Raw。
- **D5 pcapng**：只讀不寫（classic pcap 讀寫，寫入 µs 解析度）。
- **D6 送出**：`sendp` + `sr1` 都做（需 root，文件明示）。

## 架構

- 純 Lean 核心零相依：Codec（endian/checksum/hex）、Addr、Dns、
  Layer（結構 + encode 自動填 ethertype/proto/長度/checksum + decode 逐層）、
  PcapFile（classic 四種 magic、pcapng SHB/IDB/EPB/SPB + tsresol）。
- 未知 ethertype/proto、解析失敗 payload、長度外 padding 保留 Raw；
  截斷回 `Except.error`。decode 填 `some` 實際值使 roundtrip 穩定。
- Capture：9 個 extern（list_devices/open_live/set_filter/next/send/
  datalink/stats/close/last_error），Lean 端只見 UInt64 handle + ByteArray；
  `next` 回傳 status byte + LE 標頭 + data。`sniff`/`sendp`/`sr1` 以
  try/finally 保證關閉 handle；權限錯誤訊息含 sudo/CAP_NET_RAW 提示。
- lakefile：`lean_lib Packet`（srcDir `util/packet`）、`packetdemo` 執行檔
  （`moreLinkObjs := #[packetShimO]`、`packetLinkArgs`；Linux 加 `-B` 用系統 crt，
  同 gui 的 glibc 相容處理）。`Leanai.lean` 加 `import Packet`（比照 DB 的 FFI 先例）。

## 驗證證據（VM，2026-12-17）

- `lake build Packet` 成功（22 jobs）；`lake build Leanai` 成功（324 jobs）。
- `tests/PacketCheck.lean` 36/36（checksum RFC 1071 向量、DNS/ARP/ICMP/TCP+VLAN/
  IPv6 roundtrip、pcap roundtrip、截斷錯誤、Nat 除法不受 DSL 影響）。
- pcap 格式與 Python `struct` 雙向交叉驗證通過（BE ns 讀、LE µs 寫逐欄核對）。
- VM 裝 libpcap-dev 後 shim 真實編譯、`packetdemo` 連結成功、離線示範輸出正確。
- VM sandbox 禁 raw socket（root 亦然），即時擷取/送出改在 Mac 驗證。
- **Mac 實測通過（2026-12-17，`util/packet/mac_test.sh`）**：cccuser 帳號
  建置 + PacketCheck 36/36 + 介面列舉（手機連線介面 en1）；cccimac
  （管理員）帳號 sudo sniff 擷取到 ping 閘道的 ICMP echo-request/reply，
  arp 子命令送出 ARP request 並收到手機閘道的 ARP reply。
  注意：cccuser 非管理員不能 sudo；elan 裝在 cccuser，換帳號需
  PATH + ELAN_HOME 指向 /Users/cccuser/.elan；build 產物與 /tmp 暫存檔
  跨帳號有權限/sticky-bit 問題（demo/check 暫存檔已改 per-user 路徑）。
  Mac 首跑發現 Lean 連結器 sysroot 指向 toolchain 找不到 `-lpcap`，
  已比照 gui 補 `-Wl,-syslibroot,<SDK>`；`pcap_lookupdev` 已改
  `pcap_findalldevs` 第一個介面（消除 deprecated 警告）。

## v1 不做

TCP 串流重組、IPv4 fragment 重組、802.11/radiotap、TLS 解密、
scapy contrib 全協定、pcapng 寫入、BPF 語法的離線實作
（離線用 Lean predicate；即時擷取的 BPF 交給 libpcap）。
