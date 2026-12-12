import World.FrozenLake
import World.CartPole
import Cli

open World.FrozenLake (defaultGrid)
open World.CartPole (init isDone)

def randAction4 (r : Nat) : World.FrozenLake.Action :=
  match r % 4 with
  | 0 => .left | 1 => .down | 2 => .right | _ => .up

/-- 凍湖隨機策略模擬（含打滑），回傳每回合的（回合, 步數, 結果）列。 -/
def runFrozen (episodes : Nat) : IO (List (List String)) := do
  let mut rows : List (List String) := []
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
    rows := rows ++ [[toString e, toString steps, outcome]]
  return rows

def randAction2 (r : Nat) : World.CartPole.Action :=
  if r % 2 == 0 then .left else .right

/-- 小車倒立擺隨機策略模擬，回傳每回合的（回合, 存活步數, 累計獎勵）列。 -/
def runCart (episodes : Nat) : IO (List (List String)) := do
  let mut rows : List (List String) := []
  for e in [1:episodes + 1] do
    let mut s := init
    let mut t := 0
    while !isDone s t do
      let r ← IO.rand 0 1
      s := World.CartPole.step s (randAction2 r)
      t := t + 1
    rows := rows ++ [[toString e, toString t, toString t.toFloat]]
  return rows

/-- 用法：`lake exe world [--episodes N] [--seed S]`（預設 5 回合、seed 0）。 -/
def spec : Cli.Command where
  name := "world"
  help := "凍湖與小車倒立擺的隨機策略模擬"
  version := some "1.9.0"
  options := [
    { name := "episodes", type := .int, default := some "5",
      help := "每個環境的回合數" },
    { name := "seed", type := .int, default := some "0",
      help := "隨機種子" }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let episodes := p.getInt "episodes" 5
    let seed := p.getInt "seed" 0
    if episodes < 0 || seed < 0 then
      IO.eprintln "錯誤：--episodes 與 --seed 需為非負整數"
      return 2
    IO.setRandSeed seed.toNat
    let frozen ← runFrozen episodes.toNat
    Cli.Rich.Table.print
      { headers := ["回合", "步數", "結果"], rows := frozen,
        aligns := [.right, .right, .left],
        title := some "凍湖（隨機策略，含打滑）" }
    IO.println ""
    let cart ← runCart episodes.toNat
    Cli.Rich.Table.print
      { headers := ["回合", "存活步數", "累計獎勵"], rows := cart,
        aligns := [.right, .right, .right],
        title := some "小車倒立擺（隨機策略）" }
    pure 0
