import Lean
import Prover.Provider
import Prover.Retrieve
import Prover.WriteBack

/-! # `llm_prove`：LLM 輔助證明 tactic

用法：

```lean
import Prover

example (p q : Prop) (hp : p) (hq : q) : p ∧ q := by
  llm_prove          -- 最多 3 輪
example (a b : Nat) : a + b = b + a := by
  llm_prove 5        -- 最多 5 輪
```

每輪把目前 goal（`ppGoal`，含 local context）送給 LLM，取出回應中的
第一個 ```lean 程式碼區塊，檢查禁止關鍵字後在 elaborator 中實際執行；
失敗（語法錯誤、tactic 錯誤、或未證完）會還原狀態，並把錯誤訊息回餵
給 LLM 修正，直到成功或達輪數上限。

供應商與金鑰由環境變數設定，見 `Prover.Provider`。

**安全警告**：LLM 產生的 tactic 會在 elaborator 中以你的權限執行。
禁止關鍵字檢查只是防呆（擋 `sorry` 類作弊），**不是沙箱**——
tactic 理論上能做任意 IO。只在你信任模型與 endpoint 時使用，
且永遠檢查最終證明（成功時會印出所用的 tactic）。 -/

namespace Prover
open Lean Elab Tactic

/-- 給 LLM 的系統提示。 -/
def systemPrompt : String :=
  "你是 Lean 4 證明專家。使用者會給你一個證明目標（goal state，含 local context）。" ++
  "請只輸出一段 tactic 序列，放在一個 ```lean 程式碼區塊中，不要附解釋。" ++
  "只能使用 Lean core 與目前環境中已 import 的定義/定理，不要假設 Mathlib 存在。" ++
  "不可使用 sorry、admit、axiom、native_decide。" ++
  "tactic 序列必須把所有目標全部證完。"

/-- 從回應中取出第一個程式碼區塊：優先 ```lean，其次任意 ``` 區塊，
都沒有時回傳整段文字（trim 後）。 -/
def extractCode (s : String) : String :=
  let afterFence (marker : String) : Option String :=
    match s.splitOn marker with
    | _ :: rest :: _ => some ((rest.splitOn "```").head!.trimAscii.toString)
    | _ => none
  match afterFence "```lean" with
  | some code => code
  | none =>
    match afterFence "```" with
    | some code =>
      -- 區塊第一行可能是語言標記（如 Lean、lean4），去掉它
      match code.splitOn "\n" with
      | first :: rest =>
        if first.trimAscii.toString.toLower == "lean" || first.trimAscii.toString.toLower == "lean4"
        then (String.intercalate "\n" rest).trimAscii.toString
        else code
      | [] => code
    | none => s.trimAscii.toString

/-- 禁止出現在 LLM tactic 中的識別字（作弊與逃逸手段）。
注意：這是防呆清單，不是沙箱（見檔頭安全警告）。 -/
def forbiddenIdents : List String :=
  ["sorry", "admit", "axiom", "native_decide", "sorryAx", "ofReduceBool",
   "run_tac", "unsafe", "implemented_by", "extern"]

/-- 移除字串字面值與註解（`--` 行註解、`/- -/` 巢狀區塊註解），
避免禁止字檢查誤傷註解/字串中的文字。 -/
def stripCommentsAndStrings (s : String) : String := Id.run do
  let cs := s.toList.toArray
  let n := cs.size
  let mut out : Array Char := #[]
  let mut i := 0
  let mut blockDepth := 0
  while i < n do
    let c := cs[i]!
    let next := if i + 1 < n then cs[i + 1]! else ' '
    if blockDepth > 0 then
      if c == '/' && next == '-' then
        blockDepth := blockDepth + 1; i := i + 2
      else if c == '-' && next == '/' then
        blockDepth := blockDepth - 1; i := i + 2
      else
        i := i + 1
    else if c == '/' && next == '-' then
      blockDepth := 1; i := i + 2
    else if c == '-' && next == '-' then
      -- 行註解：跳到換行
      while i < n && cs[i]! != '\n' do i := i + 1
    else if c == '"' then
      -- 字串：跳到未跳脫的結束引號
      i := i + 1
      while i < n && cs[i]! != '"' do
        if cs[i]! == '\\' then i := i + 1
        i := i + 1
      i := i + 1
      out := out.push ' '
    else
      out := out.push c
      i := i + 1
  return String.ofList out.toList

/-- 識別字字元（含命名空間點與 prime）。 -/
private def isIdentChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '.' || c == '\''

/-- 找出程式碼中第一個禁止識別字（以完整 token 比對，
`sorryFree` 不會誤判；`Lean.sorryAx` 的最後一段也會被檢查）。 -/
def findForbidden (code : String) : Option String :=
  let cleaned := stripCommentsAndStrings code
  let tokens := (cleaned.split (fun c => !isIdentChar c)).map (·.toString)
    |>.filter (fun t => !t.isEmpty)
  tokens.findSome? fun tok =>
    let last := (tok.splitOn ".").getLast!
    if forbiddenIdents.contains tok then some tok
    else if forbiddenIdents.contains last then some last
    else none

