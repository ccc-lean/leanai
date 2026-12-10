import IRNN.AlphaZero

/-! # 重力四子棋（Connect 4，7 欄 × 6 列）

- 棋盤：`cells[col*6 + row]`，row 0 為最底列；0 空、1 先手、2 後手。
- 動作：選一欄（0..6）落子，棋子落到該欄最低的空格。
- 特徵（對下棋者的視角）：兩個 7×6 通道，第 0 通道為下棋者的棋子，第 1 通道為對手的棋子。
- 對稱：左右鏡射（欄 c ↔ 6−c，策略亦鏡射）。 -/

namespace IRNN.Connect4

def cols : Nat := 7
def rows : Nat := 6
def cellCount : Nat := 42

structure State where
  cells : Array Nat
  /-- 輪到下棋的一方：1 或 2。 -/
  mover : Nat
  moves : Nat
  /-- 獲勝的顏色（0 表示尚無）。 -/
  winner : Nat
  deriving Inhabited

def empty : State :=
  { cells := Array.replicate cellCount 0, mover := 1, moves := 0, winner := 0 }

def cellAt (s : State) (col row : Nat) : Nat := s.cells[col * rows + row]!

/-- 欄中第一個空格的列號（欄滿則 none）。 -/
def dropRow (s : State) (col : Nat) : Option Nat :=
  (List.range rows).find? fun r => cellAt s col r == 0

def legalMoves (s : State) : Array Nat :=
  (Array.range cols).filter fun c => (dropRow s c).isSome

/-- 從 (col,row) 沿方向 (dc,dr) 連續數同色棋子的個數（不含起點）。 -/
def runLen (s : State) (col row : Nat) (dc dr : Int) (colour : Nat) : Nat := Id.run do
  let mut n := 0
  let mut c : Int := col
  let mut r : Int := row
  for _ in [0:3] do
    c := c + dc
    r := r + dr
    if 0 ≤ c && c < cols && 0 ≤ r && r < rows && cellAt s c.toNat r.toNat == colour then
      n := n + 1
    else
      break
  return n

/-- (col,row) 的棋子是否使 colour 連成四子。 -/
def makesFour (s : State) (col row colour : Nat) : Bool :=
  [((1 : Int), (0 : Int)), (0, 1), (1, 1), (1, -1)].any fun (dc, dr) =>
    1 + runLen s col row dc dr colour + runLen s col row (-dc) (-dr) colour ≥ 4

/-- 落子（呼叫端須確認合法）。 -/
def play (s : State) (col : Nat) : State :=
  match dropRow s col with
  | none => s
  | some row =>
    let idx := col * rows + row
    let cells := s.cells.set! idx s.mover
    let s' : State := { s with cells := cells }
    let won := makesFour s' col row s.mover
    { cells := cells, mover := 3 - s.mover, moves := s.moves + 1,
      winner := if won then s.mover else 0 }

/-- 終局值（對輪到下棋者）：對手剛連成四子為 -1，和局為 0，未結束為 none。 -/
def terminal (s : State) : Option Float :=
  if s.winner != 0 then some (-1.0)
  else if s.moves == cellCount then some 0.0
  else none

/-- 特徵（格子優先）：索引 `(col·6 + row)·2 + ch`；通道 0 = 下棋者的棋子，通道 1 = 對手的棋子。
    與 CNN 的 `[B·42, 2]` 版面一致。 -/
def encode (s : State) : Array Float := Id.run do
  let mut x := Array.replicate (2 * cellCount) 0.0
  for col in [0:cols] do
    for row in [0:rows] do
      let c := cellAt s col row
      let cell := col * rows + row
      if c == s.mover then
        x := x.set! (cell * 2) 1.0
      else if c != 0 then
        x := x.set! (cell * 2 + 1) 1.0
  return x

/-- 左右鏡射：欄 c ↔ 6−c（特徵的兩個通道一起移動）。 -/
def mirrorFeatures (x : Array Float) : Array Float := Id.run do
  let mut y := x
  for col in [0:cols] do
    for row in [0:rows] do
      for ch in [0:2] do
        y := y.set! ((col * rows + row) * 2 + ch)
          x[((cols - 1 - col) * rows + row) * 2 + ch]!
  return y

def augment (x : Array Float) (pi : Array Float) : List (Array Float × Array Float) :=
  [(x, pi), (mirrorFeatures x, pi.reverse)]

/-- 以文字顯示棋盤（由上往下，`X` 為先手、`O` 為後手）。 -/
def render (s : State) : String := Id.run do
  let mut out := ""
  for k in [0:rows] do
    let row := rows - 1 - k
    let line := (List.range cols).map fun col =>
      match cellAt s col row with
      | 1 => "X"
      | 2 => "O"
      | _ => "."
    out := out ++ "| " ++ " ".intercalate line ++ " |\n"
  out := out ++ "  " ++ " ".intercalate ((List.range cols).map toString)
  return out

instance : AZ.Game State where
  numActions := cols
  inputSize := 2 * cellCount
  initial := empty
  legal := legalMoves
  play := play
  terminal := terminal
  encode := encode
  augment := augment

end IRNN.Connect4
