import World.FrozenLake
import World.CartPole
import World.Cli

open World.FrozenLake (defaultGrid)
open World.CartPole (init isDone)

def randAction4 (r : Nat) : World.FrozenLake.Action :=
  match r % 4 with
  | 0 => .left | 1 => .down | 2 => .right | _ => .up

/-- 凍湖隨機策略模擬（含打滑），印出每回合的步數與結果。 -/
def runFrozen (episodes : Nat) : IO Unit := do
  for e in [1:episodes + 1] do
    let mut s : World.FrozenLake.State := ⟨0, 0⟩
    let mut steps := 0
    let mut outcome := "步數用盡"
    while steps < 200 do
      let k1 ← IO.rand 0 3
      let k2 ← IO.rand 0 2
      let r := World.FrozenLake.stepSlippery defaultGrid s (randAction4 k1) k2
      s := r.state
      steps := steps + 1
      if r.done then
        outcome := if r.reward > 0 then "成功到達目標！" else "掉進洞"
        break
    IO.println s!"第 {e} 回合：{steps} 步，{outcome}"

def randAction2 (r : Nat) : World.CartPole.Action :=
  if r % 2 == 0 then .left else .right

/-- 小車倒立擺隨機策略模擬，印出每回合的存活步數。 -/
def runCart (episodes : Nat) : IO Unit := do
  for e in [1:episodes + 1] do
    let mut s := init
    let mut t := 0
    while !isDone s t do
      let r ← IO.rand 0 1
      s := World.CartPole.step s (randAction2 r)
      t := t + 1
    IO.println s!"第 {e} 回合：存活 {t} 步，累計獎勵 {t.toFloat}"

/-- 用法：`lake exe world [--episodes N] [--seed S]`（預設 5 回合、seed 0）。 -/
def usage : String :=
  "用法：lake exe world [--episodes N] [--seed S]\n" ++
  "  --episodes  每個環境的回合數（預設 5）\n" ++
  "  --seed      隨機種子（預設 0）"

def main (args : List String) : IO UInt32 :=
  World.Cli.runCli usage args ["--episodes", "--seed"] do
    let episodes ← World.Cli.nat args "--episodes" 5
    let seed ← World.Cli.nat args "--seed" 0
    IO.setRandSeed seed
    IO.println "=== 凍湖（隨機策略，含打滑）==="
    runFrozen episodes
    IO.println ""
    IO.println "=== 小車倒立擺（隨機策略）==="
    runCart episodes
    pure 0
