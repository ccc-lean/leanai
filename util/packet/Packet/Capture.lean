import Packet.Codec
import Packet.Layer
import Packet.PcapFile

/-! # 即時擷取 / 送出（libpcap 後端的 FFI 包裝）

對應 scapy 的 `sniff` / `sendp` / `sr1`，底層為 `c/leanai_packet_shim.c`
（libpcap C shim，比照 util/ffmpeg 的模式：Lean 端只看到 UInt64 handle
與 ByteArray）。建置需先 `sh util/packet/build.sh`，執行檔連結需 `-lpcap`
（macOS 內建 libpcap；Ubuntu/Debian 需 `sudo apt install libpcap-dev`）。

權限：擷取與送出通常需要特權——macOS 開 `/dev/bpf*` 需 root
（或 admin 群組 + ChmodBPF），Linux 需 root 或 CAP_NET_RAW。
權限不足時開啟會擲出 `IO` 例外，訊息含 libpcap 的錯誤與上述提示。

- `listDevices`：列舉可擷取的介面。
- `sniff cfg handler`：即時擷取，handler 回 `false` 或達 `cfg.count` 停止。
- `sendp iface pkt`：送出一個封包（L2 注入）。
- `sr1 iface pkt`：送出後等第一個符合條件的回應封包（逾時回 `none`）。 -/

namespace Packet

@[extern "leanai_packet_list_devices"]
opaque listDevicesFF : IO String

@[extern "leanai_packet_open_live"]
opaque openLiveFF (iface : @& String) (snaplen : UInt32) (promisc : Bool)
    (timeoutMs : UInt32) : IO UInt64

@[extern "leanai_packet_set_filter"]
opaque setFilterFF (h : UInt64) (filter : @& String) : IO Bool

@[extern "leanai_packet_next"]
opaque nextFF (h : UInt64) : IO ByteArray

@[extern "leanai_packet_send"]
opaque sendFF (h : UInt64) (data : @& ByteArray) : IO Bool

@[extern "leanai_packet_datalink"]
opaque datalinkFF (h : UInt64) : IO Int32

@[extern "leanai_packet_stats"]
opaque statsFF (h : UInt64) : IO String

@[extern "leanai_packet_close"]
opaque closeFF (h : UInt64) : IO Unit

@[extern "leanai_packet_last_error"]
opaque lastErrorFF : IO String

/-- 權限提示（開啟/送出失敗時附在錯誤訊息後）。 -/
private def permissionHint : String :=
  "（擷取/送出通常需要權限：macOS 開 /dev/bpf 需 sudo，Linux 需 root 或 CAP_NET_RAW）"

/-- 一個可擷取的網路介面。 -/
structure Device where
  name : String
  description : String
  deriving Repr, Inhabited

/-- 列舉可擷取的介面（libpcap `pcap_findalldevs`）。 -/
def listDevices : IO (Array Device) := do
  let s ← listDevicesFF
  if s.isEmpty then
    let err ← lastErrorFF
    if err.isEmpty then return #[]
    else throw (IO.userError s!"listDevices 失敗：{err}{permissionHint}")
  let devs := (s.splitOn "\n").filterMap fun line =>
    if line.isEmpty then none
    else match line.splitOn "\t" with
      | name :: rest => some { name := name, description := String.intercalate "\t" rest }
      | [] => none
  return devs.toArray

/-- 即時擷取設定。`iface` 空字串 = libpcap 預設介面；
    `filter` 為 BPF/tcpdump 語法（空字串 = 不過濾）；
    `count` 為 0 表示不限（靠 handler 回 `false` 停止）。 -/
structure CaptureConfig where
  iface : String := ""
  filter : String := ""
  snaplen : Nat := 262144
  promisc : Bool := false
  timeoutMs : Nat := 1000
  count : Nat := 0
  deriving Repr, Inhabited

/-- 擷取統計（libpcap `pcap_stats`）：收到、核心丟棄、介面丟棄的封包數。 -/
structure CaptureStats where
  received : Nat
  dropped : Nat
  ifDropped : Nat
  deriving Repr, Inhabited

/-- 依設定開啟擷取 handle；失敗擲出含 last_error 與權限提示的例外。 -/
private def openOrThrow (cfg : CaptureConfig) : IO UInt64 := do
  let h ← openLiveFF cfg.iface cfg.snaplen.toUInt32 cfg.promisc cfg.timeoutMs.toUInt32
  if h == 0 then
    throw (IO.userError s!"開啟擷取介面失敗（iface={cfg.iface}）：{← lastErrorFF}{permissionHint}")
  return h

/-- 設定 BPF 過濾器；失敗擲出例外。 -/
private def setFilterOrThrow (h : UInt64) (filter : String) : IO Unit := do
  if !(← setFilterFF h filter) then
    throw (IO.userError s!"設定 BPF filter 失敗（{filter}）：{← lastErrorFF}")

/-- 讀取擷取統計；解析失敗時回全 0（統計只是輔助資訊，不讓它掩蓋主流程）。 -/
private def statsOf (h : UInt64) : IO CaptureStats := do
  let s ← statsFF h
  match (s.splitOn " ").filter (fun x => !x.isEmpty) with
  | [r, d, i] =>
    return { received := r.toNat?.getD 0, dropped := d.toNat?.getD 0,
             ifDropped := i.toNat?.getD 0 }
  | _ => return { received := 0, dropped := 0, ifDropped := 0 }

