import Lean.Data.Json

/-! # Gymnasium 環境（經 Python 橋接）

Pong（Atari，ALE）、Walker2d、Humanoid（MuJoCo）等環境的實作在 Gymnasium（Python）中，
本模組以子行程啟動 `world/gym_bridge.py`，用一行一個 JSON 的協定互相溝通。

前置需求（Python 環境）：`gymnasium`、`mujoco`（Walker2d／Humanoid）、`ale-py`（Pong）。
Python 直譯器預設為 `python3`，可用環境變數 `WORLD_PYTHON` 指定（例如 `~/.venv/bin/python3`）。
執行檔需在儲存庫根目錄執行（橋接腳本以相對路徑 `world/gym_bridge.py` 啟動）。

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

/-- 一個 Gymnasium 環境（背後是一個 Python 橋接子行程）。 -/
structure Env where
  id : String
  actionSpace : Space
  obsShape : Array Nat
  child : IO.Process.Child stdioCfg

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

/-- 建立環境。`options` 會原樣傳給 `gymnasium.make`（例如 Pong 的 `{"obs_type": "ram"}`）。 -/
def make (id : String) (options : Json := Json.mkObj []) (seed : Nat := 0) : IO Env := do
  let child ← IO.Process.spawn
    { cmd := ← pythonCmd, args := #["world/gym_bridge.py"],
      stdin := .piped, stdout := .piped, stderr := .inherit }
  let r ← rpc child (Json.mkObj [("op", toJson "make"), ("id", toJson id),
                                 ("options", options), ("seed", toJson seed)])
  let space ← IO.ofExcept (parseSpace (← IO.ofExcept (r.getObjVal? "action_space")))
  let shape ← IO.ofExcept (r.getObjValAs? (Array Nat) "obs_shape")
  pure { id := id, actionSpace := space, obsShape := shape, child := child }

/-- 重置回合，回傳初始觀測。`seed` 為 `none` 時沿用環境目前的亂數狀態。 -/
def Env.reset (e : Env) (seed : Option Nat := none) : IO (Array Float) := do
  let r ← rpc e.child (Json.mkObj [("op", toJson "reset"),
                                   ("seed", match seed with | some s => toJson s | none => Json.null)])
  IO.ofExcept (jsonFloats (← IO.ofExcept (r.getObjVal? "obs")))

/-- 單步轉移。回合結束後需先 `reset`。 -/
def Env.step (e : Env) (a : Action) : IO StepResult := do
  let actJson := match a with
    | .discrete k => toJson k
    | .continuous xs => Json.arr (xs.map fun x => (match JsonNumber.fromFloat? x with
                                | .inr n => Json.num n
                                | .inl _ => Json.null))
  let r ← rpc e.child (Json.mkObj [("op", toJson "step"), ("action", actJson)])
  let obs ← IO.ofExcept (jsonFloats (← IO.ofExcept (r.getObjVal? "obs")))
  let reward ← IO.ofExcept (jsonFloat (← IO.ofExcept (r.getObjVal? "reward")))
  let term ← IO.ofExcept (r.getObjValAs? Bool "terminated")
  let trunc ← IO.ofExcept (r.getObjValAs? Bool "truncated")
  pure { obs := obs, reward := reward, terminated := term, truncated := trunc }

/-- 顯示目前畫面（`render_mode="human"` 時會開視窗）。 -/
def Env.render (e : Env) : IO Unit := do
  let _ ← rpc e.child (Json.mkObj [("op", toJson "render")])
  pure ()

/-- 關閉環境並等待子行程結束。 -/
def Env.close (e : Env) : IO Unit := do
  let _ ← rpc e.child (Json.mkObj [("op", toJson "close")])
  let _ ← e.child.wait
  pure ()

end World.Gym
