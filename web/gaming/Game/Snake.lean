import Game.Core
import Game.Input

/-! # Game.Snake：貪食蛇的規則引擎（roadmap9 #3）

`Game` 型別類的一個完整 instance：`step` 純函式、seeded RNG 由狀態攜帶
（可重放）、渲染是 `Shape` 列表。伺服器權威：方向鍵是輸入、
合法手（反向）被忽略、撞牆撞自己即結束。
瀏覽器版見 `web/gaming/examples/Snake.lean`（`lake exe snakedemo`）。
-/

open Game

/-! ## 型別 -/

/-- 格子座標。 -/
structure Pos where
  x : Nat
  y : Nat
  deriving BEq, DecidableEq, Repr

/-- 移動方向。 -/
inductive Dir where
  | up | down | left | right
  deriving BEq, DecidableEq, Repr

/-- Snake 狀態：蛇身（頭在前）、當前方向、食物、seeded RNG、分數、存活。 -/
structure SnakeState where
  snake : List Pos
  dir : Dir
  food : Pos
  rng : Rng
  score : Nat
  alive : Bool

structure SnakeGame where

/-! ## 常數 -/

def cols : Nat := 24
def rows : Nat := 24
def cell : Nat := 20

/-! ## 純函式規則 -/

/-- 是否為反向（蛇不能 180 度回頭）。 -/
def Dir.opposite (a b : Dir) : Bool :=
  match a, b with
  | .up, .down | .down, .up | .left, .right | .right, .left => true
  | _, _ => false

def Dir.delta (d : Dir) : Int × Int :=
  match d with
  | .up => (0, -1)
  | .down => (0, 1)
  | .left => (-1, 0)
  | .right => (1, 0)

/-- 盤面所有格子。 -/
def allCells : List Pos :=
  (List.range cols).flatMap fun x => (List.range rows).map fun y => { x := x, y := y }

/-- 從空格中隨機選一個放食物。 -/
def spawnFood (snake : List Pos) (r : Rng) : Pos × Rng :=
  let free := allCells.filter fun p => !snake.any fun q => q == p
  let (i, r') := r.below (max free.length 1)
  (free.getD i { x := 0, y := 0 }, r')

instance snakeGame : Game SnakeGame where
  State := SnakeState
  Input := Dir
  initial seed :=
    let (fx, r1) := ({ seed := seed } : Rng).below cols
    let (fy, r2) := r1.below rows
    { snake := [{ x := cols / 2, y := rows / 2 }], dir := .up,
      food := { x := fx, y := fy }, rng := r2, score := 0, alive := true }
  step s d :=
    if !s.alive then s
    else if d.opposite s.dir then s
    else
      let head := s.snake.head?.getD { x := 0, y := 0 }
      let (dx, dy) := d.delta
      let nx := (head.x : Int) + dx
      let ny := (head.y : Int) + dy
      if nx < 0 || ny < 0 || nx ≥ cols || ny ≥ rows then
        { s with alive := false }
      else
        let nh : Pos := { x := nx.toNat, y := ny.toNat }
        if s.snake.dropLast.any fun p => p == nh then
          { s with alive := false }
        else if nh == s.food then
          let (f, r') := spawnFood (nh :: s.snake) s.rng
          { s with snake := nh :: s.snake, food := f, rng := r', score := s.score + 1 }
        else
          { s with snake := nh :: s.snake.dropLast }
  stepIdle s := s
  legal? _ _ _ := true
  view s :=
    let head := s.snake.head?.getD { x := 0, y := 0 }
    let body := s.snake.dropLast.map fun p =>
      Shape.rect (p.x * cell + 2) (p.y * cell + 2) (cell - 4) (cell - 4) "#9fe8b0"
    [ Shape.rect 0 0 (cols * cell) (rows * cell) "#10151f"
    , Shape.grid cols rows cell "#1e2a3a"
    , Shape.circle (s.food.x * cell + cell / 2) (s.food.y * cell + cell / 2) (cell / 3) "#e05555"
    ] ++ body ++ [
      Shape.rect (head.x * cell + 1) (head.y * cell + 1) (cell - 2) (cell - 2) "#c8f8d8"
    , Shape.text 8 20 s!"分數 {s.score}" "#e8e8e8"
    ]
  over s :=
    if s.alive then none
    else some { winner := none, message := s!"遊戲結束！分數 {s.score}" }

/-! ## 鍵盤對應 -/

/-- 方向鍵／WASD → `Dir`；其餘事件忽略。 -/
def snakeDecode : InputEvent → Option Dir
  | .key "ArrowUp" | .key "w" | .key "W" => some .up
  | .key "ArrowDown" | .key "s" | .key "S" => some .down
  | .key "ArrowLeft" | .key "a" | .key "A" => some .left
  | .key "ArrowRight" | .key "d" | .key "D" => some .right
  | _ => none

