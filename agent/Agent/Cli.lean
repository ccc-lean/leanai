import LeanWeb
import Agent.LLM
import Agent.Tools

/-! # 代理迴圈（類似 Claude Code / opencode 的核心）

流程：送出對話 → 模型回覆 → 若含工具呼叫（```agent-tool 圍欄）→ 確認並執行 →
把結果餵回 → 重複，直到模型給出不含工具呼叫的最終回答（或達輪數上限）。

`bash` 與 `write_file` 需要使用者確認（`-y` 或 `AGENT_AUTO_APPROVE=1` 可略過）；
唯讀工具（`read_file`、`list_dir`）不需確認。 -/

namespace Agent
open Lean LeanWeb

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
      match Json.parse (LeanWeb.trimStr b) with
      | .ok j => do
        let name ← (j.getObjVal? "name").toOption >>= (fun v => (v.getStr?).toOption)
        let args := (j.getObjVal? "args").toOption.getD (Json.mkObj [])
        some (name, args)
      | .error _ => none

/-- 需要使用者確認的工具。 -/
def needsConfirm (name : String) : Bool :=
  !(name == "read_file" || name == "list_dir")

/-- y/N 確認（auto = true 時直接允許）。 -/
def confirm (auto : Bool) (desc : String) : IO Bool := do
  if auto then return true
  IO.print s!"  允許 {desc}？(y/N) "
  let line := LeanWeb.trimStr (← (← IO.getStdin).getLine)
  pure (line.toLower == "y")

/-- 一個代理回合：重複「送出 → 工具 → 結果」直到最終回答。 -/
partial def agentTurn (p : Provider) (msgs : IO.Ref (Array ChatMsg))
    (auto : Bool) (maxTurns : Nat := 10) : IO String := do
  let rec loop (turn : Nat) : IO String := do
    let ms ← msgs.get
    let reply ← chatComplete p ms
    match parseToolCall reply with
    | none =>
      msgs.modify (·.push ⟨"assistant", reply⟩)
      return reply
    | some (name, args) =>
      msgs.modify (·.push ⟨"assistant", reply⟩)
      if turn ≥ maxTurns then
        return "（已達工具呼叫輪數上限，停止執行）\n" ++ reply
      let desc := s!"[{name}] {(Json.compress args).take 120}"
      let allowed ← if needsConfirm name then confirm auto desc else pure true
      if allowed then
        let result ← runTool name args
        IO.println s!"🔧 {desc}"
        IO.println ("   → " ++ (result.take 160).toString ++ (if result.length > 160 then "…" else ""))
        msgs.modify (·.push ⟨"user", s!"[tool: {name}]\n{result}"⟩)
        loop (turn + 1)
      else
        IO.println "🚫 已拒絕"
        msgs.modify (·.push ⟨"user", "使用者拒絕了這次工具呼叫；請改用其他方式或直接回答。"⟩)
        loop (turn + 1)
  loop 0

/-- 互動式 REPL：`/help` `/reset` `/exit`。 -/
partial def repl (p : Provider) (auto : Bool) : IO Unit := do
  let sys : ChatMsg := ⟨"system", systemPrompt⟩
  let msgs ← IO.mkRef #[sys]
  IO.println s!"agent（{p.name} / {p.model}）— 輸入問題開始；/help /reset /exit"
  let rec loop : IO Unit := do
    IO.print "agent> "
    let raw ← (← IO.getStdin).getLine
    let line := LeanWeb.trimStr raw
    match line with
    | "" => loop
    | "/exit" | "/quit" => pure ()
    | "/reset" => msgs.set #[sys]; IO.println "（對話已清除）"; loop
    | "/help" =>
      IO.println "/reset 清除對話、/exit 結束；直接輸入問題即可。"
      loop
    | q =>
      msgs.modify (·.push ⟨"user", q⟩)
      try
        let ans ← agentTurn p msgs auto
        IO.println ans
      catch e => IO.println s!"錯誤：{e}"
      loop
  loop

/-- 單次模式：回答一個問題（仍可使用工具）。 -/
def oneShot (p : Provider) (auto : Bool) (q : String) : IO Unit := do
  let msgs ← IO.mkRef #[⟨"system", systemPrompt⟩, ⟨"user", q⟩]
  let ans ← agentTurn p msgs auto
  IO.println ans

end Agent
