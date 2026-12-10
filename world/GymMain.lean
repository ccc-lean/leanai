import World.Gym
import World.Cli

/-! # gymenv：Gymnasium 環境的隨機策略示範

用法（在儲存庫根目錄執行）：
  lake exe gymenv --env <環境 id> [--episodes N] [--seed S] [--max-steps M] [--opt key=value ...]

- `--env`：例如 `Pong-v4`、`Walker2d-v5`、`Humanoid-v5`（必填）。
- `--episodes`：回合數（預設 1）；`--seed`：隨機種子（預設 0）；`--max-steps`：每回合上限（預設 1000）。
- `--opt key=value`：放進傳給 `gymnasium.make` 的選項，可重複。值為整數、`true`／`false` 時會轉型，其餘為字串。
  例如 `--opt healthy_z_range=1`（浮點數目前不支援，請用預設值）。
- Pong 預設使用 RAM 觀測（128 個位元組）；要用畫面請加 `--opt obs_type=rgb`（每步約 10 萬個數字，很慢）。
- 需要的 Python 套件見 `World/Gym.lean`；可用 `WORLD_PYTHON` 指定直譯器。 -/

open World.Gym
open Lean

def parseOpt (s : String) : Json :=
  if s == "true" then toJson true
  else if s == "false" then toJson false
  else match s.toNat? with
    | some n => toJson n
    | none => toJson s

/-- 解析 `key=value` 項目（不含 `=` 者忽略）。 -/
def parseOptions (items : List String) : Json :=
  let kvs := items.filterMap fun a =>
    match a.splitOn "=" with
    | [k, v] => some (k, parseOpt v)
    | _ => none
  Json.mkObj kvs

/-- 隨機動作：離散取 [0, n)，連續在 [low, high] 內均勻取樣。 -/
def randomAction : Space → IO Action
  | .discrete n => do
    pure (.discrete (← IO.rand 0 (n - 1)))
  | .box _ low high => do
    let mut xs : Array Float := #[]
    for i in [0:low.size] do
      let u ← IO.rand 0 1000000
      let t := u.toFloat / 1000000.0
      xs := xs.push (low[i]! + t * (high[i]! - low[i]!))
    pure (.continuous xs)

def usage : String :=
  "用法：lake exe gymenv --env <環境 id> [--episodes N] [--seed S] [--max-steps M] [--opt key=value ...]"

def main (args : List String) : IO UInt32 :=
  World.Cli.runCli usage args ["--env", "--episodes", "--seed", "--max-steps", "--opt"] do
    let id := World.Cli.str args "--env" ""
    if id.isEmpty then
      IO.eprintln s!"錯誤：必須指定 --env"
      IO.eprintln usage
      return 1
    let episodes ← World.Cli.nat args "--episodes" 1
    let seed ← World.Cli.nat args "--seed" 0
    let maxSteps ← World.Cli.nat args "--max-steps" 1000
    let kv := World.Cli.all args "--opt"
    -- Pong 預設用 RAM 觀測，除非使用者指定 obs_type
    let opts :=
      if id.startsWith "Pong" && !(kv.any (·.startsWith "obs_type=")) then
        parseOptions (kv ++ ["obs_type=ram"])
      else parseOptions kv
    IO.setRandSeed seed
    let env ← make id opts seed
    IO.println s!"環境 {env.id}：動作空間 {env.actionSpace.describe}，觀測形狀 {env.obsShape}"
    let mut returns : Array Float := #[]
    for ep in [0:episodes] do
      let _ ← env.reset (seed := some (seed + ep))
      let mut ret := 0.0
      let mut steps := 0
      let mut done := false
      while !done && steps < maxSteps do
        let a ← randomAction env.actionSpace
        let r ← env.step a
        ret := ret + r.reward
        steps := steps + 1
        done := r.terminated || r.truncated
      IO.println s!"回合 {ep + 1}：步數 {steps}，回報 {ret}{if done then "" else "（達最大步數，未結束）"}"
      returns := returns.push ret
    let mean := returns.foldl (· + ·) 0.0 / returns.size.toFloat
    IO.println s!"平均回報 {mean}（{episodes} 回合）"
    env.close
    pure 0
