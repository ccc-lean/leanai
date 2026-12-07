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
  results := results.push (← check "runTool list_dir：可列出當前目錄" (d.contains "agent"))

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
