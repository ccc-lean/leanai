import World.WebAnim

/-! # FrozenLake 執行檔

用法：`lake exe frozenlake [render_mode] [參數]`

- `ansi`（預設）：終端機文字動畫；第二個參數是回合數（預設 3）。
- `human`：瀏覽器動畫（leanweb WebSocket）；第二個參數是埠號（預設 8765）。
- `none`：不渲染，印每回合摘要；第二個參數是回合數（預設 3）。 -/

open World.WebAnim

def lakeButtons : String := r##"<button onclick="ctl('restart')">重新開始</button>"##

def lakeDrawJs : String := r##"const lc = document.getElementById('c').getContext('2d');
const tileColor = ['#2563eb', '#a8d3f0', '#7f1d1d', '#22c55e'];
let lakeGrid = null;
const onFrame = f => {
  if (f.grid) lakeGrid = f.grid;
  if (!lakeGrid) return;
  const rows = lakeGrid.length, cols = lakeGrid[0].length;
  const cw = lc.canvas.width / cols, ch = lc.canvas.height / rows;
  lc.clearRect(0, 0, lc.canvas.width, lc.canvas.height);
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
  document.getElementById('stat').textContent =
    '步數 ' + f.steps + '　獎勵 ' + f.reward + (f.outcome ? '　→ ' + f.outcome : '');
};"##

def usage : String :=
  "用法：lake exe frozenlake [render_mode] [參數]\n" ++
  "  ansi（預設）：終端機文字動畫；第二參數＝回合數（預設 3）\n" ++
  "  human：瀏覽器動畫；第二參數＝埠號（預設 8765）\n" ++
  "  none：不渲染，印每回合摘要；第二參數＝回合數（預設 3）"

def main (args : List String) : IO Unit := do
  let mode := args.headD "ansi"
  let arg2 := args.getD 1 ""
  match mode with
  | "human" =>
    let port := if arg2.isEmpty then 8765 else arg2.toNat!
    serveAnimation "FrozenLake-v1" "FrozenLake（打滑版）" 320 320 lakeButtons lakeDrawJs port
  | "ansi" | "none" =>
    let episodes := if arg2.isEmpty then 3 else arg2.toNat!
    let env ← World.make "FrozenLake-v1" (renderMode := mode)
    runTextEpisodes env episodes
  | _ => IO.println usage
