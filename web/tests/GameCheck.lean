import Game

open Game Lean

/-- 測試小框架（比照 FrameworkCheck.lean）。 -/
structure Tally where
  total : Nat := 0
  failed : Nat := 0

def check (t : Tally) (name : String) (cond : Bool) : IO Tally := do
  if cond then
    IO.println s!"PASS {name}"
    return { t with total := t.total + 1 }
  else
    IO.println s!"FAIL {name}"
    return { t with total := t.total + 1, failed := t.failed + 1 }

/-- 參考值：Python splitMix64，seed 0 的前 5 個輸出。 -/
def refSeed0 : List Nat :=
  [16294208416658607535, 7960286522194355700, 487617019471545679,
    17909611376780542444, 1961750202426094747]

/-- 參考值：seed 1 的前 3 個輸出取 mod 7。 -/
def refSeed1Mod7 : List Nat := [2, 0, 1]

/-- 測試用計數遊戲：some true 加一、some false 減一（飽和）。 -/
structure Counter

instance counterGame : Game Counter where
  State := Nat
  Input := Option Bool
  initial _ := 0
  step s i :=
    match i with
    | some true => s + 1
    | some false => s - 1
    | none => s
  view _ := [Shape.text 0 0 "counter" "#fff"]
  over _ := none

/-- 具體型別包裝：投影的 self 需以具名 instance 餵入（合成不展開投影）。 -/
def snakeStep (s : SnakeState) (d : Dir) : SnakeState := snakeGame.step s d
def snakeView (s : SnakeState) : List Shape := snakeGame.view s
def snakeOver (s : SnakeState) : Option GameOver := snakeGame.over s

def main : IO UInt32 := do
  let mut t : Tally := {}

  -- splitMix64 對照 Python 參考值（raw next 輸出）
  let mut vals : List Nat := []
  let mut r0 : Rng := { seed := 0 }
  for _ in [0:5] do
    let (v, r0') := r0.next
    vals := vals ++ [v]
    r0 := r0'
  t ← check t "splitmix64 seed0 matches python" (vals == refSeed0)

  let mut draws : List Nat := []
  let mut r : Rng := { seed := 1 }
  for _ in [0:3] do
    let (v, r') := r.below 7
    draws := draws ++ [v]
    r := r'
  t ← check t "splitmix64 seed1 mod7 matches python" (draws == refSeed1Mod7)

  -- 抽樣界內
  let mut inBounds := true
  let mut r2 : Rng := { seed := 42 }
  for _ in [0:1000] do
    let (v, r2') := r2.below 13
    if v ≥ 13 then inBounds := false
    r2 := r2'
  t ← check t "below 1000 draws all < 13" inBounds

  -- 純函式：同一狀態兩次抽樣相同
  let r3 : Rng := { seed := 7 }
  t ← check t "rng is pure (same state same value)"
    (r3.next.1 == r3.next.1 && r3.next.2 == r3.next.2)

  -- play 摺疊（先用具體型別寫字面值，再賦予投影型別）
  let ins : List (Game.Input Counter) :=
    ([some true, some true, some false, some true] : List (Option Bool))
  let s0 : Game.State Counter := Game.initial 0
  let a : Nat := Game.play ins s0
  let b : Nat := ins.foldl (fun s i => Game.step s i) s0
  t ← check t "play fold matches sequential step" (a == b)
  let c : Nat := Game.play (some true :: ins) s0
  let d : Nat := Game.play ins (Game.step s0 (some true))
  t ← check t "play_cons" (c == d)

  -- 決定性：同一 seed 兩局相同
  let run (seed : UInt64) : Nat :=
    Game.play ins (Game.initial seed)
  t ← check t "determinism: same seed same result" (run 123 == run 123)
  t ← check t "counter game values" (run 123 == 2 && run 999 == 2)

  -- InputEvent 協定
  t ← check t "parse key event"
    (InputEvent.parse? "{\"t\":\"input\",\"kind\":\"key\",\"key\":\"ArrowLeft\"}" ==
      some (.key "ArrowLeft"))
  t ← check t "parse click event"
    (InputEvent.parse? "{\"t\":\"input\",\"kind\":\"click\",\"x\":13,\"y\":7}" ==
      some (.click 13 7))
  t ← check t "parse cmd event"
    (InputEvent.parse? "{\"t\":\"cmd\",\"cmd\":\"restart\"}" == some (.cmd "restart"))
  t ← check t "parse garbage is none" (InputEvent.parse? "not json" == none)
  t ← check t "parse wrong type is none"
    (InputEvent.parse? "{\"t\":\"nope\"}" == none)

  -- Shape/Frame 編碼
  let fj := (Frame.encode { w := 24, h := 24, stat := "hi", shapes := [Shape.rect 1 2 3 4 "#fff"], over? := none }).compress
  t ← check t "frame json has frame t and shapes"
    ((fj.splitOn "\"t\":\"frame\"").length > 1 &&
      (fj.splitOn "\"shapes\"").length > 1)
  let oj := (Frame.encode { w := 1, h := 1, stat := "", shapes := [], over? := some (GameOver.mk (some 1) "win") }).compress
  t ← check t "frame over encodes winner and message"
    ((oj.splitOn "\"winner\":1").length > 1 && (oj.splitOn "win").length > 1)

  -- Snake 規則
  let s0 : SnakeState := { snake := [{ x := 5, y := 5 }, { x := 5, y := 6 }], dir := .up, food := { x := 2, y := 2 }, rng := { seed := 1 }, score := 0, alive := true }
  let sRev : SnakeState := snakeStep s0 .down
  t ← check t "snake reversal ignored" (sRev.snake == s0.snake && sRev.alive)
  let sWall : SnakeState := { s0 with snake := [{ x := 0, y := 0 }] }
  let sDead : SnakeState := snakeStep sWall .up
  t ← check t "snake wall kills" (!sDead.alive)
  let sEat0 : SnakeState := { s0 with snake := [{ x := 5, y := 5 }], food := { x := 5, y := 4 } }
  let sAte : SnakeState := snakeStep sEat0 .up
  t ← check t "snake eats food: score+1, grows, food moves"
    (sAte.score == 1 && sAte.snake.length == 2 && sAte.food != { x := 5, y := 4 })
  let sMove : SnakeState := { sEat0 with food := { x := 9, y := 9 } }
  let sMoved : SnakeState := snakeStep sMove .up
  t ← check t "snake moves without food"
    (sMoved.snake.length == 1 && sMoved.snake.head? == some { x := 5, y := 4 })
  t ← check t "snake view has shapes" (!(snakeView s0).isEmpty)
  t ← check t "snake alive: over is none" ((snakeOver s0).isNone)

  IO.println s!"\n{t.total - t.failed}/{t.total} passed"
  if t.failed == 0 then return 0 else return 1

/-! 檢查核心定理無依賴公理。 -/

#print axioms Game.play_cons
#print axioms Rng.below_lt
