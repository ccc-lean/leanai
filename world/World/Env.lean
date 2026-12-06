import Lean.Data.Json
import World.FrozenLake
import World.CartPole

/-! # gym 風格的環境介面（render_mode）

對應 `gym.make("CartPole-v1", render_mode="human")` 的用法：

```lean
let env ← match World.make "CartPole-v1" (renderMode := "human") with
  | .ok e => pure e | .error e => throw (IO.userError e)
env.reset
let (reward, done) ← env.step 1   -- 0=左推、1=右推
IO.println (← env.render)
```

- `renderMode = "ansi"`：`render` 回傳文字畫面（終端機／`#eval` 檢查）。
- `renderMode = "human"`：`render` 回傳 JSON 狀態幀字串（`World.Animate` 的
  WebSocket 直接送給瀏覽器 canvas 繪製）。
- `renderMode = "none"`：`render` 回傳空字串。

兩個環境都是離散動作空間：FrozenLake 0=左 1=下 2=右 3=上（gym 同序）、
CartPole 0=左推 1=右推。環境有內部可變狀態，回合結束後呼叫 `reset` 重開。 -/

namespace World
open Lean
open World.FrozenLake (defaultGrid)

/-! ## render_mode -/

inductive RenderMode where
  | none | ansi | human
  deriving Repr, DecidableEq, Inhabited

def RenderMode.ofString? : String → Option RenderMode
  | "none" => some .none
  | "ansi" => some .ansi
  | "human" => some .human
  | _ => none

/-! ## 環境物件 -/

/-- gym 風格的環境：以閉函數包住內部可變狀態，動作為 `Nat`（離散空間）。 -/
structure Env where
  id : String
  renderMode : RenderMode
  /-- 離散動作空間大小（ FrozenLake 4、CartPole 2）。 -/
  actionSpace : Nat
  /-- 回到起始狀態（`gym` 的 `reset()`；`seed` 已在 `make` 時設定）。 -/
  reset : IO Unit
  /-- 單步轉移，回傳（獎勵，是否結束）；回合結束後再 step 會擲出錯誤。 -/
  step : Nat → IO (Float × Bool)
  /-- 依 `renderMode` 輸出：文字畫面（ansi）、JSON 幀（human）或空字串（none）。 -/
  render : IO String
  /-- 回合結束時的結果說明（進行中為空字串）。 -/
  outcome : IO String
  /-- 預設策略（動畫迴圈用）：回傳本步要採取的動作。 -/
  policy : IO Nat
  /-- 動畫每步的預設間隔（毫秒）：CartPole 30、FrozenLake 250。 -/
  defaultDelayMs : Nat := 30
  /-- 釋放資源（目前無作業，保留介面）。 -/
  close : IO Unit := pure ()

/-! ## FrozenLake-v1 -/

def tileCode : FrozenLake.Tile → Nat
  | .start => 0 | .frozen => 1 | .hole => 2 | .goal => 3

def gridJson (g : FrozenLake.Grid) : Json := toJson (g.map (fun row => row.map tileCode))

def lakeFrame (g : FrozenLake.Grid) (s : FrozenLake.State) (steps : Nat) (reward : Float)
    (done : Bool) (outcome : String) : Json :=
  Json.mkObj [("game", toJson "lake"), ("grid", gridJson g),
              ("row", toJson s.row), ("col", toJson s.col),
              ("steps", toJson steps), ("reward", toJson reward),
              ("done", toJson done), ("outcome", toJson outcome)]

/-- FrozenLake 的動畫策略：大多數時候朝目標（右／下）走，偶爾隨機（`k` 由亂數傳入）。 -/
def lakePolicyAction (s : FrozenLake.State) (k : Nat) : FrozenLake.Action :=
  if k % 10 < 7 then
    if s.row < 3 && s.col < 3 then (if k % 2 == 0 then .right else .down)
    else if s.col < 3 then .right
    else if s.row < 3 then .down
    else .up
  else match k % 4 with
    | 0 => .left | 1 => .down | 2 => .right | _ => .up

/-- FrozenLake 環境：4 個離散動作（0=左 1=下 2=右 3=上）。
    `isSlippery := true`（預設）時每步有 2/3 機率偏離原方向。 -/
