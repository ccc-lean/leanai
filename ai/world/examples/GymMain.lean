import World.Gym
import Cli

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

def spec : Cli.Command where
  name := "gymenv"
  help := "Gymnasium 環境的隨機策略示範"
  version := some "1.9.0"
  options := [
    { name := "env", type := .string, required := true, metavar := some "ID",
      help := "環境 id，例如 Pong-v4、Walker2d-v5（必填）" },
    { name := "episodes", type := .int, default := some "1", help := "回合數" },
    { name := "seed", type := .int, default := some "0", help := "隨機種子" },
    { name := "max-steps", type := .int, default := some "1000",
      help := "每回合步數上限" },
    { name := "opt", type := .list, metavar := some "key=value",
      help := "傳給 gymnasium.make 的選項，可重複" }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let id := p.getString "env"
    let episodes := p.getInt "episodes" 1
    let seed := p.getInt "seed" 0
    let maxSteps := p.getInt "max-steps" 1000
    if episodes < 0 || seed < 0 || maxSteps < 0 then
      IO.eprintln "錯誤：--episodes、--seed、--max-steps 需為非負整數"
      return 2
    let episodes := episodes.toNat
    let seed := seed.toNat
    let maxSteps := maxSteps.toNat
    let kv := p.getList "opt"
    -- Pong 預設用 RAM 觀測，除非使用者指定 obs_type
    let opts :=
      if id.startsWith "Pong" && !(kv.any (·.startsWith "obs_type=")) then
        parseOptions (kv ++ ["obs_type=ram"])
      else parseOptions kv
    IO.setRandSeed seed
    let env ← make id opts seed
    IO.println s!"環境 {env.id}：動作空間 {env.actionSpace.describe}，觀測形狀 {env.obsShape}"
    let mut returns : Array Float := #[]
    let mut rows : List (List String) := []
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
      rows := rows ++ [[toString (ep + 1), toString steps, toString ret,
        if done then "" else "達最大步數，未結束"]]
      returns := returns.push ret
    Cli.Rich.Table.print
      { headers := ["回合", "步數", "回報", "備註"], rows := rows,
        aligns := [.right, .right, .right, .left] }
    let mean := returns.foldl (· + ·) 0.0 / returns.size.toFloat
    IO.println s!"平均回報 {mean}（{episodes} 回合）"
    env.close
    pure 0
