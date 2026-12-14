import Game.Core
import Game.Input
import Web
import Lean.Data.Json

/-! # Game.Canvas：渲染協定與前端（roadmap9 #2）

下行（伺服器 → 瀏覽器）的渲染幀：`Frame`（`Shape` 列表 + 結束資訊）編碼為 JSON，
由內嵌的 `clientJs`（純 JS、零建置）在 canvas 上繪製。頁面模板沿用
`World.WebAnim` 的 `@@…@@` 替換風格，但由 `Frame` 欄位參數化。

座標約定：一律用遊戲邏輯座標（像素，原點左上、y 向下）；縮放由遊戲端算好。
-/

namespace Game
open Lean

/-! 注意：不 `open Web`——`Web.Frame`（WebSocket 訊框）與 `Game.Frame` 撞名，
    Web 的型別以限定名引用。 -/

/-! ## Shape 的 JSON 編碼 -/

/-- 緊湊陣列編碼：`["rect",x,y,w,h,color]` 等（見 `clientJs` 的 `drawShape`）。 -/
def Shape.encode : Shape → Json
  | .rect x y w h c => .arr #["rect", x, y, w, h, c]
  | .circle x y r c => .arr #["circle", x, y, r, c]
  | .line x1 y1 x2 y2 c => .arr #["line", x1, y1, x2, y2, c]
  | .text x y s c => .arr #["text", x, y, s, c]
  | .grid cols rows cell c => .arr #["grid", cols, rows, cell, c]
  | .sprite id x y => .arr #["sprite", id, x, y]

/-! ## Frame -/

/-- 一幀畫面：畫布尺寸、狀態列文字、形狀列表、結束資訊（覆蓋層）。 -/
structure Frame where
  w : Nat
  h : Nat
  stat : String := ""
  shapes : List Shape := []
  over? : Option GameOver := none

namespace Frame

def encode (f : Frame) : Json :=
  Json.mkObj [
    ("t", "frame"),
    ("w", f.w), ("h", f.h),
    ("stat", f.stat),
    ("shapes", .arr (f.shapes.map Shape.encode).toArray),
    ("over", match f.over? with
      | none => .null
      | some o => .mkObj [("winner", match o.winner with
          | none => .null
          | some p => p),
        ("message", o.message)])]

end Frame

/-- 把一幀送上 WebSocket。 -/
def Frame.send (ws : Web.WSConn) (f : Frame) : IO Unit :=
  ws.sendText (Json.compress f.encode)

/-! ## 頁面與前端 JS -/

/-- 單面板頁面模板：`@@HEADING@@`、`@@W@@`、`@@H@@` 會被 `pageHtml` 替換。 -/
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
 <button onclick="ctl('restart')">重新開始</button>
 <button onclick="ctl('pause')">暫停／繼續</button>
 <button onclick="ctl('slow')">慢</button>
 <button onclick="ctl('fast')">快</button>
</div>
<script src="/game.js"></script>
</body></html>"##

/-- 以標題與畫布尺寸產生頁面。 -/
def pageHtml (heading : String) (w h : Nat) : String :=
  pageTemplate
    |>.replace "@@HEADING@@" heading
    |>.replace "@@W@@" (toString w)
    |>.replace "@@H@@" (toString h)

/-- 前端：WebSocket 收幀 → canvas 繪製；鍵盤/點擊/按鈕 → JSON 上行；
    斷線 1 秒後整頁重連。 -/
def clientJs : String := r##"const cv = document.getElementById('c');
const ctx = cv.getContext('2d');
let ws = new WebSocket('ws://' + location.host + '/ws');
let seq = 0;
function send(o){ o.seq = seq++; if (ws.readyState === 1) ws.send(JSON.stringify(o)); }
ws.onmessage = e => { try { const m = JSON.parse(e.data); if (m.t === 'frame') draw(m); } catch (err) {} };
ws.onclose = () => setTimeout(() => location.reload(), 1000);
function draw(m){
  ctx.clearRect(0, 0, cv.width, cv.height);
  for (const s of (m.shapes || [])) drawShape(s);
  document.getElementById('stat').textContent = m.stat || '';
  if (m.over) overlay(m.over); 
}
function drawShape(s){
  const k = s[0];
  if (k === 'rect'){ ctx.fillStyle = s[5]; ctx.fillRect(s[1], s[2], s[3], s[4]); }
  else if (k === 'circle'){ ctx.fillStyle = s[4]; ctx.beginPath();
    ctx.arc(s[1], s[2], s[3], 0, Math.PI * 2); ctx.fill(); }
  else if (k === 'line'){ ctx.strokeStyle = s[5]; ctx.beginPath();
    ctx.moveTo(s[1], s[2]); ctx.lineTo(s[3], s[4]); ctx.stroke(); }
  else if (k === 'text'){ ctx.fillStyle = s[4]; ctx.font = '16px sans-serif';
    ctx.fillText(s[3], s[1], s[2]); }
  else if (k === 'grid'){ ctx.strokeStyle = s[4]; ctx.beginPath();
    for (let i = 0; i <= s[1]; i++){ ctx.moveTo(i * s[3], 0); ctx.lineTo(i * s[3], s[2] * s[3]); }
    for (let j = 0; j <= s[2]; j++){ ctx.moveTo(0, j * s[3]); ctx.lineTo(s[1] * s[3], j * s[3]); }
    ctx.stroke(); }
  else if (k === 'sprite'){ ctx.fillStyle = '#ffd866'; ctx.fillRect(s[2], s[3], 16, 16); }
}
function overlay(o){
  ctx.fillStyle = 'rgba(0,0,0,0.55)'; ctx.fillRect(0, 0, cv.width, cv.height);
  ctx.fillStyle = '#fff'; ctx.font = '20px sans-serif'; ctx.textAlign = 'center';
  ctx.fillText(o.message || 'Game Over', cv.width / 2, cv.height / 2);
  ctx.font = '13px sans-serif';
  ctx.fillText('按「重新開始」再來一局', cv.width / 2, cv.height / 2 + 28);
}
document.addEventListener('keydown', e => {
  send({ t: 'input', kind: 'key', key: e.key });
  if (['ArrowUp','ArrowDown','ArrowLeft','ArrowRight',' '].includes(e.key)) e.preventDefault();
});
cv.addEventListener('click', e => {
  const r = cv.getBoundingClientRect();
  send({ t: 'input', kind: 'click', x: Math.floor(e.clientX - r.left), y: Math.floor(e.clientY - r.top) });
});
function ctl(c){ send({ t: 'cmd', cmd: c }); }"##

end Game
