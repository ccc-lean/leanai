#!/bin/sh
# 建置 packet 套件的原生部分：libpcap C shim（即時擷取 / 送出）。
# 需要：cc、libpcap 開發檔（macOS 內建 libpcap，無需安裝；
# Ubuntu/Debian: sudo apt install libpcap-dev）。
# 連結執行檔時需加 -lpcap（見 lakefile 的 packetLinkArgs）。
set -e
# elan 可能不在 PATH（例如換管理員帳號執行時），補上常見位置
PATH="$HOME/.elan/bin:/Users/cccuser/.elan/bin:$PATH"
export PATH
# elan 裝在 cccuser 帳號時，換帳號執行需指 ELAN_HOME，否則 elan shim 找不到 toolchain
if [ ! -d "$HOME/.elan/toolchains" ] && [ -d /Users/cccuser/.elan/toolchains ]; then
  ELAN_HOME=/Users/cccuser/.elan
  export ELAN_HOME
fi
cd "$(dirname "$0")"
mkdir -p build

# 先檢查 pcap/pcap.h 是否存在，缺了給清楚訊息而非 cc 的原始錯誤。
if ! printf '#include <pcap/pcap.h>\n' | cc -E -x c - >/dev/null 2>&1; then
  echo "error: 找不到 pcap/pcap.h（libpcap 開發檔未安裝）" >&2
  echo "  macOS: 系統內建 libpcap，若仍找不到請安裝 Xcode Command Line Tools" >&2
  echo "  Ubuntu/Debian: sudo apt install libpcap-dev" >&2
  exit 1
fi

if ! command -v lean >/dev/null 2>&1; then
  echo "error: 找不到 lean（需要 lean --print-prefix 取得 lean.h 路徑）" >&2
  echo "  請確認 elan 的 bin 目錄在 PATH 中" >&2
  exit 1
fi

LEAN_INC="$(lean --print-prefix)/include"
cc -c -fPIC -O2 -I"$LEAN_INC" c/leanai_packet_shim.c -o build/leanai_packet_shim.o
echo "built: build/leanai_packet_shim.o"
echo "link flags: -lpcap"
