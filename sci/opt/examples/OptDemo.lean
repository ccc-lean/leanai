import Opt

open Opt
open Opt.LP

/-! sci/opt 最佳化演算法示範：梯度下降、Adam、爬山法（連續／離散）、
    模擬退火、遺傳演算法、線性規劃單形法。 -/

def fmt (v : Float) : String := (Float.round (v * 10000) / 10000).toString

def showVec (v : Array Float) : String :=
  "[" ++ String.intercalate ", " (v.toList.map fmt) ++ "]"

def showBits (bits : Array Bool) : String :=
  String.join (bits.toList.map fun b => if b then "1" else "0")

def main : IO Unit := do
  IO.println "── 1. 梯度下降（數值梯度）：min f(x,y) = (x-3)² + (y+1)² ──"
  let f1 (x : Array Float) : Float :=
    let dx := x[0]! - 3.0
    let dy := x[1]! + 1.0
    dx * dx + dy * dy
  let r1 := gradientDescentNum f1 #[0.0, 0.0] (lr := 0.1) (maxIters := 200)
  IO.println s!"解 x* = {showVec r1.x}，f(x*) = {fmt r1.value}，迭代 {r1.iters} 次"
  IO.println ""

  IO.println "── 2. Adam：min Rosenbrock f(x,y) = (1-x)² + 100(y-x²)² ──"
  let rosen (x : Array Float) : Float :=
    let a := 1.0 - x[0]!
    let b := x[1]! - x[0]! * x[0]!
    a * a + 100.0 * b * b
  let rosenGrad (x : Array Float) : Array Float :=
    #[ -2.0 * (1.0 - x[0]!) - 400.0 * x[0]! * (x[1]! - x[0]! * x[0]!),
       200.0 * (x[1]! - x[0]! * x[0]!) ]
  let r2 := adam rosen rosenGrad #[-1.2, 1.0] (lr := 0.05) (maxIters := 10000)
  IO.println s!"解 x* = {showVec r2.x}，f(x*) = {fmt r2.value}，迭代 {r2.iters} 次"
  IO.println ""

  IO.println "── 3. 動量梯度下降 vs 純梯度下降：min f(x,y) = 10x² + y² ──"
  let bowl (x : Array Float) : Float := 10.0 * x[0]! * x[0]! + x[1]! * x[1]!
  let bowlGrad (x : Array Float) : Array Float := #[20.0 * x[0]!, 2.0 * x[1]!]
  let r3a := gradientDescent bowl bowlGrad #[5.0, 5.0] (lr := 0.08) (maxIters := 300)
  let r3b := gradientDescentMomentum bowl bowlGrad #[5.0, 5.0] (lr := 0.02) (maxIters := 300)
  IO.println s!"純梯度下降：x* = {showVec r3a.x}，f = {fmt r3a.value}，迭代 {r3a.iters} 次"
  IO.println s!"動量下降　：x* = {showVec r3b.x}，f = {fmt r3b.value}，迭代 {r3b.iters} 次"
  IO.println ""

  IO.println "── 4. 連續爬山法 + 隨機重啟：max h(x) = -(x-2)² + 10 ──"
  let h (x : Array Float) : Float := -((x[0]! - 2.0) * (x[0]! - 2.0)) + 10.0
  let r4 := randomRestartHillClimb h #[(-10.0, 10.0)] (restarts := 8) (step := 0.5)
  IO.println s!"解 x* = {showVec r4.state}，h(x*) = {fmt r4.score}，改進 {r4.steps} 步"
  IO.println ""

  IO.println "── 5. 離散爬山法：0/1 背包（容量 10）──"
  let weights := #[2.0, 3.0, 5.0, 7.0, 1.0]
  let values := #[10.0, 15.0, 20.0, 25.0, 6.0]
  let cap := 10.0
  let ksScore (bits : Array Bool) : Float :=
    let w := (Array.range bits.size).foldl (fun a i =>
      if bits[i]! then a + weights[i]! else a) 0.0
    let v := (Array.range bits.size).foldl (fun a i =>
      if bits[i]! then a + values[i]! else a) 0.0
    if w > cap then -1000000.0 else v
  let ksNeighbors (bits : Array Bool) : Array (Array Bool) :=
    (Array.range bits.size).map fun i => bits.set! i (!bits[i]!)
  -- 由空背包與各單品出發，取最佳結果
  let starts := #[Array.replicate 5 false] ++
    (Array.range 5).map fun i => (Array.replicate 5 false).set! i true
  let r5 := starts.foldl (fun acc s =>
    let r := hillClimb ksNeighbors ksScore s
    if r.score > acc.score then r else acc) ⟨#[], -1.0e18, 0⟩
  IO.println s!"選擇位元 = {showBits r5.state}，總價值 = {fmt r5.score}"
  IO.println ""

  IO.println "── 6. 模擬退火：min Rastrigin（全域最小 0，原點處）──"
  let π := 3.141592653589793
  let rastrigin (x : Array Float) : Float :=
    20.0 + (Array.range x.size).foldl (fun a i =>
      a + x[i]! * x[i]! - 10.0 * Float.cos (2.0 * π * x[i]!)) 0.0
  let (r6, _) := simulatedAnnealing rastrigin #[3.0, -3.0] (Lib.Rng.setSeed 11)
    (t0 := 5.0) (maxSteps := 20000) (step := 0.3)
  IO.println s!"解 x* = {showVec r6.best}，f(x*) = {fmt r6.bestValue}"
  IO.println ""

  IO.println "── 7. 遺傳演算法：max g(x,y) = sin(x)·cos(y)（理論最優值 1）──"
  let g (x : Array Float) : Float := Float.sin x[0]! * Float.cos x[1]!
  let (r7, _) := genetic g #[(-3.0, 3.0), (-3.0, 3.0)] (Lib.Rng.setSeed 5)
    (popSize := 50) (generations := 80)
  IO.println s!"解 x* = {showVec r7.best}，g(x*) = {fmt r7.bestScore}"
  IO.println ""

  IO.println "── 8. 線性規劃（單形法）：生產規劃 ──"
  IO.println "最大化 3x + 5y，s.t. x ≤ 4、2y ≤ 12、3x + 2y ≤ 18、x,y ≥ 0"
  let prob1 : Problem := {
    nvars := 2
    obj := #[3.0, 5.0]
    constraints := #[
      { coeff := #[1.0, 0.0], op := "<=", rhs := 4.0 },
      { coeff := #[0.0, 2.0], op := "<=", rhs := 12.0 },
      { coeff := #[3.0, 2.0], op := "<=", rhs := 18.0 }
    ]
  }
  match solve prob1 with
  | .ok sol =>
    IO.println s!"{sol.status}：x* = {showVec sol.x}，目標值 = {fmt sol.value}（理論最優 36）"
  | .error e => IO.println s!"錯誤：{e}"
  IO.println ""

  IO.println "── 9. 線性規劃（兩階段單形法）：含等式與 ≥ 約束 ──"
  IO.println "最大化 x + 2y，s.t. x + y ≥ 2、x + y ≤ 6、x - y = 1、x,y ≥ 0"
  let prob2 : Problem := {
    nvars := 2
    obj := #[1.0, 2.0]
    constraints := #[
      { coeff := #[1.0, 1.0], op := ">=", rhs := 2.0 },
      { coeff := #[1.0, 1.0], op := "<=", rhs := 6.0 },
      { coeff := #[1.0, -1.0], op := "=", rhs := 1.0 }
    ]
  }
  match solve prob2 with
  | .ok sol =>
    IO.println s!"{sol.status}：x* = {showVec sol.x}，目標值 = {fmt sol.value}（理論最優 8.5）"
  | .error e => IO.println s!"錯誤：{e}"
