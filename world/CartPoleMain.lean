import World.WebAnim

/-! # CartPole 執行檔

用法：`lake exe cartpole [render_mode] [參數]`

- `ansi`（預設）：終端機文字動畫；第二個參數是回合數（預設 3）。
- `human`：瀏覽器動畫（leanweb WebSocket）；第二個參數是埠號（預設 8766）。
- `none`：不渲染，印每回合摘要；第二個參數是回合數（預設 3）。 -/

open World.WebAnim

def cartButtons : String :=
  r##"<button onclick="ctl('pause')">暫停／繼續</button>
 <button onclick="ctl('slow')">慢</button>
 <button onclick="ctl('fast')">快</button>"##

def cartDrawJs : String := r##"const cc = document.getElementById('c').getContext('2d');
const onFrame = f => {
  cc.clearRect(0, 0, cc.canvas.width, cc.canvas.height);
  const ground = cc.canvas.height - 50, px = cc.canvas.width / 2 + f.x * 90;
  cc.strokeStyle = '#556'; cc.lineWidth = 2;
  cc.beginPath(); cc.moveTo(20, ground + 24); cc.lineTo(cc.canvas.width - 20, ground + 24); cc.stroke();
  cc.fillStyle = '#2563eb';
  cc.fillRect(px - 26, ground, 52, 24);
  const tipX = px + 70 * Math.sin(f.theta), tipY = ground - 70 * Math.cos(f.theta);
  cc.strokeStyle = '#e8e8e8'; cc.lineWidth = 6; cc.lineCap = 'round';
  cc.beginPath(); cc.moveTo(px, ground); cc.lineTo(tipX, tipY); cc.stroke();
  cc.fillStyle = '#ffd23f';
  cc.beginPath(); cc.arc(px, ground, 6, 0, 2 * Math.PI); cc.fill();
  document.getElementById('stat').textContent =
    '步數 ' + f.steps + '　x = ' + f.x.toFixed(3) + '　θ = ' +
    (f.theta * 180 / Math.PI).toFixed(1) + '°' + (f.outcome ? '　→ ' + f.outcome : '');
};"##

def usage : String :=
  "用法：lake exe cartpole [render_mode] [參數]\n" ++
  "  ansi（預設）：終端機文字動畫；第二參數＝回合數（預設 3）\n" ++
  "  human：瀏覽器動畫；第二參數＝埠號（預設 8766）\n" ++
  "  none：不渲染，印每回合摘要；第二參數＝回合數（預設 3）"

def main (args : List String) : IO Unit := do
  let mode := args.headD "ansi"
  let arg2 := args.getD 1 ""
  match mode with
  | "human" =>
    let port := if arg2.isEmpty then 8766 else arg2.toNat!
    serveAnimation "CartPole-v1" "CartPole（平衡策略）" 480 240 cartButtons cartDrawJs port
  | "ansi" | "none" =>
    let episodes := if arg2.isEmpty then 3 else arg2.toNat!
    let env ← World.make "CartPole-v1" (renderMode := mode)
    runTextEpisodes env episodes
  | _ => IO.println usage
