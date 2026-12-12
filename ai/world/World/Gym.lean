import Lean.Data.Json
import World.CartPole
import World.FrozenLake

/-! # Gymnasium 環境（經 Python 橋接）

Pong（Atari，ALE）、Walker2d、Humanoid（MuJoCo）等環境的實作在 Gymnasium（Python）中，
本模組以子行程啟動 `ai/world/gym_bridge.py`，用一行一個 JSON 的協定互相溝通。

環境的後端有兩種：原生 Lean 實作（登錄於 `nativeRegistry`，優先使用），以及上述 Python 橋接（
沒有原生實作的環境一律走橋接）。目前所有環境都走橋接。

前置需求（Python 環境）：`gymnasium`、`mujoco`（Walker2d／Humanoid）、`ale-py`（Pong）。
Python 直譯器預設為 `python3`，可用環境變數 `WORLD_PYTHON` 指定（例如 `~/.venv/bin/python3`）。
執行檔需在儲存庫根目錄執行（橋接腳本以相對路徑 `ai/world/gym_bridge.py` 啟動）。

```lean
import World.Gym
open World.Gym

let env ← make "Walker2d-v5"
let obs ← env.reset (seed := some 1)
let r ← env.step (.continuous #[0.1, 0, 0, 0, 0, 0])
env.close
```

- `Space.discrete n`：動作為 `Action.discrete a`（0 ≤ a < n）。
- `Space.box shape low high`：動作為 `Action.continuous xs`（每個維度在 [low, high] 內）。
- 觀測為扁平的 `Array Float`，形狀見 `Env.obsShape`（Pong 的 RAM 觀測為 128 個位元組）。
- 與 gym 一樣：回合結束（`terminated` 或 `truncated`）後須 `reset` 才能再 `step`；
  環境內部狀態由 Python 端保存。 -/

namespace World.Gym
open Lean

/-- 動作空間。 -/
inductive Space where
  | discrete (n : Nat)
  | box (shape : Array Nat) (low high : Array Float)
  deriving Inhabited

def Space.describe : Space → String
  | .discrete n => s!"Discrete({n})"
  | .box shape _ _ => s!"Box(形狀 {shape})"

/-- 一步動作。 -/
inductive Action where
  | discrete (a : Nat)
  | continuous (xs : Array Float)

/-- 一步的結果：與 gym 的 `(obs, reward, terminated, truncated, info)` 對應（info 省略）。 -/
structure StepResult where
  obs : Array Float
  reward : Float
  terminated : Bool
  truncated : Bool
  deriving Inhabited

abbrev stdioCfg : IO.Process.StdioConfig := { stdin := .piped, stdout := .piped, stderr := .inherit }

/-- 一個環境的介面。後端可以是原生 Lean 實作，或 Python 橋接（`gym_bridge.py`）。 -/
structure Env where
  id : String
  actionSpace : Space
  obsShape : Array Nat
  resetFn : Option Nat → IO (Array Float)
  stepFn : Action → IO StepResult
  renderFn : IO Unit
  closeFn : IO Unit

/-! ## JSON 轉換 -/

private def jsonFloat (j : Json) : Except String Float := do
  let n ← j.getNum?
  pure n.toFloat

private def jsonFloats (j : Json) : Except String (Array Float) := do
  let arr ← j.getArr?
  arr.mapM jsonFloat

private def parseSpace (j : Json) : Except String Space := do
  let ty ← j.getObjValAs? String "type"
  match ty with
  | "discrete" => pure (.discrete (← j.getObjValAs? Nat "n"))
  | "box" =>
    let shape ← j.getObjValAs? (Array Nat) "shape"
    let low ← jsonFloats (← j.getObjVal? "low")
    let high ← jsonFloats (← j.getObjVal? "high")
    pure (.box shape low high)
  | t => throw s!"未知的動作空間型別：{t}"

/-! ## 協定 -/

