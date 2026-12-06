namespace World.FrozenLake

/-- 地圖上的格子。 -/
inductive Tile where
  | start   -- 起點 S
  | frozen  -- 安全冰面 F
  | hole    -- 洞 H（掉入即失敗）
  | goal    -- 目標 G
deriving Repr, DecidableEq, Inhabited

/-- 動作：左、下、右、上。 -/
inductive Action where
  | left | down | right | up
deriving Repr, DecidableEq, Inhabited

def actionString : Action → String
  | .left => "左" | .down => "下" | .right => "右" | .up => "上"

instance : ToString Action := ⟨actionString⟩

/-- 地圖：二維格子陣列。 -/
abbrev Grid := Array (Array Tile)

/-- gym FrozenLake-v1 的預設 4x4 地圖。 -/
def defaultGrid : Grid :=
  #[ #[.start,  .frozen, .frozen, .frozen],
     #[.frozen, .hole,   .frozen, .hole],
     #[.frozen, .frozen, .frozen, .hole],
     #[.hole,   .frozen, .frozen, .goal] ]

/-- 代理人所在位置（列、行）。 -/
structure State where
  row : Nat
  col : Nat
deriving Repr, DecidableEq, Inhabited

instance : ToString State := ⟨fun s => s!"(列 {s.row}, 行 {s.col})"⟩

/-- 單步轉移的結果。 -/
structure StepResult where
  state : State
  reward : Float
  done : Bool
deriving Repr, Inhabited

/-- 地圖列數。 -/
def rows (g : Grid) : Nat := g.size

/-- 地圖行數（各行寬度可能不同，取最大值）。 -/
def cols (g : Grid) : Nat := g.foldl (fun m r => max m r.size) 0

/-- 取得某位置的格子。 -/
def tileAt (g : Grid) (s : State) : Option Tile := do
  let row ← g[s.row]?
  row[s.col]?

/-- 依動作移動；超出邊界時吸附在牆邊。 -/
def move (g : Grid) (s : State) (a : Action) : State :=
  let (dr, dc) : Int × Int :=
    match a with
    | .left  => (0, -1)
    | .down  => (1, 0)
    | .right => (0, 1)
    | .up    => (-1, 0)
  let clamp (v : Int) (hi : Nat) := (max 0 (min v ((hi : Int) - 1))).toNat
  { s with row := clamp ((s.row : Int) + dr) g.size,
           col := clamp ((s.col : Int) + dc) (cols g) }

/-- 單步轉移（不打滑版本）：走到 goal 得 1.0 分並結束、掉進 hole 結束但 0 分，其他情況 0 分續走。 -/
def step (g : Grid) (s : State) (a : Action) : StepResult :=
  let s' := move g s a
  match tileAt g s' with
  | some .goal => { state := s', reward := 1.0, done := true }
  | some .hole => { state := s', reward := 0.0, done := true }
  | _          => { state := s', reward := 0.0, done := false }

/-- 順時針轉 90 度。 -/
def cw : Action → Action
  | .left => .down | .down => .right | .right => .up | .up => .left

/-- 逆時針轉 90 度。 -/
def ccw : Action → Action
  | .left => .up | .up => .right | .right => .down | .down => .left

/-- 打滑方向：k % 3 = 0 走原方向、1 順時針、2 逆時針（各 1/3 機率，k 由外部亂數傳入）。 -/
def slip (a : Action) (k : Nat) : Action :=
  match k % 3 with
  | 0 => a
  | 1 => cw a
  | _ => ccw a

/-- 單步轉移（打滑版本），k 為外部傳入的亂數（0..2）。 -/
def stepSlippery (g : Grid) (s : State) (a : Action) (k : Nat) : StepResult :=
  step g s (slip a k)

def tileChar : Tile → String
  | .start => "S" | .frozen => "F" | .hole => "H" | .goal => "G"

/-- 文字渲染：代理人位置以 P 顯示。 -/
def render (g : Grid) (s : State) : String :=
  Id.run do
    let mut lines : Array String := #[]
    for i in [0:g.size] do
      let mut cells : Array String := #[]
      for j in [0:g[i]!.size] do
        let c := if i == s.row && j == s.col then "P" else tileChar g[i]![j]!
        cells := cells.push c
      lines := lines.push (String.intercalate " " cells.toList)
    return String.intercalate "\n" lines.toList

/-! ## 瀏覽器動畫的前端資產（`render_mode = "human"`）

供 `World.WebAnim.serveAnimation` 使用的頁面片段：按鈕與 canvas 繪圖 JS。
`onFrame(f)` 接收 `World.Env` 送出的 JSON 狀態幀（`grid`、`row`、`col`、`steps`、`outcome`…）。 -/

/-- 控制按鈕：重新開始（送 `{"cmd": "restart"}` 給伺服器）。 -/
def buttons : String :=
  r##"<button onclick="ctl('restart')">重新開始</button>"##

/-- canvas 繪圖：4x4 彩色格子（S 藍、F 淺藍、H 暗紅、G 綠）與黃色代理人。 -/
def drawJs : String := r##"const lc = document.getElementById('c').getContext('2d');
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

end World.FrozenLake
