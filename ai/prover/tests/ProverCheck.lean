import Prover

/-! # Prover 離線測試（mock provider，不需金鑰/網路）

執行（在 leanai 根目錄）：

```bash
LLM_PROVER_PROVIDER=mock \
LLM_PROVER_MOCK_FILE=ai/prover/tests/mock-responses.txt \
lake env lean ai/prover/tests/ProverCheck.lean
```

mock 回應依序消耗（見 mock-responses.txt）：
1. 成功案例（p ∧ q）
2. 失敗後修正成功（a + b = b + a，先 `exact rfl` 失敗再回餵錯誤）
3. 禁止關鍵字拒絕後成功（先 `sorry` 被擋，再 `exact hp`）
4. 未證完回溯後成功（先只證一半，狀態還原，再完整證明） -/

open Prover

/-! ## 純函數檢查 -/

-- extractCode：優先 lean 區塊
#guard extractCode "說明\n```lean\nexact hp\n```\n尾" == "exact hp"
#guard extractCode "```\nexact hp\n```" == "exact hp"
#guard extractCode "```Lean\nexact hp\n```" == "exact hp"
#guard extractCode "exact hp" == "exact hp"
#guard extractCode "```python\nprint(1)\n```\n```lean\nexact hp\n```" == "exact hp"

-- findForbidden：完整 token 比對，註解/字串不誤傷
#guard findForbidden "exact hp" == none
#guard findForbidden "sorry" == some "sorry"
#guard findForbidden "exact sorryAx" == some "sorryAx"
#guard findForbidden "exact Lean.ofReduceBool" == some "ofReduceBool"
#guard findForbidden "have sorryFree := hp" == none
#guard findForbidden "-- sorry 在註解裡\nexact hp" == none
#guard findForbidden "/- admit -/ exact hp" == none
#guard findForbidden "have h : True := by trivial\n-- native_decide\ntrivial" == none

-- Provider 重用 ai/agent 的定義
#guard Agent.Provider.nvidia.model == "z-ai/glm-5.3-flash"
#guard Agent.Provider.nvidia.keyEnv == "NVIDIA_API_KEY"
#guard Agent.Provider.minimax.model == "MiniMax-M3"
#guard (Agent.Provider.ofName? "nvidia").isSome
#guard (Agent.Provider.ofName? "minimax").isSome
#guard (Agent.Provider.ofName? "anthropic").isSome
#guard (Agent.Provider.ofName? "nope").isNone
#guard (({ provider := none } : Config).isMock)

/-! ## 定理檢索（純評分/排序） -/

-- tokenize：camelCase 拆分 + 小寫 + 去重
#guard tokenize "Nat.addComm prime" == ["nat", "add", "comm", "prime"]
#guard nameTokens "Minilib.NumberTheory.bertrand" ==
  ["minilib", "number", "theory", "bertrand"]

-- 常數重疊是最強訊號：談 Prime 的定理排在泛用定理之前
private def declBertrand : DeclInfo :=
  { name := "Minilib.NumberTheory.bertrand",
    statement := "exists p, Prime p and n < p",
    consts := ["Minilib.NumberTheory.Prime"] }
private def declAddComm : DeclInfo :=
  { name := "Nat.add_comm", statement := "a + b = b + a",
    consts := ["Nat.add"] }
private def declUnrelated : DeclInfo :=
  { name := "List.reverse_reverse", statement := "reverse (reverse xs) = xs",
    consts := ["List.reverse"] }

#guard (rankDecls ["Minilib.NumberTheory.Prime"] ["prime", "exists"]
  [declAddComm, declUnrelated, declBertrand] 2).map (·.1.name) ==
  ["Minilib.NumberTheory.bertrand"]
#guard scoreDecl ["Minilib.NumberTheory.Prime"] ["prime"] declBertrand >
  scoreDecl ["Minilib.NumberTheory.Prime"] ["prime"] declAddComm
-- topK=0 / 無重疊 → 空
#guard rankDecls ["X"] ["zzz"] [declBertrand] 0 == []
#guard formatRetrieved [] == ""
#guard (formatRetrieved [declBertrand]).startsWith "\n\n目前環境中可能相關的定理"

/-! ## 寫回（純函數 + IO） -/

-- 行首 llm_prove 替換，縮排對齊
#guard applyWriteBack "example : True := by\n  llm_prove\n" 23 32 "trivial" ==
  some "example : True := by\n  trivial\n"
#guard applyWriteBack "example : True := by\n  llm_prove 5\n" 23 34
    "constructor\n· exact hp" ==
  some "example : True := by\n  constructor\n  · exact hp\n"
-- 行內呼叫不寫回（避免破壞版面）
#guard applyWriteBack "example : True := by llm_prove\n" 21 30 "trivial" == none
-- span 內容不符不寫回
#guard applyWriteBack "example : True := by\n  trivial\n" 23 30 "trivial" == none

#eval show IO Unit from do
  let path := "/tmp/prover-writeback-test.lean"
  IO.FS.writeFile path "example : True := by\n  llm_prove\n"
  let (ok, msg) ← writeBackToFile path 23 32 "trivial"
  if !ok then throw (IO.userError msg)
  let content ← IO.FS.readFile path
  let bak ← IO.FS.readFile (path ++ ".bak")
  if content != "example : True := by\n  trivial\n" then
    throw (IO.userError s!"writeback content mismatch: {content}")
  if bak != "example : True := by\n  llm_prove\n" then
    throw (IO.userError "writeback .bak mismatch")
  IO.println "writeback IO test: PASS"

/-! ## llm_prove 迴圈（mock 佇列依序消耗） -/

-- 1. 成功
example (p q : Prop) (hp : p) (hq : q) : p ∧ q := by
  llm_prove

-- 2. 失敗（exact rfl）→ 錯誤回餵 → 修正成功
example (a b : Nat) : a + b = b + a := by
  llm_prove

-- 3. 禁止關鍵字（sorry）被拒 → 下一輪成功
example (p : Prop) (hp : p) : p := by
  llm_prove

-- 4. 只證一半（未證完）→ 狀態回溯 → 完整證明成功
example (p q : Prop) (hp : p) (hq : q) : p ∧ q := by
  llm_prove 5

#eval IO.println "ProverCheck: ALL PASS"
