import Lean

/-! # 定理檢索：從目前環境找與 goal 相關的定理，塞進 prompt

`llm_prove` 原本只把 goal 送給 LLM，模型不知道環境（leanai /
lean-minilib / core）裡有哪些定理可用。本模組在 elaborator 內遍歷
`Environment` 的所有 theorem 宣告，依相關性排序取 top-k，把
「名稱 : 陳述」附進 prompt。

評分（純函數 `scoreDecl`，可單元測試）：

- goal 型別（含 local context）出現的常數 ∩ 定理型別的常數：每個 10 分
  （最強訊號：定理談的是同一個定義/運算）
- 定理名稱 token ∩ goal 文字 token：每個 4 分
- 定理陳述 token ∩ goal 文字 token：每個 1 分

效能：先以常數+名稱評分（不 pretty-print），取前 4k 名才
pretty-print 陳述再以陳述 token 重評，避免對上萬個定理逐一 pp。
`LLM_PROVER_TOPK=0` 可停用檢索（預設 12）。 -/

namespace Prover
open Lean Elab Tactic

/-- 一個候選宣告的檢索資訊。 -/
structure DeclInfo where
  name : String
  /-- pretty-print 後的型別陳述（第一階段評分時為空字串）。 -/
  statement : String := ""
  /-- 型別中出現的常數名（完整名稱字串）。 -/
  consts : List String := []
deriving Repr, Inhabited

/-- 拆 camelCase：`sumToN` → `["sum", "To", "N"]`。 -/
def splitCamel (s : String) : List String :=
  let rec go (cs : List Char) (cur : List Char) (acc : List String) : List String :=
    match cs with
    | [] => (String.ofList cur.reverse) :: acc |>.reverse
    | c :: rest =>
      if c.isUpper && !cur.isEmpty && !(cur.head!.isUpper) then
        go rest [c] ((String.ofList cur.reverse) :: acc)
      else
        go rest (c :: cur) acc
  (go s.toList [] []).filter (fun t => !t.isEmpty)

/-- 文字 token 化：小寫、依非英數字切分、再拆 camelCase，去重。 -/
def tokenize (s : String) : List String :=
  let parts : List String :=
    ((s.split (fun c => !c.isAlphanum)).toList.map (·.toString)).filter
      (fun t => !t.isEmpty)
  let toks : List String := (parts.flatMap splitCamel).map String.toLower
  toks.eraseDups

/-- 名稱 token：依 `.`/`_` 切分後 token 化。 -/
def nameTokens (name : String) : List String :=
  tokenize (name.replace "_" " ")

/-- 不具鑑別力的常數（幾乎每個 goal 都出現），評分時忽略。 -/
def stopConsts : List String :=
  ["Eq", "Ne", "And", "Or", "Not", "Iff", "Exists", "True", "False",
   "Nat", "Int", "Prop", "Sort", "Type", "Bool", "List", "Option",
   "Prod", "Sum", "Subtype", "Decidable", "instOfNat", "OfNat.ofNat",
   "HAdd.hAdd", "HSub.hSub", "HMul.hMul", "HDiv.hDiv", "Neg.neg",
   "LE.le", "LT.lt", "Nat.add", "Nat.mul", "Nat.sub", "Nat.le", "Nat.lt"]

/-- 不具鑑別力的 token。 -/
def stopTokens : List String :=
  ["the", "a", "an", "forall", "fun", "let", "in", "of", "to", "is",
   "nat", "int", "prop", "type", "sort", "bool", "list", "option"]

private def overlapCount (xs ys : List String) : Nat :=
  xs.foldl (fun acc x => if ys.contains x then acc + 1 else acc) 0

/-- 純評分函數：常數重疊 ×10 + 名稱 token 重疊 ×4 + 陳述 token 重疊 ×1。
`goalConsts`/`goalTokens` 應已去除 stop 詞（`retrieve` 會處理）。 -/
def scoreDecl (goalConsts goalTokens : List String) (d : DeclInfo) : Nat :=
  let constScore := overlapCount
    (goalConsts.filter (fun c => !stopConsts.contains c)) d.consts
  let nameScore := overlapCount (nameTokens d.name) goalTokens
  let stmtScore := overlapCount (tokenize d.statement) goalTokens
  constScore * 10 + nameScore * 4 + stmtScore

/-- 依分數排序取 top-k（分數 0 者剔除；同分以名稱字典序穩定排序）。 -/
def rankDecls (goalConsts goalTokens : List String)
    (decls : List DeclInfo) (topK : Nat) : List (DeclInfo × Nat) :=
  let scored := decls.map (fun d => (d, scoreDecl goalConsts goalTokens d))
    |>.filter (fun p => p.2 > 0)
  let sorted := scored.mergeSort (fun a b =>
    a.2 > b.2 || (a.2 == b.2 && a.1.name ≤ b.1.name))
  sorted.take topK

/-- 收集目前環境所有 theorem 宣告（排除 internal / macro-scope 名稱）。
陳述先留空，由 `retrieve` 對入圍者才 pretty-print。 -/
def collectTheorems : TacticM (List DeclInfo) := do
  let env ← getEnv
  let mut acc : List DeclInfo := []
  for (name, info) in env.constants.toList do
    if let .thmInfo thm := info then
      if !name.isInternalDetail && !name.hasMacroScopes then
        acc := { name := name.toString,
                 consts := (thm.type.getUsedConstants.map (·.toString)).toList }
          :: acc
  return acc

/-- 對目前 goal 檢索 top-k 相關定理（名稱 + 陳述）。
`topK = 0` 回傳空清單。 -/
def retrieve (topK : Nat) : TacticM (List DeclInfo) := do
  if topK == 0 then return []
  let goal ← getMainGoal
  let goalStr := toString (← Meta.ppGoal goal)
  let goalTokens := (tokenize goalStr).filter (fun t => !stopTokens.contains t)
  -- goal 常數：目標型別 + local context 各假設型別
  let goalConsts ← goal.withContext do
    let target ← goal.getType
    let mut acc := (target.getUsedConstants.map (·.toString)).toList
    for decl in ← getLCtx do
      if !decl.isImplementationDetail then
        acc := acc ++ (decl.type.getUsedConstants.map (·.toString)).toList
    return acc.eraseDups
  let all ← collectTheorems
  -- 第一階段：常數+名稱評分（statement 為空），取 4k 入圍
  let shortlist := rankDecls goalConsts goalTokens all (topK * 4)
  -- 第二階段：pretty-print 入圍者陳述，含陳述 token 重評
  let env ← getEnv
  let mut withStmt : List DeclInfo := []
  for (d, _) in shortlist do
    let stmt ← match env.find? d.name.toName with
      | some info =>
        try
          let fmt ← Meta.ppExpr info.type
          pure (toString fmt)
        catch _ => pure ""
      | none => pure ""
    withStmt := { d with statement := stmt } :: withStmt
  let ranked := rankDecls goalConsts goalTokens withStmt topK
  return ranked.map (·.1)

/-- 把檢索結果格式化為 prompt 的「可用定理」段落。 -/
def formatRetrieved (decls : List DeclInfo) : String :=
  if decls.isEmpty then ""
  else
    let lines := decls.map fun d =>
      let stmt := if d.statement.length > 300
        then (d.statement.take 300).toString ++ " …" else d.statement
      s!"- {d.name} : {stmt}"
    "\n\n目前環境中可能相關的定理（檢索結果，可直接引用名稱；" ++
    "不保證都適用，請自行判斷）：\n" ++ String.intercalate "\n" lines

end Prover
