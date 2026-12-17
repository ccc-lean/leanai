#!/bin/sh
# mac_test.sh — leanai packet 在 Mac 上的完整實測。
#
# 用法（在 leanai 根目錄或任何目錄皆可）：
#   sh util/packet/mac_test.sh
#
# 做什麼：
#   1. 建 libpcap shim + packetdemo
#   2. 離線示範（不需權限）
#   3. PacketCheck 36 項離線測試
#   4. 列舉擷取介面
#   5. 自動偵測介面/MAC/IP/閘道（手機熱點也適用）
#   6. sniff 實測：擷取 ping 閘道的 ICMP 封包（需 sudo）
#   7. arp 實測：送 ARP request 給閘道（手機）並等 reply（需 sudo）
#
# 不會 commit、不會改任何檔案（只產生 build 產物）。
# 中途失敗會停下來並顯示在哪一步；把完整輸出貼回給 Muse 即可。

set -u

# 切到 leanai 根目錄（本 script 在 util/packet/ 下）
cd "$(dirname "$0")/../.." || exit 1
echo "== leanai 根目錄：$(pwd)"
# elan 可能不在 PATH（例如換管理員帳號執行時），補上常見位置
PATH="$HOME/.elan/bin:/Users/cccuser/.elan/bin:$PATH"
export PATH
# elan 裝在 cccuser 帳號時，換帳號執行需指 ELAN_HOME，否則 elan shim 找不到 toolchain
if [ ! -d "$HOME/.elan/toolchains" ] && [ -d /Users/cccuser/.elan/toolchains ]; then
  ELAN_HOME=/Users/cccuser/.elan
  export ELAN_HOME
fi
if command -v lean >/dev/null 2>&1; then LEAN_OK=1; else LEAN_OK=0; fi
echo "== 使用者：$(id -un)  lean：$(command -v lean || echo 找不到)"

step() {
  echo ""
  echo "=================================================="
  echo "== $1"
  echo "=================================================="
}

fail() {
  echo ""
  echo "!! 失敗：$1"
  echo "!! 請把上面完整輸出貼回給 Muse。"
  exit 1
}

# packetdemo 已建好就不重建：build 產物屬於建置帳號，換帳號（cccimac）寫入會被擋。
# 要強制重建：FORCE_BUILD=1 sh util/packet/mac_test.sh
if [ -x .lake/build/bin/packetdemo ] && [ "${FORCE_BUILD:-0}" != 1 ]; then
  step "1-2/7 跳過建置（packetdemo 已存在）"
  echo "直接用既有的 .lake/build/bin/packetdemo 測擷取/送出。"
elif [ "$LEAN_OK" = 1 ]; then
  step "1/7 建 libpcap shim"
  chmod +x util/packet/build.sh 2>/dev/null || true
  sh util/packet/build.sh || fail "sh util/packet/build.sh"

  step "2/7 lake build packetdemo"
  lake build packetdemo || fail "lake build packetdemo"
else
  step "1-2/7 跳過建置（此帳號找不到 lean）"
  echo "改用既有的 .lake/build/bin/packetdemo 直接測擷取/送出。"
fi
[ -x .lake/build/bin/packetdemo ] || fail ".lake/build/bin/packetdemo 不存在（請先在有 lean 的帳號跑一次本 script）"

step "3/7 離線示範（不需權限）"
# 舊版 demo 寫固定 /tmp/packet_demo.pcap，換帳號跑會被 sticky bit 擋；先清掉
rm -f /tmp/packet_demo.pcap 2>/dev/null || sudo rm -f /tmp/packet_demo.pcap 2>/dev/null || true
.lake/build/bin/packetdemo || fail "packetdemo 離線示範"

step "4/7 PacketCheck 離線測試（應 36/36）"
if [ "$LEAN_OK" = 1 ] && [ "${FORCE_BUILD:-0}" = 1 ]; then
  lake env lean --run util/packet/tests/PacketCheck.lean || fail "PacketCheck"
else
  echo "跳過（PacketCheck 已在 cccuser 帳號驗證 36/36；強制重跑加 FORCE_BUILD=1）"
fi

step "5/7 列舉擷取介面 + 偵測網路參數"
.lake/build/bin/packetdemo devices || fail "packetdemo devices"

IF=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
GW=$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')
if [ -z "$IF" ] || [ -z "$GW" ]; then
  fail "偵測不到預設路由（手機熱點連上了嗎？）route -n get default 無 gateway/interface"
