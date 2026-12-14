import Game.Core
import Game.Input
import Game.Canvas
import Web

/-! # Game.Loop：單人（單客戶端）的伺服器 tick 迴圈（roadmap9 #3）

伺服器權威：輸入事件進佇列，每個 tick 依序 `legal?` 檢查後 `step`，
再送出最新 `Frame`。控制指令（暫停/重開/速度）即時生效；結束後顯示覆蓋層
1.5 秒自動重開（比照 `World.WebAnim.animateLoop`）。多人（房間/分派）在
roadmap9 #4/#5 的 `Game.Room`/`Game.Net`。
-/

namespace Game

/-! ## 輸入佇列與控制狀態 -/

/-- 上行輸入的緩衝（有界：滿了丟新事件，避免慢客戶端灌爆）。 -/
structure InputQueue where
  state : Std.Mutex (Array InputEvent)

namespace InputQueue

def new : IO InputQueue := do
  return { state := ← Std.Mutex.new (#[] : Array InputEvent) }

def push (q : InputQueue) (e : InputEvent) : IO Unit :=
  q.state.atomically do
    let a ← get
    if a.size < 64 then set (a.push e)

def drain (q : InputQueue) : IO (Array InputEvent) :=
  q.state.atomically do
    let a ← get
    set (#[] : Array InputEvent)
    return a

end InputQueue

/-- 迴圈控制旗標（由接收 fiber 寫、tick 迴圈讀）。 -/
structure LoopCtl where
  paused : Bool := false
  restart : Bool := false
  delayMs : Nat := 0   -- 0 表示用 cfg 的預設 tick

/-- 接收迴圈：解析上行 JSON，控制指令改旗標、輸入進佇列（連線關閉時結束）。 -/
partial def recvEvents (ws : Web.WSConn) (q : InputQueue) (ctl : IO.Ref LoopCtl) : IO Unit := do
  match ← ws.recv with
  | none => pure ()
  | some (.text s) => do
    match InputEvent.parse? s with
    | none => pure ()
    | some (.cmd "restart") => let c ← ctl.get; ctl.set { c with restart := true }
    | some (.cmd "pause") => let c ← ctl.get; ctl.set { c with paused := !c.paused }
    | some (.cmd "slow") => let c ← ctl.get; ctl.set { c with delayMs := 200 }
    | some (.cmd "fast") => let c ← ctl.get; ctl.set { c with delayMs := 40 }
    | some e => q.push e
    recvEvents ws q ctl
  | some (.binary _) => recvEvents ws q ctl

/-! ## 單人 tick 迴圈 -/

/-- 新 seed（毫秒級單調時鐘混合 `IO.rand`，重開一局即變）。 -/
def freshSeed : IO UInt64 := do
  let r ← IO.rand 0 4294967295
  let t ← IO.monoNanosNow
  return ((r ^^^ (t % 4294967296)).toUInt64)

/-- 處理一則控制指令後的 tick 設定。 -/
private def effTickMs (cfgTickMs : Nat) (ctl : LoopCtl) : Nat :=
  if ctl.delayMs == 0 then cfgTickMs else ctl.delayMs

/-- 單人遊戲迴圈：讀輸入 → 合法性檢查 → `step`/`stepIdle` → 送幀。
    客戶端斷線（送幀拋例外）時結束；結束後 1.5 秒自動重開。 -/
partial def runSolo [Game g] (ws : Web.WSConn)
    (decode : InputEvent → Option (Game.Input g)) (cfgTickMs : Nat) : IO Unit := do
  let q ← InputQueue.new
  let ctl ← IO.mkRef ({ })
  let _ ← IO.asTask (recvEvents ws q ctl)
  let mut s : Game.State g := Game.initial (← freshSeed)
  while true do
    let c ← ctl.get
    if c.restart then
      ctl.set { c with restart := false }
      s := Game.initial (← freshSeed)
      Game.Frame.send ws { w := 0, h := 0, shapes := Game.view s, over? := none }
      continue
    if c.paused then
      IO.sleep (120 : UInt32)
      continue
    if (Game.over s).isSome then
      IO.sleep (1500 : UInt32)
      s := Game.initial (← freshSeed)
      Game.Frame.send ws { w := 0, h := 0, shapes := Game.view s, over? := none }
      continue
    let es ← q.drain
    for e in es do
      match decode e with
      | none => pure ()
      | some i =>
        if Game.legal? s 0 i then
          s := Game.step s i
    s := Game.stepIdle s
    let sh := Game.view s
    let ov := Game.over s
    Game.Frame.send ws { w := 0, h := 0, shapes := sh, over? := ov }
    IO.sleep ((effTickMs cfgTickMs c).toUInt32)

/-! ## 伺服器組裝 -/

/-- 嘗試用系統命令開瀏覽器（macOS `open`、Linux `xdg-open`）；失敗不影響伺服器。 -/
def tryOpenBrowser (url : String) : IO Unit := do
  let cmd := if System.Platform.isOSX then "open" else "xdg-open"
  try
    let _ ← IO.Process.spawn { cmd := cmd, args := #[url] }
    pure ()
  catch _ => pure ()

/-- 單人遊戲伺服器：頁面 + `/game.js` + `/ws`（一個遊戲一個 port 一行程式碼）。 -/
def serveSolo [Game g] (heading : String) (port : Nat) (tickMs : Nat) (w h : Nat)
    (decode : InputEvent → Option (Game.Input g)) : IO Unit := do
  let app := Web.App.empty
    |>.get "/" (fun _ => pure (Web.Response.html (pageHtml heading w h)))
    |>.get "/game.js" (fun _ =>
      pure (Web.Response.bytes clientJs.toUTF8 "text/javascript; charset=utf-8"))
    |>.ws "/ws" (fun _ ws => do
      try
        runSolo ws decode tickMs
      catch _ =>
        pure ())   -- 客戶端斷線（outbox 關閉或滿），結束這局
  let url := s!"http://127.0.0.1:{port}/"
  IO.println s!"Game（{heading}）：開啟 {url}"
  tryOpenBrowser url
  app.run port.toUInt16

end Game