def makeFrozenLake (renderMode : RenderMode := .ansi) (grid : FrozenLake.Grid := defaultGrid)
    (isSlippery : Bool := true) (seed : Option Nat := none) : IO Env := do
  let st ← IO.mkRef ({ row := 0, col := 0 } : FrozenLake.State)
  let steps ← IO.mkRef 0
  let total ← IO.mkRef 0.0
  let doneR ← IO.mkRef false
  let outcomeR ← IO.mkRef ""
  if let some s := seed then IO.setRandSeed s
  let reset : IO Unit := do
    st.set ⟨0, 0⟩; steps.set 0; total.set 0.0
    doneR.set false; outcomeR.set ""
  let step : Nat → IO (Float × Bool) := fun a => do
    if ← doneR.get then
      throw (IO.userError "FrozenLake: 回合已結束，請先呼叫 reset")
    unless a < 4 do
      throw (IO.userError s!"FrozenLake: 動作 {a} 超出範圍 0..3")
    let n ← steps.get
    -- gym 的 TimeLimit：200 步未到目標即結束（獎勵 0）
    if n ≥ 200 then
      doneR.set true
      outcomeR.set "步數用盡"
      return (0.0, true)
    let s ← st.get
    let k2 ← IO.rand 0 2
    let act : FrozenLake.Action := match a with
      | 0 => .left | 1 => .down | 2 => .right | _ => .up
    let r := if isSlippery then FrozenLake.stepSlippery grid s act k2
             else FrozenLake.step grid s act
    st.set r.state
    steps.set (n + 1)
    total.modify (· + r.reward)
    if r.done then
      doneR.set true
      outcomeR.set (if r.reward > 0 then "成功到達目標！" else "掉進洞了")
    pure (r.reward, r.done)
  let render : IO String := do
    let s ← st.get
    match renderMode with
    | .none => pure ""
    | .ansi =>
      let n ← steps.get
      let t ← total.get
      let oc ← outcomeR.get
      pure (FrozenLake.render grid s ++ s!"\n步數 {n}　累計獎勵 {t}" ++
            (if oc.isEmpty then "" else s!"　→ {oc}"))
    | .human =>
      let n ← steps.get
      let t ← total.get
      let oc ← outcomeR.get
      let d ← doneR.get
      pure (Json.compress (lakeFrame grid s n t d oc))
  let outcome : IO String := outcomeR.get
  let policy : IO Nat := do
    let s ← st.get
    let k ← IO.rand 0 9
    let act := lakePolicyAction s k
    pure (match act with | .left => 0 | .down => 1 | .right => 2 | .up => 3)
  pure {
    id := s!"FrozenLake-v1{if isSlippery then "" else "（不打滑）"}"
    renderMode, actionSpace := 4, defaultDelayMs := 250
    reset, step, render, outcome, policy }

/-! ## CartPole-v1 -/

def cartFrame (s : CartPole.State) (steps : Nat) (done : Bool) (outcome : String) : Json :=
  Json.mkObj [("game", toJson "cart"), ("x", toJson s.x), ("xDot", toJson s.xDot),
              ("theta", toJson s.theta), ("thetaDot", toJson s.thetaDot),
              ("steps", toJson steps), ("done", toJson done),
              ("reward", toJson steps.toFloat), ("outcome", toJson outcome)]

/-- CartPole 環境：2 個離散動作（0=左推 1=右推），預設策略為 `policyBalance`。 -/
def makeCartPole (renderMode : RenderMode := .ansi) (seed : Option Nat := none) : IO Env := do
  let st ← IO.mkRef CartPole.init
  let steps ← IO.mkRef 0
  let doneR ← IO.mkRef false
  let outcomeR ← IO.mkRef ""
  if let some s := seed then IO.setRandSeed s
  let reset : IO Unit := do
    st.set CartPole.init; steps.set 0; doneR.set false; outcomeR.set ""
  let step : Nat → IO (Float × Bool) := fun a => do
    if ← doneR.get then
      throw (IO.userError "CartPole: 回合已結束，請先呼叫 reset")
    unless a < 2 do
      throw (IO.userError s!"CartPole: 動作 {a} 超出範圍 0..1")
    let s' := CartPole.step (← st.get)
      (if a % 2 == 0 then CartPole.Action.left else CartPole.Action.right)
    st.set s'
    let n ← steps.get
    steps.set (n + 1)
    let d := CartPole.isDone s' (n + 1)
    if d then
      doneR.set true
      outcomeR.set (if n + 1 ≥ CartPole.maxSteps then "撐滿 500 步！" else "倒了／出軌")
    pure (CartPole.reward s', d)
  let render : IO String := do
    let s ← st.get
    match renderMode with
    | .none => pure ""
    | .ansi =>
      let n ← steps.get
      let oc ← outcomeR.get
      pure (CartPole.render s n ++ (if oc.isEmpty then "" else s!"\n→ {oc}"))
    | .human =>
      let n ← steps.get
      let oc ← outcomeR.get
      let d ← doneR.get
      pure (Json.compress (cartFrame s n d oc))
  let outcome : IO String := outcomeR.get
  let policy : IO Nat := do
    let s ← st.get
    pure (if CartPole.policyBalance s == .right then 1 else 0)
  pure {
    id := "CartPole-v1"
    renderMode, actionSpace := 2, defaultDelayMs := 30
    reset, step, render, outcome, policy }

/-! ## gym.make 對應 -/

/-- 等同 `gym.make(id, render_mode=...)`：
    `id` 為 `"FrozenLake-v1"` 或 `"CartPole-v1"`，
    `renderMode` 為 `"ansi"`（文字，預設）、`"human"`（瀏覽器動畫）或 `"none"`。
    `seed` 設定 `IO` 亂數種子（FrozenLake 的打滑與動畫策略用）；
    `isSlippery` 對應 `gym.make("FrozenLake-v1", is_slippery=...)`。
    未知環境或 render_mode 會擲出例外（同 gym 的錯誤行為）。 -/
def make (id : String) (renderMode : String := "ansi") (seed : Option Nat := none)
    (isSlippery : Bool := true) : IO Env := do
  let m ← match RenderMode.ofString? renderMode with
    | some m => pure m
    | none => throw (IO.userError s!"make: 未知 render_mode '{renderMode}'（可用：ansi、human、none）")
  match id with
  | "FrozenLake-v1" => makeFrozenLake m defaultGrid isSlippery seed
  | "CartPole-v1" => makeCartPole m seed
  | _ => throw (IO.userError s!"make: 未知環境 '{id}'（可用：FrozenLake-v1、CartPole-v1）")

end World
