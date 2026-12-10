/-!
# 專家系統推理引擎（Datalog 風格的 Prolog 核心）

- 項：變數或常數
- 文字（Lit）：述詞名稱加上參數列表，例如 `parent(alice, X)`
- 規則：頭部文字在身體文字都成立時成立；事實是身體為空的規則
- 查詢：後向鏈結 + 合一 + 回溯；每個解附上用到的規則名稱（推理追蹤）
- 可詢問的述詞：當沒有規則能推出某個地面文字時，從使用者的回答表中取值
-/

namespace Expert

inductive Term where
  | var : String → Term
  | const : String → Term
  deriving BEq, Repr, Inhabited

structure Lit where
  pred : String
  args : List Term
  deriving BEq, Repr, Inhabited

structure Rule where
  name : String
  head : Lit
  body : List Lit
  deriving Repr, Inhabited

/-- 代換：變數名稱到項的對應。 -/
abbrev Subst := List (String × Term)

/-- 沿代換鏈解析變數。 -/
partial def walk (s : Subst) : Term → Term
  | .var v =>
    match s.lookup v with
    | some t => walk s t
    | none => .var v
  | t => t

/-- 兩個項的合一。 -/
partial def unifyT (a b : Term) (s : Subst) : Option Subst :=
  match walk s a, walk s b with
  | .var x, .var y => if x == y then some s else some ((x, .var y) :: s)
  | .var x, t => some ((x, t) :: s)
  | t, .var y => some ((y, t) :: s)
  | .const c, .const d => if c == d then some s else none

/-- 兩個文字的合一（述詞與參數個數必須相同）。 -/
def unifyLit (l m : Lit) (s : Subst) : Option Subst :=
  if l.pred != m.pred || l.args.length != m.args.length then none
  else (List.zip l.args m.args).foldlM (fun acc p => unifyT p.1 p.2 acc) s

/-- 把文字中的變數代入（解析到底）。 -/
def applyLit (s : Subst) (l : Lit) : Lit :=
  { l with args := l.args.map (walk s) }

/-- 地面文字（沒有未綁定變數）。 -/
def isGround (l : Lit) : Bool :=
  l.args.all (fun t => match t with
    | .const _ => true
    | .var _ => false)

def renTerm (n : Nat) : Term → Term
  | .var v => .var (v ++ "_" ++ toString n)
  | t => t

def renLit (n : Nat) (l : Lit) : Lit :=
  { l with args := l.args.map (renTerm n) }

/-- 規則變數改名，避免不同次使用之間的衝突。 -/
def renameRule (n : Nat) (r : Rule) : Rule :=
  { r with head := renLit n r.head, body := r.body.map (renLit n) }

structure KB where
  rules : List Rule
  /-- 可詢問的述詞名稱。 -/
  askable : List String := []
  /-- 使用者對地面文字的回答（true = 成立）。 -/
  answers : List (Lit × Bool) := []

/-- 一個解：代換、下一個可用的改名編號、用到的規則名稱（依順序）。 -/
abbrev Sol := Subst × Nat × List String

/-- 後向鏈結求解目標列表 `goals`。`fuel` 限制搜尋深度，避免無限遞迴。 -/
partial def solveG (kb : KB) (goals : List Lit) (s : Subst) (n : Nat) (used : List String)
    (fuel : Nat) : List Sol :=
  match goals, fuel with
  | [], _ => [(s, n, used)]
  | _, 0 => []
  | g :: gs, f + 1 =>
    let tryRule : Rule → List Sol → List Sol := fun r acc =>
      let rr := renameRule n r
      match unifyLit rr.head g s with
      | some s' => acc ++ solveG kb (rr.body ++ gs) s' (n + 1) (used ++ [r.name]) f
      | none => acc
    let viaRules := kb.rules.foldl (fun acc r => tryRule r acc) []
    let asked :=
      if viaRules.isEmpty && kb.askable.contains g.pred && isGround (applyLit s g)
          && (kb.answers.lookup (applyLit s g) == some true) then
        solveG kb gs s n (used ++ ["（使用者回答）" ++ g.pred]) f
      else []
    viaRules ++ asked

/-- 查詢目標：回傳每個解的實例化文字與推理追蹤。 -/
def query (kb : KB) (goal : Lit) (fuel : Nat := 200) : List (Lit × List String) :=
  (solveG kb [goal] [] 0 [] fuel).map (fun sol => (applyLit sol.1 goal, sol.2.2))

/-- 便利建構子。 -/
def v (x : String) : Term := .var x
def c (x : String) : Term := .const x
def lit (p : String) (args : List Term) : Lit := { pred := p, args := args }
def fact (name : String) (p : String) (args : List Term) : Rule :=
  { name := name, head := lit p args, body := [] }
def rule (name : String) (p : String) (args : List Term) (body : List Lit) : Rule :=
  { name := name, head := lit p args, body := body }

/-- 把 Lit 轉為可讀字串。 -/
def showTerm : Term → String
  | .var x => x
  | .const x => x

def showLit (l : Lit) : String :=
  l.pred ++ "(" ++ ", ".intercalate (l.args.map showTerm) ++ ")"

end Expert
