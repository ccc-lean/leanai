import LeanWeb
import World.FrozenLake
import World.CartPole

/-! # 瀏覽器動畫（leanweb WebSocket）

啟動 `lake exe animate [埠號]`（預設 8765）後開啟 http://127.0.0.1:8765/：

- **FrozenLake**：`/ws/lake` 每一步送出 JSON 狀態（格子地圖＋代理人位置＋結果），
  瀏覽器以 canvas 繪製；回合結束（到達目標／掉進洞）後自動重新開始。
- **CartPole**：`/ws/cart` 以 30ms 間隔送出車位置與竿角度，繪成小車＋倒立竿。

客戶端可送 JSON 指令 `{"game": "...", "cmd": "..."}`：
`restart`（FrozenLake 立即重開）、`pause`（CartPole 暫停／繼續）、
`slow`／`fast`（CartPole 放慢／加快）。斷線時傳送端以例外結束迴圈。 -/

namespace World.Animate
open LeanWeb Lean

/-! ## 前端頁面 -/

def indexHtml : String := r##"<!doctype html>
<html><head><meta charset="utf-8"><title>world 動畫</title>
<style>
 body{font-family:sans-serif;background:#0f141a;color:#e8e8e8;text-align:center;margin:0;padding:16px}
 h1{font-size:1.3em} h2{font-size:1.1em;margin:8px 0}
 .panel{display:inline-block;margin:10px;vertical-align:top;background:#171e29;
        border-radius:10px;padding:10px 18px}
 canvas{background:#10151f;border-radius:8px;display:block;margin:0 auto}
 .stat{min-height:1.5em;color:#9fe8b0;font-size:0.95em}
 button{padding:4px 12px;margin:2px;background:#2a3550;color:#eee;border:0;
        border-radius:4px;cursor:pointer}
 button:hover{background:#3a4a70}
</style></head><body>
<h1>world：FrozenLake 與 CartPole 動畫（Lean + leanweb WebSocket）</h1>
<div class="panel"><h2>FrozenLake（打滑版）</h2>
 <canvas id="lakeC" width="320" height="320"></canvas>
 <div class="stat" id="lakeS">連線中…</div>
 <button onclick="ctl('lake','restart')">重新開始</button>
</div>
<div class="panel"><h2>CartPole（平衡策略）</h2>
 <canvas id="cartC" width="480" height="240"></canvas>
 <div class="stat" id="cartS">連線中…</div>
 <button onclick="ctl('cart','pause')">暫停／繼續</button>
 <button onclick="ctl('cart','slow')">慢</button>
 <button onclick="ctl('cart','fast')">快</button>
</div>
<script>
function connect(name, onFrame) {
  const ws = new WebSocket('ws://' + location.host + '/ws/' + name);
  ws.onmessage = e => { try { onFrame(JSON.parse(e.data)); } catch (err) {} };
  ws.onclose = () => { setTimeout(() => connect(name, onFrame), 1000); };
  return ws;
}
function ctl(game, cmd) {
  const s = sockets[game];
  if (s && s.readyState === 1) s.send(JSON.stringify({game: game, cmd: cmd}));
}
const sockets = {};

/* ── FrozenLake ── */
const lc = document.getElementById('lakeC').getContext('2d');
const tileColor = ['#2563eb', '#a8d3f0', '#7f1d1d', '#22c55e'];
let lakeGrid = null;
const onLakeFrame = f => {
  if (f.grid) lakeGrid = f.grid;
  if (!lakeGrid) return;
  const rows = lakeGrid.length, cols = lakeGrid[0].length;
  const cw = 320 / cols, ch = 320 / rows;
  lc.clearRect(0, 0, 320, 320);
  for (let i = 0; i < rows; i++) for (let j = 0; j < cols; j++) {
    lc.fillStyle = tileColor[lakeGrid[i][j]];
    lc.fillRect(j * cw + 2, i * ch + 2, cw - 4, ch - 4);
    lc.fillStyle = '#0f141a';
    lc.font = '18px sans-serif';
    lc.fillText(['S','F','H','G'][lakeGrid[i][j]], j * cw + cw / 2 - 5, i * ch + ch / 2 + 6);
  }
  lc.fillStyle = '#ffd23f';
  lc.beginPath();
  lc.arc(f.col * cw + cw / 2, f.row * ch + ch / 2, cw / 3.2, 0, 2 * Math.PI);
  lc.fill();
  lc.fillStyle = '#0f141a';
  lc.font = 'bold 16px sans-serif';
  lc.fillText('P', f.col * cw + cw / 2 - 6, f.row * ch + ch / 2 + 6);
  document.getElementById('lakeS').textContent =
    '步數 ' + f.steps + '　獎勵 ' + f.reward + (f.outcome ? '　→ ' + f.outcome : '');
};
sockets.lake = connect('lake', onLakeFrame);

/* ── CartPole ── */
const cc = document.getElementById('cartC').getContext('2d');
const onCartFrame = f => {
  cc.clearRect(0, 0, 480, 240);
  const ground = 190, px = 240 + f.x * 90;
  cc.strokeStyle = '#556'; cc.lineWidth = 2;
  cc.beginPath(); cc.moveTo(20, ground + 24); cc.lineTo(460, ground + 24); cc.stroke();
  cc.fillStyle = '#2563eb';
  cc.fillRect(px - 26, ground, 52, 24);
  const tipX = px + 70 * Math.sin(f.theta), tipY = ground - 70 * Math.cos(f.theta);
  cc.strokeStyle = '#e8e8e8'; cc.lineWidth = 6; cc.lineCap = 'round';
  cc.beginPath(); cc.moveTo(px, ground); cc.lineTo(tipX, tipY); cc.stroke();
  cc.fillStyle = '#ffd23f';
  cc.beginPath(); cc.arc(px, ground, 6, 0, 2 * Math.PI); cc.fill();
  document.getElementById('cartS').textContent =
    '步數 ' + f.steps + '　x = ' + f.x.toFixed(3) + '　θ = ' +
    (f.theta * 180 / Math.PI).toFixed(1) + '°' + (f.outcome ? '　→ ' + f.outcome : '');
};
sockets.cart = connect('cart', onCartFrame);
</script></body></html>"##

/-! ## JSON 訊框 -/

open World.FrozenLake (defaultGrid stepSlippery)
open World.CartPole (init step isDone policyBalance maxSteps)

def tileCode : FrozenLake.Tile → Nat
  | .start => 0 | .frozen => 1 | .hole => 2 | .goal => 3

def gridJson (g : FrozenLake.Grid) : Json := toJson (g.map (fun row => row.map tileCode))

def lakeFrame (g : FrozenLake.Grid) (s : FrozenLake.State) (steps : Nat) (reward : Float)
    (done : Bool) (outcome : String) : Json :=
  Json.mkObj [("game", toJson "lake"), ("grid", gridJson g),
              ("row", toJson s.row), ("col", toJson s.col),
              ("steps", toJson steps), ("reward", toJson reward),
              ("done", toJson done), ("outcome", toJson outcome)]

def cartFrame (s : CartPole.State) (steps : Nat) (done : Bool) (outcome : String) : Json :=
  Json.mkObj [("game", toJson "cart"), ("x", toJson s.x), ("xDot", toJson s.xDot),
              ("theta", toJson s.theta), ("thetaDot", toJson s.thetaDot),
              ("steps", toJson steps), ("done", toJson done),
              ("reward", toJson steps.toFloat), ("outcome", toJson outcome)]

/-! ## 客戶端指令 -/

structure Ctl where
  paused : Bool := false
  restart : Bool := false
  delayMs : Nat := 0   -- 0 表示用該遊戲的預設值

/-- 處理一則客戶端指令；格式錯誤時忽略。 -/
def applyCmd (game : String) (ctl : IO.Ref Ctl) (s : String) : IO Unit := do
  match Json.parse s with
  | .error _ => pure ()
  | .ok j =>
    let gOk := (j.getObjVal? "game").toOption == some (Json.str game)
    let cmd? := (j.getObjVal? "cmd").toOption >>= (fun v => (v.getStr?).toOption)
    if gOk then
      let c ← ctl.get
      match cmd? with
      | some "restart" => ctl.set { c with restart := true }
      | some "pause"   => ctl.set { c with paused := !c.paused }
      | some "slow"    => ctl.set { c with delayMs := 120 }
      | some "fast"    => ctl.set { c with delayMs := 12 }
      | _ => pure ()

/-- 接收迴圈：持續讀取客戶端指令（連線關閉時結束）。 -/
partial def recvCmds (ws : WSConn) (game : String) (ctl : IO.Ref Ctl) : IO Unit := do
  match ← ws.recv with
  | none => pure ()
  | some (.text s) => applyCmd game ctl s; recvCmds ws game ctl
  | some (.binary _) => recvCmds ws game ctl

/-! ## FrozenLake 傳送迴圈 -/

/-- 簡單策略：大多數時候朝目標（右／下）走，偶爾隨機（製造打滑風險）。 -/
def lakePolicy (s : FrozenLake.State) (k : Nat) : FrozenLake.Action :=
  if k % 10 < 7 then
    if s.row < 3 && s.col < 3 then (if k % 2 == 0 then .right else .down)
    else if s.col < 3 then .right
    else if s.row < 3 then .down
    else .up
  else match k % 4 with
    | 0 => .left | 1 => .down | 2 => .right | _ => .up

/-- 傳送一幀；客戶端已斷線（佇列滿／關閉）時拋出例外。 -/
def sendLake (ws : WSConn) (f : Json) : IO Unit := ws.sendText (Json.compress f)

/-- FrozenLake 動畫主迴圈：一回合接一回合，直到連線結束（`sendLake` 拋出例外）。 -/
partial def lakeLoop (ws : WSConn) (ctl : IO.Ref Ctl) : IO Unit := do
  let g := defaultGrid
  let mut s : FrozenLake.State := ⟨0, 0⟩
  let mut steps := 0
  let mut outcome := ""
  sendLake ws (lakeFrame g s 0 0 false "")
  while true do
    let c ← ctl.get
    if c.restart then
      ctl.set { c with restart := false }
      break
    if c.paused then
      IO.sleep (120 : UInt32)
      continue
    let k1 ← IO.rand 0 9
    let k2 ← IO.rand 0 2
    let r := stepSlippery g s (lakePolicy s k1) k2
    s := r.state
    steps := steps + 1
    if r.done then
      outcome := if r.reward > 0 then "成功到達目標！" else "掉進洞了"
      sendLake ws (lakeFrame g s steps r.reward true outcome)
      break
    sendLake ws (lakeFrame g s steps r.reward false "")
    IO.sleep ((if c.delayMs == 0 then 250 else c.delayMs).toUInt32)
  -- 讓觀眾看清結果再重開（按「重新開始」時 outcome 為空，直接重來）
  if outcome != "" then
    IO.sleep (1500 : UInt32)
  lakeLoop ws ctl

/-! ## CartPole 傳送迴圈 -/

def sendCart (ws : WSConn) (f : Json) : IO Unit := ws.sendText (Json.compress f)

/-- CartPole 動畫主迴圈：以平衡策略一回合接一回合，直到連線結束。 -/
partial def cartLoop (ws : WSConn) (ctl : IO.Ref Ctl) : IO Unit := do
  let mut s := init
  let mut steps := 0
  let mut outcome := ""
  sendCart ws (cartFrame s 0 false "")
  while true do
    let c ← ctl.get
    if c.restart then
      ctl.set { c with restart := false }
      break
    if c.paused then
      IO.sleep (120 : UInt32)
      continue
    s := step s (policyBalance s)
    steps := steps + 1
    if isDone s steps then
      outcome := if steps >= maxSteps then "撐滿 500 步！" else "倒了／出軌"
    sendCart ws (cartFrame s steps (isDone s steps) outcome)
    if outcome != "" then break
    IO.sleep ((if c.delayMs == 0 then 30 else c.delayMs).toUInt32)
  IO.sleep (1500 : UInt32)
  cartLoop ws ctl

/-! ## WebSocket 端點與應用 -/

/-- 共用的 ws 端點：啟動接收指令的 fiber，再跑該遊戲的傳送迴圈。 -/
def wsGame (game : String) (loop : WSConn → IO.Ref Ctl → IO Unit) : WSHandler := fun _ ws => do
  let ctl : IO.Ref Ctl ← IO.mkRef { }
  let _ ← IO.asTask (recvCmds ws game ctl)
  try
    loop ws ctl
  catch _ =>
    pure ()   -- 客戶端斷線（outbox 關閉或滿），結束動畫

def app : App :=
  App.empty
  |>.get "/" (fun _ => pure (Response.html indexHtml))
  |>.ws "/ws/lake" (wsGame "lake" lakeLoop)
  |>.ws "/ws/cart" (wsGame "cart" cartLoop)

/-- 用法：`lake exe animate [埠號]`，預設 8765。 -/
def main (args : List String) : IO Unit := do
  let port := ((args.headD "8765").toNat!).toUInt16
  IO.println s!"world 動畫：開啟 http://127.0.0.1:{port}/"
  app.run port

end World.Animate