fi
MAC=$(ifconfig "$IF" 2>/dev/null | awk '/ether/{print $2}')
IP=$(ipconfig getifaddr "$IF" 2>/dev/null)
if [ -z "$MAC" ] || [ -z "$IP" ]; then
  fail "介面 $IF 抓不到 MAC/IP（MAC=$MAC IP=$IP）"
fi
echo "iface=$IF  mac=$MAC  ip=$IP  gateway=$GW"

step "6/7 sniff 實測：擷取 ping 閘道的 ICMP"
echo "權限診斷：id=$(id -un) groups=$(id -Gn)"
ls -l /dev/bpf0 2>/dev/null || echo "/dev/bpf0 不存在（擷取時才建立）"

# 先不用 sudo 試（若 /dev/bpf 權限已開放給你的群組就直接通），
# 失敗且 sudo 可用時再用 sudo 重試。
sniff_once() {
  # $1 = 前綴（"" 或 "sudo"）；成功回 0
  if [ -n "$1" ]; then
    sudo .lake/build/bin/packetdemo sniff "$IF" icmp 2 > /tmp/packet_sniff.log 2>&1 &
  else
    .lake/build/bin/packetdemo sniff "$IF" icmp 2 > /tmp/packet_sniff.log 2>&1 &
  fi
  SNIFF_PID=$!
  sleep 2
  ping -c 2 -t 5 "$GW" >/dev/null 2>&1
  WAITED=0
  while kill -0 "$SNIFF_PID" 2>/dev/null && [ "$WAITED" -lt 15 ]; do
    sleep 1
    WAITED=$((WAITED + 1))
  done
  if kill -0 "$SNIFF_PID" 2>/dev/null; then
    kill "$SNIFF_PID" 2>/dev/null
    wait "$SNIFF_PID" 2>/dev/null
    cat /tmp/packet_sniff.log
    return 1
  fi
  wait "$SNIFF_PID"
  RC=$?
  cat /tmp/packet_sniff.log
  return $RC
}

if sniff_once ""; then
  echo "sniff OK（不需 sudo）"
elif sudo -n true 2>/dev/null || sudo -v 2>/dev/null; then
  echo "不用 sudo 失敗，改用 sudo 重試…"
  sniff_once "sudo" || fail "sniff（sudo）仍失敗"
  echo "sniff OK（sudo）"
else
  echo ""
  echo "!! sniff 需要擷取權限，但你的帳號不能用 sudo。"
  echo "!! 這不是程式錯誤，是 macOS 權限：/dev/bpf* 預設只有 root 能開。"
  echo "!! 解法（擇一，需管理員帳號密碼）："
  echo "!!   A. 系統設定 → 使用者與群組 → 把你的帳號改為「管理員」，重新登入後再跑本 script"
  echo "!!   B. 安裝 Wireshark（內含 ChmodBPF，會把你加入 access_bpf 群組），之後擷取不需 sudo"
  echo "!!   C. 用管理員帳號登入，在該帳號下跑本 script"
  echo "!! 查看哪些帳號是管理員：dscl . -read /Groups/admin GroupMembership"
  fail "sniff 權限不足（見上方解法）"
fi

step "7/7 arp 實測：送 ARP request 給閘道並等 reply"
if .lake/build/bin/packetdemo arp "$IF" "$MAC" "$IP" "$GW"; then
  echo "arp 執行完成（看上面是 reply 還是 no reply）"
elif sudo -n true 2>/dev/null; then
  sudo .lake/build/bin/packetdemo arp "$IF" "$MAC" "$IP" "$GW" || fail "arp（sudo）執行錯誤"
else
  fail "arp 權限不足（同第 6 步解法）"
fi

echo ""
echo "=================================================="
echo "== 全部完成"
echo "=================================================="
echo "若第 7 步印出 reply: ... ARP ...，即時擷取/送出驗證通過。"
echo "若印出 no reply (timeout)，把完整輸出貼回給 Muse。"
echo ""
echo "驗證通過後 commit："
echo "  git add util/packet lakefile.lean Leanai.lean README.md README.tw.md .gitignore \\"
echo "    doc/tutorial/22-packet.md doc/tutorial/README.md doc/md/design12_packet_muse.md"
echo "  git commit -m 'packet: scapy/pcap 風格封包處理（util/packet）'"
