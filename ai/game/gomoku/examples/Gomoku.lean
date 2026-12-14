-- Gomoku.lean
import Cli
-- 執行: lake exe gomoku p c
-- 參數: 第一個為黑 X, 第二個為白 O;  p = 人, c = 電腦
--   p c : 人(黑) 對 電腦(白)
--   c c : 電腦 對 電腦
--   p p : 人 對 人

def N : Nat := 16
abbrev Board := Array Nat        -- 0 空, 1 黑 X, 2 白 O

def emptyBoard : Board := Array.replicate (N * N) 0
def idx (r c : Nat) : Nat := r * N + c
def get (b : Board) (r c : Nat) : Nat := b.getD (idx r c) 0
def inside (r c : Int) : Bool :=
  r >= 0 && c >= 0 && r < (N : Int) && c < (N : Int)

def dirs : List (Int × Int) := [(0, 1), (1, 0), (1, 1), (1, -1)]

def infinity : Int := 1000000000000
def winScore : Int := 1000000000
def searchDepth : Nat := 2       -- 搜尋層數(含自己這一步), 3 較強但較慢
def topK : Nat := 12             -- 每個內部節點只展開分數最高的前 K 個候選點

-- ============ 評估函數 ============

-- 一個 5 格窗口中, 己方 mine 子、對方 opp 子時的分數
def windowVal (mine opp : Nat) : Int :=
  if mine > 0 && opp > 0 then 0
  else match mine with
    | 5 => 1000000
    | 4 => 10000
    | 3 => 1000
    | 2 => 100
    | 1 => 10
    | _ => 0

def windowScore (side : Nat) (b : Board) (r c dr dc : Int) : Int := Id.run do
  let mut mine := 0
  let mut opp := 0
  for k in [0:5] do
    let rr := r + dr * (k : Int)
    let cc := c + dc * (k : Int)
    if !inside rr cc then return 0
    let v := get b rr.toNat cc.toNat
    if v == side then mine := mine + 1
    else if v != 0 then opp := opp + 1
  return windowVal mine opp - windowVal opp mine

-- 從 side 的角度評估整個棋盤
def evalFor (side : Nat) (b : Board) : Int := Id.run do
  let mut s : Int := 0
  for r in [0:N] do
    for c in [0:N] do
      for d in dirs do
        s := s + windowScore side b (r : Int) (c : Int) d.1 d.2
  return s

-- ============ 勝負判定 ============

-- 從 (r, c) 沿某方向連續有幾顆 side 的棋 (不含起點)
def countDir (b : Board) (side : Nat) (r c dr dc : Int) : Nat := Id.run do
  let mut n := 0
  for k in [1:N] do
    let rr := r + dr * (k : Int)
    let cc := c + dc * (k : Int)
    if inside rr cc && get b rr.toNat cc.toNat == side then
      n := n + 1
    else
      break
  return n

-- 剛在 m 下了 side 的棋, 是否連成五子
def isWin (b : Board) (m side : Nat) : Bool :=
  let r : Int := (m / N : Nat)
  let c : Int := (m % N : Nat)
  dirs.any fun d =>
    1 + countDir b side r c d.1 d.2 + countDir b side r c (-d.1) (-d.2) ≥ 5

-- ============ 候選落點 ============

-- 只考慮已有棋子附近 2 格內的空位; 空棋盤則走中心
-- 做法: 從每顆棋子向外標記 5x5 範圍
def candidates (b : Board) : List Nat := Id.run do
  let mut mark : Array Bool := Array.replicate (N * N) false
  for i in [0:N * N] do
    if b.getD i 0 != 0 then
      let r : Int := (i / N : Nat)
      let c : Int := (i % N : Nat)
      for dr in [0:5] do
        for dc in [0:5] do
          let rr := r + (dr : Int) - 2
          let cc := c + (dc : Int) - 2
          if inside rr cc then
            mark := mark.set! (rr.toNat * N + cc.toNat) true
  let mut res : List Nat := []
  for i in [0:N * N] do
    if mark.getD i false && b.getD i 0 == 0 then
      res := i :: res
  if res.isEmpty then return [idx 8 8]
  return res.reverse

-- ============ 移動排序 (僅用於提高剪枝效率) ============

-- 連線長度對應的啟發式分數 (只影響搜尋順序, 不影響勝負判定)
def lineVal (n : Nat) : Int :=
  match n with
  | 0 => 0
  | 1 => 1
  | 2 => 10
  | 3 => 100
  | 4 => 1000
  | _ => 100000

-- 落點分數: 在 m 下己方棋 (進攻) 與下對手棋 (防守) 時, 4 個方向的連線長度分數總和
def moveHeuristic (side : Nat) (b : Board) (m : Nat) : Int := Id.run do
  let r : Int := (m / N : Nat)
  let c : Int := (m % N : Nat)
  let mut s : Int := 0
  for d in dirs do
    let atk := 1 + countDir b side r c d.1 d.2 + countDir b side r c (-d.1) (-d.2)
    let dfn := 1 + countDir b (3 - side) r c d.1 d.2 + countDir b (3 - side) r c (-d.1) (-d.2)
    s := s + lineVal atk + lineVal dfn
  return s

