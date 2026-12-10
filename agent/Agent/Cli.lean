import Web
import Agent.LLM
import Agent.Tools
import Agent.Api

/-! # 命令列前端

只負責終端機互動：REPL、單次模式、工具確認提問、顯示進度。
代理迴圈與協定都在 `Agent.Api`；`--jsonl` 模式則把 stdin 的 JSON 請求
逐行轉給 `Agent.handleJson`。 -/

namespace Agent
open Lean Web

/-- y/N 確認（auto = true 時直接允許）。 -/
def confirm (auto : Bool) (desc : String) : IO Bool := do
  if auto then return true
  IO.print s!"  允許 {desc}？(y/N) "
  let line := Web.trimStr (← (← IO.getStdin).getLine)
  pure (line.toLower == "y")

/-- CLI 的工具確認：自動核准，或在終端機詢問。 -/
def cliApprove (auto : Bool) : String → Json → IO Bool := fun name args =>
  confirm auto s!"[{name}] {(Json.compress args).take 120}"

/-- CLI 的進度顯示。 -/
def cliEvent : Event → IO Unit
  | .toolRun _ desc result => do
    IO.println s!"🔧 {desc}"
    IO.println ("   → " ++ (result.take 160).toString ++ (if result.length > 160 then "…" else ""))
  | .toolDenied _ _ => IO.println "🚫 已拒絕"

/-- 以 CLI 設定呼叫統一 API。 -/
def ask (p : Provider) (auto : Bool) (hist : Array ChatMsg) (q : String) : IO Response :=
  Agent.run { prompt := q, provider := p, history := hist,
              approve := cliApprove auto, onEvent := cliEvent }

/-- 互動式 REPL：`/help` `/reset` `/exit`。 -/
partial def repl (p : Provider) (auto : Bool) : IO Unit := do
  let hist ← IO.mkRef (#[] : Array ChatMsg)
  IO.println s!"agent（{p.name} / {p.model}）— 輸入問題開始；/help /reset /exit"
  let rec loop : IO Unit := do
    IO.print "agent> "
    let raw ← (← IO.getStdin).getLine
    if raw.isEmpty then return   -- EOF（Ctrl-D）
    let line := Web.trimStr raw
    match line with
    | "" => loop
    | "/exit" | "/quit" => pure ()
    | "/reset" => hist.set #[]; IO.println "（對話已清除）"; loop
    | "/help" =>
      IO.println "/reset 清除對話、/exit 結束；直接輸入問題即可。"
      loop
    | q =>
      try
        let res ← ask p auto (← hist.get) q
        hist.set res.history
        IO.println res.text
      catch e => IO.println s!"錯誤：{e}"
      loop
  loop

/-- 單次模式：回答一個問題（仍可使用工具）。 -/
def oneShot (p : Provider) (auto : Bool) (q : String) : IO Unit := do
  let res ← ask p auto #[] q
  IO.println res.text

/-- JSON Lines 模式：每行一個請求，每行一個回應（見 `Agent.handleJson`）。
EOF 時結束。進度不輸出，只放在回應的 `tools` 欄位。 -/
partial def jsonlLoop (provArg modelArg : Option String) (auto : Bool) : IO Unit := do
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  let raw ← stdin.getLine
  if raw.isEmpty then return
  let line := Web.trimStr raw
  unless line.isEmpty do
    let out ← match Json.parse line with
      | .ok j => handleJson j provArg modelArg auto
      | .error e => pure (Json.mkObj [("ok", toJson false),
                                      ("error", toJson s!"JSON 解析失敗：{e}")])
    stdout.putStrLn (Json.compress out)
    stdout.flush
  jsonlLoop provArg modelArg auto

end Agent