/-- 由 nextFF 的回傳格式解析小端序整數（格式見 shim 的 leanai_packet_next）。 -/
private def getU32leAt (b : ByteArray) (i : Nat) : Nat :=
  (b[i]!).toNat + (b[i + 1]!).toNat * 256 + (b[i + 2]!).toNat * 65536
    + (b[i + 3]!).toNat * 16777216

private def getU64leAt (b : ByteArray) (i : Nat) : Nat :=
  getU32leAt b i + getU32leAt b (i + 4) * 4294967296

/-- 讀取下一個封包：timeout 回 `none`，error/EOF 擲出例外。 -/
private def nextCaptured (h : UInt64) (linktype : Nat) : IO (Option Captured) := do
  let b ← nextFF h
  if b.size == 0 then
    throw (IO.userError s!"擷取讀取失敗：{← lastErrorFF}")
  let status := b[0]!
  if status == 0 then
    return none
  else if status == 1 then
    if b.size < 21 then
      throw (IO.userError "擷取讀取失敗：shim 回傳格式錯誤（長度不足）")
    return some {
      tsSec := getU64leAt b 1
      tsNanos := getU32leAt b 9 * 1000
      capLen := getU32leAt b 13
      origLen := getU32leAt b 17
      linktype := linktype
      data := b.extract 21 b.size }
  else
    throw (IO.userError s!"擷取讀取失敗：{← lastErrorFF}")

/-- datalink 型別轉 Nat（負值視為 0）。 -/
private def linktypeOf (h : UInt64) : IO Nat := do
  let lt ← datalinkFF h
  return lt.toInt.toNat

/-- sniff 主迴圈：timeout 續等，handler 回 `false` 或達 count 停止。 -/
private partial def sniffLoop (h : UInt64) (linktype : Nat) (cfg : CaptureConfig)
    (handler : Captured → IO Bool) (seen : Nat) : IO Unit := do
  match ← nextCaptured h linktype with
  | none => sniffLoop h linktype cfg handler seen
  | some cap =>
    let seen := seen + 1
    let cont ← handler cap
    if !cont || (cfg.count != 0 && seen >= cfg.count) then
      return
    else
      sniffLoop h linktype cfg handler seen

/-- 即時擷取：開裝置、設 filter、逐封包呼叫 handler（回 `false` 停止，
    或達 `cfg.count` 停止；count 為 0 = 不限），最後回傳擷取統計。
    開啟或 filter 失敗擲出 `IO` 例外（含權限提示）。 -/
def sniff (cfg : CaptureConfig) (handler : Captured → IO Bool) : IO CaptureStats := do
  let h ← openOrThrow cfg
  try
    setFilterOrThrow h cfg.filter
    let linktype ← linktypeOf h
    sniffLoop h linktype cfg handler 0
    statsOf h
  finally
    closeFF h

/-- 送出原始 bytes（L2 注入）：開裝置、送出、關閉。 -/
def sendpBytes (iface : String) (data : ByteArray) : IO Unit := do
  let h ← openOrThrow { iface := iface }
  try
    if !(← sendFF h data) then
      throw (IO.userError s!"送出封包失敗（iface={iface}）：{← lastErrorFF}{permissionHint}")
  finally
    closeFF h

/-- 送出一個封包（對應 scapy `sendp`）：encode 後 L2 注入。 -/
def sendp (iface : String) (pkt : Stack) : IO Unit :=
  sendpBytes iface pkt.encode

/-- sr1 等待迴圈：在總時限內等第一個 matchFn 為 true 的封包。
    單次 next 最多阻塞 shim 的 timeout（sr1 設為 ≤100ms），
    故逾時判定最多晚約 100ms。 -/
private partial def sr1Loop (h : UInt64) (linktype : Nat) (deadlineMs : Nat)
    (matchFn : Captured → Bool) : IO (Option Captured) := do
  if (← IO.monoMsNow) >= deadlineMs then
    return none
  match ← nextCaptured h linktype with
  | none => sr1Loop h linktype deadlineMs matchFn
  | some cap =>
    if matchFn cap then return some cap
    else sr1Loop h linktype deadlineMs matchFn

/-- 送出封包並等回應（對應 scapy `sr1`）：開裝置、設 filter、先送出，
    再於 `timeoutMs` 總時限內等第一個 `matchFn` 為 true 的封包，逾時回 `none`。
    注意：自己送出的封包也可能被擷取到，必要時以 filter 或 matchFn 排除。 -/
def sr1 (iface : String) (pkt : Stack) (filter : String := "")
    (timeoutMs : Nat := 2000) (matchFn : Captured → Bool := fun _ => true) :
    IO (Option Captured) := do
  let cfg : CaptureConfig :=
    { iface := iface, filter := filter, timeoutMs := min 100 (max 1 timeoutMs) }
  let h ← openOrThrow cfg
  try
    setFilterOrThrow h filter
    if !(← sendFF h pkt.encode) then
      throw (IO.userError s!"送出封包失敗（iface={iface}）：{← lastErrorFF}{permissionHint}")
    let linktype ← linktypeOf h
    let deadlineMs := (← IO.monoMsNow) + timeoutMs
    sr1Loop h linktype deadlineMs matchFn
  finally
    closeFF h

end Packet