/-- 送出一個請求並讀回一行回應；`ok = false` 時拋出錯誤。 -/
private def rpc (child : IO.Process.Child stdioCfg) (req : Json) : IO Json := do
  child.stdin.putStrLn req.compress
  child.stdin.flush
  let line ← child.stdout.getLine
  if line.isEmpty then
    throw (IO.userError "gym_bridge 已結束（stdout 關閉；請檢查 Python 與套件是否安裝）")
  let j ← IO.ofExcept (Json.parse line)
  let ok ← IO.ofExcept (j.getObjValAs? Bool "ok")
  if ok then pure j
  else
    let msg := (j.getObjValAs? String "error").toOption.getD "未知錯誤"
    throw (IO.userError s!"gym_bridge：{msg}")

private def pythonCmd : IO String := do
  pure ((← IO.getEnv "WORLD_PYTHON").getD "python3")

/-- Python 橋接後端：啟動 `ai/world/gym_bridge.py`，由 Gymnasium 實作環境。 -/
def makeBridge (id : String) (options : Json) (seed : Nat) : IO Env := do
  let child ← IO.Process.spawn
    { cmd := ← pythonCmd, args := #["ai/world/gym_bridge.py"],
      stdin := .piped, stdout := .piped, stderr := .inherit }
  let r ← rpc child (Json.mkObj [("op", toJson "make"), ("id", toJson id),
                                 ("options", options), ("seed", toJson seed)])
  let space ← IO.ofExcept (parseSpace (← IO.ofExcept (r.getObjVal? "action_space")))
  let shape ← IO.ofExcept (r.getObjValAs? (Array Nat) "obs_shape")
  let reset (seedOpt : Option Nat) : IO (Array Float) := do
    let r ← rpc child (Json.mkObj [("op", toJson "reset"),
      ("seed", match seedOpt with | some s => toJson s | none => Json.null)])
    IO.ofExcept (jsonFloats (← IO.ofExcept (r.getObjVal? "obs")))
  let step (a : Action) : IO StepResult := do
    let actJson := match a with
      | .discrete k => toJson k
      | .continuous xs => Json.arr (xs.map fun x => (match JsonNumber.fromFloat? x with
                                  | .inr n => Json.num n
                                  | .inl _ => Json.null))
    let r ← rpc child (Json.mkObj [("op", toJson "step"), ("action", actJson)])
    let obs ← IO.ofExcept (jsonFloats (← IO.ofExcept (r.getObjVal? "obs")))
    let reward ← IO.ofExcept (jsonFloat (← IO.ofExcept (r.getObjVal? "reward")))
    let term ← IO.ofExcept (r.getObjValAs? Bool "terminated")
    let trunc ← IO.ofExcept (r.getObjValAs? Bool "truncated")
    pure { obs := obs, reward := reward, terminated := term, truncated := trunc }
  let render : IO Unit := do
    let _ ← rpc child (Json.mkObj [("op", toJson "render")])
    pure ()
  let close : IO Unit := do
    let _ ← rpc child (Json.mkObj [("op", toJson "close")])
    let _ ← child.wait
    pure ()
  pure { id := id, actionSpace := space, obsShape := shape,
         resetFn := reset, stepFn := step, renderFn := render, closeFn := close }

/-! ## 原生 Lean 環境（CartPole、FrozenLake）

與 gym 相同的觀測與動作：CartPole 觀測為 (x, ẋ, θ, θ̇)，動作 0=左、1=右，
回合上限 500 步；FrozenLake 觀測為 one-hot 的格子編號（gym 為整數索引），動作 0=左、1=下、2=右、3=上，
預設打滑（`is_slippery`，同 gym），回合上限 100 步。 -/

private def cartPoleObs (s : World.CartPole.State) : Array Float :=
  #[s.x, s.xDot, s.theta, s.thetaDot]

