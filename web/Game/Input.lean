import Game.Core
import Lean.Data.Json

/-! # Game.Input：前端輸入的 JSON 協定（roadmap9 #3）

上行（瀏覽器 → 伺服器）的輸入事件：鍵盤、點擊、控制指令（暫停/重開/速度）。
編碼為 JSON 物件，欄位見 `InputEvent.encode`。下行的渲染幀在 `Game.Canvas`。
-/

namespace Game
open Lean

/-- 一則上行輸入事件。
    - `key`：鍵盤（瀏覽器 `KeyboardEvent.key` 原名，如 `"ArrowLeft"`、`"w"`）
    - `click`：canvas 上的點擊（遊戲邏輯座標，像素）
    - `cmd`：控制指令：`"restart"`、`"pause"`、`"slow"`、`"fast"` -/
inductive InputEvent where
  | key (name : String)
  | click (x y : Nat)
  | cmd (name : String)
  deriving BEq, DecidableEq, Repr

namespace InputEvent

/-- 編碼為上行的 JSON（`t` 欄位與渲染幀的 `"frame"` 區隔方向）。 -/
def encode : InputEvent → Json
  | .key name => Json.mkObj [("t", "input"), ("kind", "key"), ("key", name)]
  | .click x y => Json.mkObj [("t", "input"), ("kind", "click"),
      ("x", x), ("y", y)]
  | .cmd name => Json.mkObj [("t", "cmd"), ("cmd", name)]

/-- 解析上行文字（格式錯誤回 `none`，呼叫端忽略即可）。 -/
def parse? (s : String) : Option InputEvent := do
  let j ← (Json.parse s).toOption
  match (j.getObjValAs? String "t").toOption with
  | some "cmd" =>
    let c ← (j.getObjValAs? String "cmd").toOption
    return .cmd c
  | some "input" =>
    match (j.getObjValAs? String "kind").toOption with
    | some "key" =>
      let n ← (j.getObjValAs? String "key").toOption
      return .key n
    | some "click" =>
      let x ← (j.getObjValAs? Nat "x").toOption
      let y ← (j.getObjValAs? Nat "y").toOption
      return .click x y
    | _ => none
  | _ => none

end InputEvent
end Game
