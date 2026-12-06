import LeanWeb
import World.Env

/-! # 環境呈現的共用工具（單面板網頁、文字模式迴圈、動畫伺服器）

`FrozenLakeMain` 與 `CartPoleMain` 共用：

- `renderMode = "ansi"`：`runTextEpisodes` 在終端機以 ANSI 清屏碼逐幀重繪。
- `renderMode = "human"`：`serveAnimation` 啟動 leanweb 伺服器，把
  `env.render`（JSON 幀）經 WebSocket 送給單面板頁面的 canvas，並嘗試自動開瀏覽器。
- `renderMode = "none"`：不渲染，只在每回合結束印摘要。 -/

namespace World.WebAnim
open LeanWeb Lean

/-! ## 單面板前端頁面 -/

/-- 頁面模板：`@@HEADING@@`、`@@W@@`、`@@H@@`、`@@BUTTONS@@`、`@@DRAW@@` 會被 `pageHtml` 替換。
    每個執行檔只有一個面板與一條 WebSocket（`/ws`）。 -/
def pageTemplate : String := r##"<!doctype html>
<html><head><meta charset="utf-8"><title>@@HEADING@@</title>
<style>
 body{font-family:sans-serif;background:#0f141a;color:#e8e8e8;text-align:center;margin:0;padding:16px}
 h1{font-size:1.3em;margin:10px 0}
 .panel{display:inline-block;margin:10px;background:#171e29;border-radius:10px;padding:10px 18px}
 canvas{background:#10151f;border-radius:8px;display:block;margin:0 auto}
 .stat{min-height:1.5em;color:#9fe8b0;font-size:0.95em}
 button{padding:4px 12px;margin:2px;background:#2a3550;color:#eee;border:0;
        border-radius:4px;cursor:pointer}
 button:hover{background:#3a4a70}
</style></head><body>
<h1>@@HEADING@@</h1>
<div class="panel">
 <canvas id="c" width="@@W@@" height="@@H@@"></canvas>
 <div class="stat" id="stat">連線中…</div>
 @@BUTTONS@@
</div>
<script>
const ws = new WebSocket('ws://' + location.host + '/ws');
ws.onmessage = e => { try { onFrame(JSON.parse(e.data)); } catch (err) {} };
ws.onclose = () => { setTimeout(() => location.reload(), 1000); };
function ctl(cmd) { if (ws.readyState === 1) ws.send(JSON.stringify({cmd: cmd})); }
@@DRAW@@
</script></body></html>"##

/-- 以各執行檔的標題、畫布尺寸、按鈕與繪圖 JS 產生頁面。 -/
def pageHtml (heading : String) (w h : Nat) (buttons drawJs : String) : String :=
  pageTemplate
    |>.replace "@@HEADING@@" heading
    |>.replace "@@W@@" (toString w)
    |>.replace "@@H@@" (toString h)
    |>.replace "@@BUTTONS@@" buttons
    |>.replace "@@DRAW@@" drawJs

/-! ## 客戶端指令與動畫迴圈 -/

structure Ctl where
  paused : Bool := false
  restart : Bool := false
  delayMs : Nat := 0   -- 0 表示用環境的 defaultDelayMs

/-- 處理一則客戶端指令；格式錯誤時忽略。 -/
def applyCmd (ctl : IO.Ref Ctl) (s : String) : IO Unit := do
  match Json.parse s with
  | .error _ => pure ()
  | .ok j =>
    let cmd? := (j.getObjVal? "cmd").toOption >>= (fun v => (v.getStr?).toOption)
    let c ← ctl.get
    match cmd? with
    | some "restart" => ctl.set { c with restart := true }
    | some "pause"   => ctl.set { c with paused := !c.paused }
    | some "slow"    => ctl.set { c with delayMs := 120 }
    | some "fast"    => ctl.set { c with delayMs := 12 }
    | _ => pure ()

/-- 接收迴圈：持續讀取客戶端指令（連線關閉時結束）。 -/
partial def recvCmds (ws : WSConn) (ctl : IO.Ref Ctl) : IO Unit := do
  match ← ws.recv with
  | none => pure ()
  | some (.text s) => applyCmd ctl s; recvCmds ws ctl
  | some (.binary _) => recvCmds ws ctl

/-- 傳送一幀；客戶端已斷線（佇列滿／關閉）時拋出例外。 -/
def sendFrame (ws : WSConn) (s : String) : IO Unit := ws.sendText s

/-- 通用動畫迴圈：render → step(env.policy) → render → …，
    回合結束顯示結果後自動重開（`render_mode = "human"` 的環境）。 -/
partial def animateLoop (ws : WSConn) (env : Env) (ctl : IO.Ref Ctl) : IO Unit := do
  env.reset
  sendFrame ws (← env.render)
  while true do
    let c ← ctl.get
    if c.restart then
      ctl.set { c with restart := false }
      break
    if c.paused then
      IO.sleep (120 : UInt32)
      continue
    let a ← env.policy
    let _ ← env.step a
    sendFrame ws (← env.render)
    if (← env.outcome) != "" then
      break
    IO.sleep ((if c.delayMs == 0 then env.defaultDelayMs else c.delayMs).toUInt32)
  -- 讓觀眾看清結果再重開（按「重新開始」時 outcome 為空，直接重來）
  if (← env.outcome) != "" then
    IO.sleep (1500 : UInt32)
  animateLoop ws env ctl

/-- 共用的 ws 端點：啟動接收指令的 fiber，再跑通用動畫迴圈。 -/
def wsGame (id : String) (seed : Option Nat := none) : WSHandler := fun _ ws => do
  let env ← World.make id (renderMode := "human") (seed := seed)
  let ctl : IO.Ref Ctl ← IO.mkRef { }
  let _ ← IO.asTask (recvCmds ws ctl)
  try
    animateLoop ws env ctl
  catch _ =>
    pure ()   -- 客戶端斷線（outbox 關閉或滿），結束動畫

/-! ## human 模式的動畫伺服器 -/

/-- 嘗試用系統命令開瀏覽器（macOS `open`、Linux `xdg-open`）；失敗不影響伺服器。 -/
def tryOpenBrowser (url : String) : IO Unit := do
  let cmd := if System.Platform.isOSX then "open" else "xdg-open"
  try
    let _ ← IO.Process.spawn { cmd := cmd, args := #[url] }
    pure ()
  catch _ => pure ()

/-- 啟動單面板動畫伺服器（`render_mode = "human"`）。 -/
def serveAnimation (id heading : String) (w h : Nat) (buttons drawJs : String)
    (port : Nat) (seed : Option Nat := none) : IO Unit := do
  let app := App.empty
    |>.get "/" (fun _ => pure (Response.html (pageHtml heading w h buttons drawJs)))
    |>.ws "/ws" (wsGame id seed)
  let url := s!"http://127.0.0.1:{port}/"
  IO.println s!"{id} 動畫（render_mode=human）：開啟 {url}"
  tryOpenBrowser url
  app.run port.toUInt16

/-! ## 文字模式（ansi／none） -/

/-- 文字模式的回合迴圈：`ansi` 在終端機以清屏碼逐幀重繪；
    `none` 不渲染，只在每回合結束印摘要。 -/
def runTextEpisodes (env : Env) (episodes : Nat) : IO Unit := do
  for e in [1:episodes + 1] do
    env.reset
    let mut steps := 0
    let mut total := 0.0
    if env.renderMode == .ansi then
      IO.println s!"── 第 {e} 回合 ──"
    while true do
      let a ← env.policy
      let (r, done) ← env.step a
      steps := steps + 1
      total := total + r
      if env.renderMode == .ansi then
        IO.print "\x1b[2J\x1b[1;1H"   -- 清屏、游標回左上（終端機動畫）
        IO.println (← env.render)
        IO.println ""
        IO.sleep ((max env.defaultDelayMs 50).toUInt32)
      if done then break
    let oc ← env.outcome
    if env.renderMode == .none then
      IO.println (s!"第 {e} 回合：{steps} 步，累計獎勵 {total}" ++
        (if oc.isEmpty then "" else s!"，{oc}"))
    else
      IO.println s!"── 第 {e} 回合結束：{oc} ──"
      IO.sleep (1200 : UInt32)

end World.WebAnim