def makeCartPole (_options : Json) (_seed : Nat) : IO Env := do
  let st ← IO.mkRef World.CartPole.init
  let steps ← IO.mkRef 0
  -- gym 的 CartPole 初始狀態為 (-0.05, 0.05) 的均勻分布
  let rnd : IO Float := do pure ((← IO.rand 0 1000000).toFloat / 1000000.0 * 0.1 - 0.05)
  let reset (_ : Option Nat) : IO (Array Float) := do
    let s0 : World.CartPole.State := ⟨← rnd, ← rnd, ← rnd, ← rnd⟩
    st.set s0
    steps.set 0
    pure (cartPoleObs s0)
  let step (a : Action) : IO StepResult := do
    let act : World.CartPole.Action := match a with
      | .discrete 0 => .left
      | _ => .right
    let s' := World.CartPole.step (← st.get) act
    let n := (← steps.get) + 1
    st.set s'
    steps.set n
    let term := World.CartPole.absF s'.x > World.CartPole.xLimit
      || World.CartPole.absF s'.theta > World.CartPole.thetaLimit
    let trunc := n >= World.CartPole.maxSteps && !term
    pure { obs := cartPoleObs s', reward := 1.0, terminated := term, truncated := trunc }
  let render : IO Unit := do
    IO.println (World.CartPole.render (← st.get) (← steps.get))
  let close : IO Unit := pure ()
  pure { id := "CartPole-v1", actionSpace := .discrete 2, obsShape := #[4],
         resetFn := reset, stepFn := step, renderFn := render, closeFn := close }

private def frozenObs (g : World.FrozenLake.Grid) (s : World.FrozenLake.State) : Array Float :=
  let n := World.FrozenLake.rows g * World.FrozenLake.cols g
  (Array.range n).map fun i => if i == s.row * World.FrozenLake.cols g + s.col then 1.0 else 0.0

def makeFrozenLake (options : Json) (_seed : Nat) : IO Env := do
  let g := World.FrozenLake.defaultGrid
  let slippery := (options.getObjValAs? Bool "is_slippery").toOption.getD true
  let st ← IO.mkRef (⟨0, 0⟩ : World.FrozenLake.State)
  let steps ← IO.mkRef 0
  let reset (_ : Option Nat) : IO (Array Float) := do
    st.set ⟨0, 0⟩
    steps.set 0
    pure (frozenObs g ⟨0, 0⟩)
  let step (a : Action) : IO StepResult := do
    let act : World.FrozenLake.Action := match a with
      | .discrete 0 => .left
      | .discrete 1 => .down
      | .discrete 2 => .right
      | _ => .up
    let cur ← st.get
    let r ← if slippery then do
        let k ← IO.rand 0 2
        pure (World.FrozenLake.stepSlippery g cur act k)
      else pure (World.FrozenLake.step g cur act)
    let n := (← steps.get) + 1
    st.set r.state
    steps.set n
    let trunc := n >= 100 && !r.done
    pure { obs := frozenObs g r.state, reward := r.reward, terminated := r.done, truncated := trunc }
  let render : IO Unit := do
    IO.println (World.FrozenLake.render g (← st.get))
  let close : IO Unit := pure ()
  pure { id := "FrozenLake-v1", actionSpace := .discrete 4,
         obsShape := #[World.FrozenLake.rows g * World.FrozenLake.cols g],
         resetFn := reset, stepFn := step, renderFn := render, closeFn := close }

/-! ## 原生 Lean 環境註冊表

原生實作（之後加入）以 `(環境 id, 建立函式)` 登錄於此；`make` 會優先使用原生實作，
找不到才退回 Python 橋接。建立函式接收 `options`（同 `gymnasium.make` 的關鍵字參數）與 `seed`。 -/
def nativeRegistry : List (String × (Json → Nat → IO Env)) :=
  [("CartPole-v1", makeCartPole), ("FrozenLake-v1", makeFrozenLake)]

/-- 建立環境：原生 Lean 實作優先，否則使用 Python 橋接。`options` 會傳給橋接的 `gymnasium.make`。 -/
def make (id : String) (options : Json := Json.mkObj []) (seed : Nat := 0) : IO Env :=
  match nativeRegistry.lookup id with
  | some mk => mk options seed
  | none => makeBridge id options seed

/-- 重置回合，回傳初始觀測。`seed` 為 `none` 時沿用環境目前的亂數狀態。 -/
def Env.reset (e : Env) (seed : Option Nat := none) : IO (Array Float) :=
  e.resetFn seed

/-- 單步轉移。回合結束後需先 `reset`。 -/
def Env.step (e : Env) (a : Action) : IO StepResult :=
  e.stepFn a

/-- 顯示目前畫面（`render_mode="human"` 時會開視窗）。 -/
def Env.render (e : Env) : IO Unit :=
  e.renderFn

/-- 關閉環境並等待子行程（或原生資源）結束。 -/
def Env.close (e : Env) : IO Unit :=
  e.closeFn

end World.Gym
