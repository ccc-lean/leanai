import GUI.Native
import Lean.Data.Json

/-! leanai-gui：在 Lean 中使用 Tauri 建立桌面視窗。

    - 頁面是 HTML 字串；可選擇指定資源目錄，其中的檔案透過 `leanaigui://` 提供。
    - 字串協定（`run`）：JS 送出 `"命令\t參數"`，handler 回傳字串。
    - JSON 協定（`runJson`）：JS 送出 `{"cmd":…,"arg":…}`，handler 回傳 JSON 值。
    - `background` 在背景執行緒執行長時間工作；`onMain` 把工作派送回主執行緒（例如更新 UI）。
    - `eval` 只能在主執行緒呼叫（handler、`onMain` 之中）。
    - 視窗必須由 `main` 直接開啟（Tauri 的事件迴圈需要主執行緒）。 -/

open Lean

namespace GUI

/-- 視窗描述。 -/
structure Window where
  title : String
  /-- 頁面內容（完整 HTML 文件）。 -/
  html : String
  /-- 資源目錄（空字串表示不提供）；例如 `"assets"` 會讓 `/style.css` 對應到 `assets/style.css`。 -/
  assets : String := ""

/-- 字串協定的處理函式：輸入 `命令` 與 `參數`，回傳字串。 -/
abbrev Handler := String → String → IO String

/-- JSON 協定的處理函式：輸入 `命令` 與 JSON 參數，回傳 JSON 值。 -/
abbrev JsonHandler := String → Json → IO Json

/-- 協定解析：`"命令\t參數"` → `(命令, 參數)`。參數本身可以含 tab。 -/
def parseMessage (msg : String) : String × String :=
  match msg.splitOn "\t" with
  | cmd :: rest => (cmd, "\t".intercalate rest)
  | [] => ("", "")

/-- 字串協定：開啟視窗並進入事件迴圈；視窗關閉後才回傳。 -/
def run (w : Window) (handler : Handler) : IO Unit :=
  GUI.Native.runNative w.title w.html w.assets fun msg => do
    let (cmd, arg) := parseMessage msg
    handler cmd arg

/-- JSON 協定：JS 以 `leanJson(cmd, arg)` 呼叫；handler 出錯時回傳 `{"error": 訊息}`。 -/
def runJson (w : Window) (handler : JsonHandler) : IO Unit :=
  GUI.Native.runNative w.title w.html w.assets fun msg => do
    match Json.parse msg with
    | .error e => return (Json.mkObj [("error", toJson s!"bad request: {e}")]).compress
    | .ok j =>
      let cmd := (j.getObjValAs? String "cmd").toOption.getD ""
      let arg := (j.getObjVal? "arg").toOption.getD Json.null
      try
        return (← handler cmd arg).compress
      catch e =>
        return (Json.mkObj [("error", toJson (toString e))]).compress

/-- 在目前視窗執行 JavaScript（只能在主執行緒呼叫）。 -/
def eval (js : String) : IO Unit := GUI.Native.evalNative js

/-- 把工作派送到主執行緒執行。可以從背景執行緒呼叫，用來安全地更新 UI。 -/
def onMain (act : IO Unit) : IO Unit := GUI.Native.dispatchNative act

/-- 在背景執行緒執行工作（不阻塞主執行緒與 UI）。例外會被忽略，需要回報請用 `onMain`。 -/
def background (act : IO Unit) : IO Unit := do
  let _ ← IO.asTask (prio := .dedicated) act
  pure ()

/-- 跳脫成 JavaScript 字串常值。 -/
def jsString (s : String) : String :=
  "'" ++ (s.replace "\\" "\\\\" |>.replace "'" "\\'" |>.replace "\n" "\\n" |>.replace "\r" "\\r") ++ "'"

/-- 頁面可用的 `leanCall(cmd, arg)`（字串協定）。 -/
def leanCallScript : String :=
  "async function leanCall(cmd, arg = '') {\n" ++
  "  return await window.__TAURI__.core.invoke('lean_call', { msg: cmd + '\\t' + arg });\n" ++
  "}\n"

/-- 頁面可用的 `leanJson(cmd, arg)`（JSON 協定）。 -/
def leanJsonScript : String :=
  "async function leanJson(cmd, arg = null) {\n" ++
  "  const text = await window.__TAURI__.core.invoke('lean_call', { msg: JSON.stringify({ cmd, arg }) });\n" ++
  "  return JSON.parse(text);\n" ++
  "}\n"

end GUI
