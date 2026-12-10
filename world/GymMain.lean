import World.Gym

/-! # gymenv：Gymnasium 環境的隨機策略示範

用法（在儲存庫根目錄執行）：
  lake exe gymenv <環境 id> [回合數=1] [seed=0] [最大步數=1000] [key=value ...]

- 環境 id 例如 `Pong-v4`、`Walker2d-v5`、`Humanoid-v5`。
- `key=value` 會放進傳給 `gymnasium.make` 的選項。值為整數、`true`／`false` 時轉型，其餘為字串。
  例如 `lake exe gymenv Walker2d-v5 3 1 500 healthy_z_range=1`（浮點數目前不支援，請用預設值）。
- Pong 預設使用 RAM 觀測（128 個位元組）；要用畫面請加 `obs_type=rgb`（每步約 10 萬個數字，很慢）。
- 需要的 Python 套件見 `World/Gym.lean`；可用 `WORLD_PYTHON` 指定直譯器。 -/

open World.Gym
open Lean

def parseOpt (s : String) : Json :=
  if s == "true" then toJson true
  else if s == "false" then toJson false
  else match s.toNat? with
    | some n => toJson n
    | none => toJson s

/-- 解析 `key=value` 參數（忽略不含 `=` 的項目）。 -/
def parseOptions (args : List String) : Json :=
  let kvs := args.filterMap fun a =>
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
  "用法：lake exe gymenv <環境 id> [回合數=1] [seed=0] [最大步數=1000] [key=value ...]"

def main (args : List String) : IO UInt32 := do
  match args with
  | [] => IO.println usage; pure 1
  | id :: rest =>
    let positional := rest.takeWhile (!·.contains '=')
    let episodes := (positional.getD 0 "1").toNat?.getD 1
    let seed := (positional.getD 1 "0").toNat?.getD 0
    let maxSteps := (positional.getD 2 "1000").toNat?.getD 1000
    let kv := rest.dropWhile (!·.contains '=')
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
