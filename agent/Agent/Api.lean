import Web
import Lean.Data.Json
import Agent.LLM
import Agent.Tools

/-! # 統一代理 API（CLI 與其他程式共用的唯一入口）

所有前端都經由這裡的 `Agent.run`：

- `lake exe agent` 的 REPL／單次模式（`Agent/Cli.lean`）
- `lake exe agent --jsonl` 的 stdin/stdout JSON Lines 協定（`Agent.handleJson`）
- 其他 Lean 程式：`import Agent` 後直接呼叫 `Agent.run`

設計重點：
- 工具確認由呼叫端決定（`Request.approve` 回呼）；只有非唯讀工具（`bash`、`write_file`）會問。
- 進度以 `Request.onEvent` 通知，不直接印到終端機，因此 API 本身沒有 I/O 副作用以外的輸出。
- `Request.chat` 可替換 LLM 呼叫（測試時用假的模型，不需網路）。
- `Response.history` 可原封不動傳回下一次 `Request.history`，即可做多輪對話。 -/

namespace Agent
open Lean Web

/-- 系統提示：說明角色與工具呼叫格式。 -/
def systemPrompt : String := r##"你是 leanai 專案中的程式助理（類似 Claude Code / opencode），工作在使用者的儲存庫裡。
你可以使用下列工具：

- bash：執行 shell 指令。args: {"command": "ls -la"}
- read_file：讀取文字檔。args: {"path": "src/main.py"}
- write_file：寫入（覆蓋）文字檔。args: {"path": "a.txt", "content": "..."}
- list_dir：列出目錄內容。args: {"path": "."}

呼叫方式：在回覆中輸出**一段**（只能一段）下列格式的圍欄：

```agent-tool
{"name": "bash", "args": {"command": "ls -la"}}
```

規則：
- 一次只呼叫一個工具；工具結果會在下則訊息回給你，屆時再繼續。
- 任務完成時直接輸出最終回答，不要呼叫工具。
- 指令假設在儲存庫根目錄執行。
- 用使用者的語言回答，回答精簡。"##

/-- 從模型回覆中解析 ```agent-tool 圍欄；沒有或格式錯誤回傳 none。 -/
def parseToolCall (reply : String) : Option (String × Json) := do
  let parts := reply.splitOn "```agent-tool"
  if parts.length < 2 then none
  else
    let body := (parts.getD 1 "").splitOn "```"
    match body.head? with
    | none => none
    | some b =>
      match Json.parse (Web.trimStr b) with
      | .ok j => do
        let name ← (j.getObjVal? "name").toOption >>= (fun v => (v.getStr?).toOption)
        let args := (j.getObjVal? "args").toOption.getD (Json.mkObj [])
        some (name, args)
      | .error _ => none

/-- 需要確認才能執行的工具（唯讀工具不需要）。 -/
def needsConfirm (name : String) : Bool :=
  !(name == "read_file" || name == "list_dir")

/-- 進度事件（供呼叫端顯示或記錄）。 -/
inductive Event where
  /-- 工具已執行：名稱、摘要描述、結果。 -/
  | toolRun (name desc result : String)
  /-- 使用者（呼叫端）拒絕了工具呼叫。 -/
  | toolDenied (name desc : String)

/-- 一次工具呼叫的紀錄。 -/
structure ToolRecord where
  name : String
  args : Json
  allowed : Bool
  result : String   -- 未允許時為空字串

/-- 一個代理回合的請求。 -/
structure Request where
  /-- 使用者本回合的問題。 -/
  prompt : String
  provider : Provider
  /-- 先前回合的完整訊息（取自上一個 `Response.history`）；空陣列表示新對話。 -/
  history : Array ChatMsg := #[]
  maxTurns : Nat := 10
  /-- 工具確認回呼：參數為工具名與參數 JSON，回傳 true 表示允許。預設拒絕。 -/
  approve : String → Json → IO Bool := fun _ _ => pure false
  /-- 進度回呼。預設忽略。 -/
  onEvent : Event → IO Unit := fun _ => pure ()
  /-- 替換 LLM 呼叫（測試或自訂後端用）；none 時使用 `chatComplete provider`。 -/
  chat : Option (Array ChatMsg → IO String) := none

/-- 一個代理回合的結果。 -/
structure Response where
  /-- 最終回答文字。 -/
  text : String
  /-- 完整訊息紀錄（含 system），可作為下一次 `Request.history`。 -/
  history : Array ChatMsg
  /-- 本回合所有工具呼叫。 -/
  tools : Array ToolRecord