/-- 嘗試執行一段 tactic 序列。成功（且所有目標證完）回傳 `.ok`；
失敗則還原 elaborator 狀態並回傳錯誤訊息。 -/
def tryTactic (code : String) : TacticM (Except String Unit) := do
  if let some w := findForbidden code then
    return .error s!"程式碼包含禁止的關鍵字：{w}"
  if code.trimAscii.isEmpty then
    return .error "LLM 回應中沒有 tactic 程式碼"
  -- 把 tactic 序列包成 `by` 區塊解析，再取出其中的 tacticSeq 節點執行。
  -- 每行加兩格縮排，保留相對縮排（· 焦點、巢狀 by 等）。
  let body := "by\n" ++ String.intercalate "\n"
    ((code.splitOn "\n").map (fun l => "  " ++ l))
  match Lean.Parser.runParserCategory (← getEnv) `term body with
  | .error e => return .error s!"語法錯誤：{e}"
  | .ok stx =>
    if stx.getNumArgs < 2 then
      return .error "無法解析 tactic 序列（by 區塊結構異常）"
    let saved ← saveState
    try
      withoutRecover do
        evalTacticSeq (stx.getArg 1)
        let goals ← getGoals
        unless goals.isEmpty do
          let rest ← goals.mapM fun g => do
            return toString (← Lean.Meta.ppGoal g)
          throwError "tactic 執行後仍有 {goals.length} 個未證完的目標：\n\
            {String.intercalate "\n---\n" rest}"
      return .ok ()
    catch e =>
      saved.restore
      return .error (← e.toMessageData.toString)

/-- 寫回資訊：(檔案路徑, span 起始 byte, span 結束 byte)。 -/
abbrev WriteBackInfo := Option (String × Nat × Nat)

/-- 多輪修正迴圈：每輪把目標（檢索到的相關定理、與上一輪的
程式碼+錯誤）交給 LLM，再執行它的回答。成功且開啟寫回時，
把 tactic 替換回原始檔。 -/

partial def proveLoop (cfg : Config) (maxRounds : Nat)
    (wb : WriteBackInfo := none) : TacticM Unit := do
  -- 檢索只做一次（goal 不隨輪次改變；失敗回饋另行附上）
  let retrieved ← try retrieve cfg.topK catch _ => pure []
  let retrievedStr := formatRetrieved retrieved
  let ns ← getCurrNamespace
  let nsStr := if ns.isAnonymous then ""
    else s!"\n目前 namespace：{ns}（引用定理可用相對名稱）"
  let rec loop (round : Nat) (feedback : String) : TacticM Unit := do
    if round > maxRounds then
      throwError "llm_prove：已達最大輪數（{maxRounds}），仍未找到證明。\
        最後一次失敗：\n{feedback}"
    let goalStr := toString (← Lean.Meta.ppGoal (← getMainGoal))
    let prompt :=
      s!"目前的證明目標：\n{goalStr}{nsStr}{retrievedStr}\n\n請輸出能證明此目標的 Lean 4 tactic 序列。" ++
      (if feedback.isEmpty then ""
       else s!"\n\n上一次嘗試失敗：\n{feedback}\n請修正後重新輸出。")
    let raw ← ask cfg systemPrompt prompt
    let code := extractCode raw
    match ← tryTactic code with
    | .ok _ =>
      logInfo m!"llm_prove 成功（第 {round} 輪），使用的 tactic：\n{code}"
      if cfg.writeBack then
        match wb with
        | some (path, start, stop) =>
          let (_ok, msg) ← writeBackToFile path start stop code
          logInfo m!"llm_prove {msg}"
        | none =>
          logInfo m!"llm_prove 寫回跳過：無法取得原始檔位置"
    | .error err =>
      let fb := s!"tactic：\n{code}\n錯誤：\n{err.take 2000}"
      logInfo m!"llm_prove 第 {round} 輪失敗：\n{fb}"
      loop (round + 1) fb
  loop 1 ""

/-- `llm_prove`：由 LLM 產生證明，預設最多嘗試 3 輪。
`llm_prove 5` 指定輪數。供應商設定見 `Prover.Provider`（環境變數）。 -/
elab "llm_prove" n:(num)? : tactic => do
  let rounds := match n with
    | some s => s.getNat
    | none => 3
  let cfg ← resolveConfig
  let stx ← getRef
  let fileName ← getFileName
  let wb : WriteBackInfo := match stx.getPos?, stx.getTailPos? with
    | some start, some stop => some (fileName, start.byteIdx, stop.byteIdx)
    | _, _ => none
  proveLoop cfg rounds wb

end Prover