-- 依落點分數由高到低排序, 並只保留前 k 個候選點
def orderedCandidates (side : Nat) (b : Board) (k : Nat) : List Nat :=
  let scored := (candidates b).map fun m => (moveHeuristic side b m, m)
  let sorted := scored.mergeSort fun x y => x.1 ≥ y.1
  (sorted.map (·.2)).take k

-- ============ Minimax + Alpha-Beta (negamax 形式) ============

mutual
  -- 處理子節點列表, 維護 alpha (a) 與目前最佳值 (best)
  partial def negaLoop (side depth : Nat) (b : Board) (beta : Int) (a best : Int) :
      List Nat → Int
    | [] => best
    | m :: ms =>
      let b' := b.set! m side
      let v : Int :=
        if isWin b' m side then winScore
        else - negamax (3 - side) (depth - 1) b' (-beta) (-a)
      let best' := max best v
      let a' := max a best'
      if a' >= beta then best'          -- Beta 剪枝
      else negaLoop side depth b beta a' best' ms

  partial def negamax (side depth : Nat) (b : Board) (alpha beta : Int) : Int :=
    if depth == 0 then evalFor side b
    else
      let ms := orderedCandidates side b topK
      if ms.isEmpty then 0
      else negaLoop side depth b beta alpha (-infinity) ms
end

-- 根節點: 選出最佳落點
partial def rootLoop (side : Nat) (b : Board) : List Nat → Int → Nat → Nat
  | [], _, bm => bm
  | m :: ms, a, bm =>
    let b' := b.set! m side
    let v : Int :=
      if isWin b' m side then winScore
      else - negamax (3 - side) (searchDepth - 1) b' (-infinity) (-a)
    if v > a then rootLoop side b ms v m
    else rootLoop side b ms a bm

partial def bestMove (side : Nat) (b : Board) : Nat :=
  let ms := orderedCandidates side b (N * N)
  rootLoop side b ms (-infinity) (ms.headD (idx 8 8))

-- ============ 輸入 / 輸出 ============

-- 座標標示: 0-9 後接 A-F
def label (v : Nat) : Char :=
  if v < 10 then Char.ofNat (48 + v) else Char.ofNat (55 + v)

-- 解析單一座標: 數字 0-9 或字母 A-F (不分大小寫), 也接受十進位數字如 "12"
def parseCoord (s : String) : Option Nat :=
  let u := s.toUpper
  match u.toList with
  | [ch] =>
    if ch.isDigit then some (ch.toNat - 48)
    else if 'A' ≤ ch && ch ≤ 'F' then some (ch.toNat - 55)
    else none
  | _ => u.toNat?

def showCell (v : Nat) : String :=
  match v with
  | 1 => "X"
  | 2 => "O"
  | _ => "."

def printBoard (b : Board) : IO Unit := do
  IO.print "   "
  for c in [0:N] do
    IO.print s!"{label c} "
  IO.println ""
  for r in [0:N] do
    IO.print s!"{label r}  "
    for c in [0:N] do
      IO.print s!"{showCell (get b r c)} "
    IO.println ""

def parseRC (s : String) : Option (Nat × Nat) :=
  match s.splitOn " " |>.filter (· != "") with
  | [a, b] => do
    let r ← parseCoord a
    let c ← parseCoord b
    pure (r, c)
  | _ => none

partial def readHumanMove (b : Board) : IO Nat := do
  IO.print "請輸入落子 row col (0-9, A-F, 例如 7 7 或 8 F): "
  let line ← (← IO.getStdin).getLine
  if line.isEmpty then IO.Process.exit 0      -- EOF
  match parseRC line.trimAscii.toString with
  | some (r, c) =>
    if r < N && c < N && get b r c == 0 then pure (idx r c)
    else do
      IO.println "無效的落子, 請重新輸入"
      readHumanMove b
  | none => do
    IO.println "格式錯誤, 請重新輸入"
    readHumanMove b

def computerMove (side : Nat) (b : Board) : IO Nat := do
  let m := bestMove side b
  IO.println s!"電腦 ({showCell side}) 落子: {label (m / N)} {label (m % N)}"
  pure m

partial def play (b : Board) (side cnt : Nat) (isHuman : Nat → Bool) : IO Unit := do
  printBoard b
  if cnt == N * N then
    IO.println "平手!"
  else
    let m ← if isHuman side then readHumanMove b
            else computerMove side b
    let b' := b.set! m side
    if isWin b' m side then
      printBoard b'
      IO.println s!"{showCell side} 獲勝!"
    else
      play b' (3 - side) (cnt + 1) isHuman

def parseKind (s : String) : Option Bool :=
  match s with
  | "p" => some true      -- 人
  | "c" => some false     -- 電腦
  | _ => none

def spec : Cli.Command where
  name := "gomoku"
  help := "五子棋對弈（16×16）：p = 人，c = 電腦"
  version := some "1.9.0"
  positionals := [
    { name := "black", type := .enum ["p", "c"],
      help := "黑 X：p 人 / c 電腦" },
    { name := "white", type := .enum ["p", "c"],
      help := "白 O：p 人 / c 電腦" }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let a := p.getPositional "black"
    let b := p.getPositional "white"
    match parseKind a, parseKind b with
    | some h1, some h2 =>
      IO.println s!"模式: 黑(X)={a}, 白(O)={b}"
      play emptyBoard 1 0 (fun s => if s == 1 then h1 else h2)
      return 0
    | _, _ =>
      IO.eprint (Cli.helpText spec ["gomoku"])
      return 2