/-- 允許所有工具（等同 `-y`）。 -/
def approveAll : String → Json → IO Bool := fun _ _ => pure true

/-- 執行一個代理回合：送出 → 模型回覆 → 若含工具呼叫則確認並執行 → 結果回餵 → 重複，
直到模型給出不含工具呼叫的最終回答（或達 `maxTurns`）。 -/
partial def run (req : Request) : IO Response := do
  let call := req.chat.getD (chatComplete req.provider)
  let start : Array ChatMsg :=
    if req.history.isEmpty then #[⟨"system", systemPrompt⟩] else req.history
  let msgs ← IO.mkRef (start.push ⟨"user", req.prompt⟩)
  let tools ← IO.mkRef (#[] : Array ToolRecord)
  let rec loop (turn : Nat) : IO String := do
    let reply ← call (← msgs.get)
    match parseToolCall reply with
    | none =>
      msgs.modify (·.push ⟨"assistant", reply⟩)
      return reply
    | some (name, args) =>
      msgs.modify (·.push ⟨"assistant", reply⟩)
      if turn ≥ req.maxTurns then
        return "（已達工具呼叫輪數上限，停止執行）\n" ++ reply
      let desc := s!"[{name}] {(Json.compress args).take 120}"
      let allowed ← if needsConfirm name then req.approve name args else pure true
      if allowed then
        let result ← runTool name args
        req.onEvent (.toolRun name desc result)
        tools.modify (·.push { name := name, args := args, allowed := true, result := result })
        msgs.modify (·.push ⟨"user", s!"[tool: {name}]\n{result}"⟩)
      else
        req.onEvent (.toolDenied name desc)
        tools.modify (·.push { name := name, args := args, allowed := false, result := "" })
        msgs.modify (·.push ⟨"user", "使用者拒絕了這次工具呼叫；請改用其他方式或直接回答。"⟩)
      loop (turn + 1)
  let text ← loop 0
  let h ← msgs.get
  let t ← tools.get
  pure { text := text, history := h, tools := t }

/-! ## JSON 協定（給其他語言經由子行程呼叫）

請求（一行一個 JSON 物件）：
`{"prompt": "...", "provider": "nvidia|minimax"?, "model": "..."?, "auto": false?,
  "history": [{"role": "...", "content": "..."}]?}`

回應（一行一個 JSON 物件）：
`{"ok": true, "text": "...", "history": [...], "tools": [{"name","args","allowed","result"}]}`
或 `{"ok": false, "error": "..."}`。

`auto` 為 false 時，需要確認的工具一律拒絕（JSON 模式沒有互動提問）。 -/

def msgToJson (m : ChatMsg) : Json :=
  Json.mkObj [("role", toJson m.role), ("content", toJson m.content)]

def msgFromJson (j : Json) : Except String ChatMsg := do
  let role ← j.getObjValAs? String "role"
  let content ← j.getObjValAs? String "content"
  pure ⟨role, content⟩

def toolToJson (t : ToolRecord) : Json :=
  Json.mkObj [("name", toJson t.name), ("args", t.args),
              ("allowed", toJson t.allowed), ("result", toJson t.result)]

/-- 處理一則 JSON 請求；錯誤以 `{"ok": false, ...}` 回傳，不拋出例外。 -/
def handleJson (j : Json) (defProv defModel : Option String := none)
    (defAuto : Bool := false) : IO Json := do
  try
    let prompt ← match j.getObjValAs? String "prompt" with
      | .ok s => pure s
      | .error _ => throw (IO.userError "缺少 prompt（字串）")
    let provArg := (j.getObjValAs? String "provider").toOption <|> defProv
    let modelArg := (j.getObjValAs? String "model").toOption <|> defModel
    let auto := (j.getObjValAs? Bool "auto").toOption.getD defAuto
    let history ← match j.getObjVal? "history" with
      | .ok (.arr xs) =>
        match xs.mapM msgFromJson with
        | .ok ms => pure ms
        | .error e => throw (IO.userError s!"history 格式錯誤：{e}")
      | .ok _ => throw (IO.userError "history 必須是陣列")
      | .error _ => pure #[]
    let p ← resolveProvider provArg modelArg
    let res ← run { prompt := prompt, provider := p, history := history,
                    approve := fun _ _ => pure auto }
    pure <| Json.mkObj [
      ("ok", toJson true),
      ("text", toJson res.text),
      ("history", Json.arr (res.history.map msgToJson)),
      ("tools", Json.arr (res.tools.map toolToJson))]
  catch e =>
    pure <| Json.mkObj [("ok", toJson false), ("error", toJson (toString e))]

end Agent
