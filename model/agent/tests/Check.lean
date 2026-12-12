import Agent
open Agent Lean

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def main : IO Unit := do
  let mut results : Array Bool := #[]

  -- Provider 表
  results := results.push (← check "Provider：nvidia = glm-5.3-flash"
    (Provider.nvidia.model == "z-ai/glm-5.3-flash" && Provider.nvidia.keyEnv == "NVIDIA_API_KEY"))
  results := results.push (← check "Provider：minimax = MiniMax-M3"
    (Provider.minimax.model == "MiniMax-M3" && Provider.minimax.keyEnv == "MINIMAX_API_KEY"))
  results := results.push (← check "Provider：未知名稱 = none" ((Provider.ofName? "gpt").isSome == false))

  -- 請求主體
  let p := Provider.nvidia
  let j := chatJson p #[⟨"system", "s"⟩, ⟨"user", "u"⟩] 512
  let okReq := (j.getObjVal? "model").toOption == some (Json.str "z-ai/glm-5.3-flash") &&
    ((j.getObjVal? "max_tokens").toOption == some (Json.num 512))
  results := results.push (← check "chatJson：model 與 max_tokens" okReq)

  -- 回應解析：OpenAI 風格
  let r1 := Json.parse r##"{"choices":[{"message":{"role":"assistant","content":"哈囉"}}]}"##
  match r1 with
  | .ok j => results := results.push (← check "extractContent：一般回應" ((extractContent j).toOption == some "哈囉"))
  | .error e => results := results.push (← check s!"extractContent 解析錯誤：{e}" false)

  -- 回應解析：content null（推理模型被截斷）→ 錯誤訊息應提到 max_tokens
  let r2 := Json.parse r##"{"choices":[{"message":{"role":"assistant","content":null,"reasoning_content":"thinking..."}}]}"##
  match r2 with
  | .ok j =>
    match extractContent j with
    | .error e => results := results.push (← check "extractContent：content null → 提示提高 max_tokens"
      (e.contains "max_tokens"))
    | .ok s => results := results.push (← check s!"extractContent：意外成功 {s.take 40}" false)
  | .error e => results := results.push (← check s!"r2 解析錯誤：{e}" false)

  -- MiniMax 錯誤格式（額度用罄 2056）
  let r3 := Json.parse r##"{"choices":null,"base_resp":{"status_code":2056,"status_msg":"已达到 Token Plan 用量上限"}}"##
  match r3 with
  | .ok j =>
    match extractContent j with
    | .error e => results := results.push (← check "extractContent：MiniMax base_resp 錯誤 → 顯示 status_msg"
      (e.contains "Token Plan"))
    | .ok s => results := results.push (← check s!"extractContent：意外成功 {s.take 40}" false)
  | .error e => results := results.push (← check s!"r3 解析錯誤：{e}" false)

  -- 工具呼叫解析
  let t1 := parseToolCall "我先看看目錄\n```agent-tool\n{\"name\": \"bash\", \"args\": {\"command\": \"ls -la\"}}\n```\n"
  results := results.push (← check "parseToolCall：圍欄 → bash 工具"
    (match t1 with
     | some (n, args) => n == "bash" &&
         ((args.getObjVal? "command").toOption == some (Json.str "ls -la"))
     | none => false))
  results := results.push (← check "parseToolCall：無圍欄 → none" (parseToolCall "最終回答" == none))
  results := results.push (← check "parseToolCall：壞 JSON → none"
    (parseToolCall "```agent-tool\n{not json}\n```" == none))

  -- clip 截斷
  let long := String.ofList ((List.range 10000).map (fun _ => 'a'))
  results := results.push (← check "clip：10000 字元截斷後 < 6100" ((clip long 6000).length < 6100))

  -- runTool：list_dir（唯讀，無需確認）
  let d ← runTool "list_dir" (Json.mkObj [("path", ".")])
  results := results.push (← check "runTool list_dir：可列出當前目錄" (d.contains "model"))

  -- 統一 API：以腳本化的假 LLM 測試代理迴圈（不需網路）
  let scripted (replies : Array String) : IO (Array ChatMsg → IO String) := do
    let i ← IO.mkRef 0
    pure fun _ => do
      let k ← i.get
      i.set (k + 1)
      pure (replies.getD k "（無更多回覆）")
  let toolReply (name : String) (args : String) : String :=
    "```agent-tool\n{\"name\": \"" ++ name ++ "\", \"args\": " ++ args ++ "}\n```"
  let base : Request := { prompt := "q", provider := Provider.nvidia }

  -- 唯讀工具 list_dir：不需確認，執行後回最終答案
  let r1 ← Agent.run { base with chat := some (← scripted #[toolReply "list_dir" "{\"path\": \".\"}", "完成"]) }
  results := results.push (← check "run：list_dir 後回最終答案" (r1.text == "完成"))
  results := results.push (← check "run：唯讀工具免確認 → allowed" (r1.tools.map (·.allowed) == #[true]))
  results := results.push (← check "run：history = system+user+assistant+tool+assistant"
    (r1.history.size == 5 && (r1.history.map (·.role)) == #["system", "user", "assistant", "user", "assistant"]))

  -- bash 預設拒絕（approve 預設 deny）：不執行、回報拒絕
  let r2 ← Agent.run { base with chat := some (← scripted #[toolReply "bash" "{\"command\": \"echo SHOULD_NOT_RUN\"}", "好的"]) }
  results := results.push (← check "run：預設拒絕 bash → allowed=false 且無結果"
    (r2.tools.map (·.allowed) == #[false] && r2.tools.map (·.result) == #[""]))

  -- bash 由呼叫端核准：實際執行並把結果記錄下來
  let r3 ← Agent.run { base with
    chat := some (← scripted #[toolReply "bash" "{\"command\": \"echo api-ok\"}", "done"])
    approve := fun name _ => pure (name == "bash") }
  let hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1
  results := results.push (← check "run：approve 回呼核准 bash → 執行結果含 api-ok"
    (r3.tools.size == 1 && (r3.tools.map (·.allowed)) == #[true] &&
     (match r3.tools[0]? with | some t => hasSub t.result "api-ok" | none => false)))

  -- 多輪：把 r1.history 傳入下一個請求，應延續對話而非重新開始
  let r4 ← Agent.run { base with history := r1.history, chat := some (← scripted #["第二輪"]) }
  results := results.push (← check "run：history 延續（含前一輪的 user 訊息）"
    (r4.history.size == r1.history.size + 2 && r4.text == "第二輪"))

  -- handleJson：缺 prompt → ok=false，不發出網路請求
  let j1 ← handleJson (Json.mkObj [])
  results := results.push (← check "handleJson：缺 prompt → ok=false"
    ((j1.getObjValAs? Bool "ok").toOption == some false))

  -- handleJson：history 格式錯誤 → ok=false
  let j2 ← handleJson (Json.mkObj [("prompt", toJson "hi"), ("history", toJson "oops")])
  results := results.push (← check "handleJson：history 非陣列 → ok=false"
    ((j2.getObjValAs? Bool "ok").toOption == some false))

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
