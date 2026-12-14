import Opt.LP

/-! # MILP — 混合整數線性規劃（Mixed-Integer Linear Programming）

對應 python-mip / CBC 的用法：變數分 `continuous`／`integer`／`binary` 三種，
目標為最大化（minimize 時取負係數），限制式沿用 `LP.Constraint`。

求解法：**分支定界法（branch & bound）**——以 `LP.solve` 解線性鬆弛：

1. 鬆弛解的所有整數變數恰好為整數 → 該子樹的最優解
2. 否則挑一個非整數的整數變數 x（值 v），分支 `x ≤ ⌊v⌋` 與 `x ≥ ⌊v⌋+1`
3. 以「鬆弛目標值 ≤ 目前最佳整數解」剪枝；不可行子樹剪除
4. 鬆弛無界 → 回報無界；節點數達 `maxNodes` → 回報 `limit`

變數的上下界以限制式注入（binary 額外夾在 [0, 1]）。
-/

namespace Opt
namespace MILP

/-- 變數型別：連續、一般整數、二元（0/1）。 -/
inductive VarKind where
  | continuous
  | integer
  | binary
  deriving BEq, Repr

/-- 變數規格：型別與上下界（binary 會強制夾在 [0, 1]）。 -/
structure VarSpec where
  kind : VarKind := .continuous
  lb : Float := 0.0
  /-- 上界；`none` = 無上界 -/
  ub : Option Float := none
  deriving Repr, Inhabited

/-- MILP 問題：在 `constraints` 與變數界之下最大化 `obj·x`。 -/
structure Problem where
  nvars : Nat
  obj : Array Float
  constraints : Array LP.Constraint
  vars : Array VarSpec

/-- 求解狀態。`limit` = 節點數達上限（附目前找到的最佳解）。 -/
inductive Status where
  | optimal
  | infeasible
  | unbounded
  | limit
  deriving BEq, Repr

def Status.toString : Status → String
  | .optimal => "最優解"
  | .infeasible => "不可行"
  | .unbounded => "無界"
  | .limit => "節點數達上限（附目前最佳解）"

instance : ToString Status := ⟨Status.toString⟩

/-- 求解結果。 -/
structure Solution where
  status : Status
  x : Array Float
  value : Float
  nodes : Nat
  message : String

private def le (row : Array Float) (rhs : Float) : LP.Constraint := ⟨row, "<=", rhs⟩
private def ge (row : Array Float) (rhs : Float) : LP.Constraint := ⟨row, ">=", rhs⟩

/-- 第 i 個單位列 -/
private def unitRow (n i : Nat) : Array Float :=
  (Array.replicate n 0.0).set! i 1.0

/-- 把變數上下界化為限制式（binary 夾在 [0,1]）。 -/
def boundsOf (p : Problem) : Array LP.Constraint :=
  (Array.range p.nvars).flatMap fun i =>
    let v := p.vars[i]!
    let lb := match v.kind with | .binary => max v.lb 0.0 | _ => v.lb
    let ub := match v.kind with
      | .binary => some (min (v.ub.getD 1.0) 1.0)
      | _ => v.ub
    (#[ge (unitRow p.nvars i) lb] ++
     (match ub with | some u => #[le (unitRow p.nvars i) u] | none => #[]))

/-- 該變數是否要求整數 -/
def isIntVar (v : VarSpec) : Bool :=
  match v.kind with | .continuous => false | _ => true

/-- 分支定界法求解（目標：最大化）。`maxNodes` 限制展開的 LP 節點數。 -/
def solve (p : Problem) (maxNodes : Nat := 2000) : Except String Solution := do
  unless p.vars.size == p.nvars && p.obj.size == p.nvars do
    throw s!"MILP.solve：vars/obj 長度需為 nvars {p.nvars}"
  if p.nvars == 0 then throw "MILP.solve：至少需要一個變數"
  let eps := 1.0e-6
  let root := (boundsOf p) ++ p.constraints
  let mut stack : List (Array LP.Constraint) := [root]
  let mut best : Option (Array Float × Float) := none
  let mut nodes := 0
  let mut unbounded := false
  let mut exhausted := true
  for _ in [0:maxNodes] do
    match stack with
    | [] => pure () -- 子樹全部處理完
    | node :: rest =>
      if stack.isEmpty then pure () else
      stack := rest
      nodes := nodes + 1
      let lpProb : LP.Problem := { nvars := p.nvars, obj := p.obj, constraints := node }
      let sol ← LP.solve lpProb
      match sol.status with
      | LP.Status.infeasible => pure () -- 不可行：剪枝
      | LP.Status.unbounded => unbounded := true
      | LP.Status.optimal =>
        -- 界限剪枝：鬆弛值已不會勝過目前最佳整數解
        let mut doPrune := false
        match best with
        | some (_, bv) => if sol.value < bv + 1.0e-9 then doPrune := true
        | none => pure ()
        if !doPrune then
          -- 找第一個違反整數性的整數變數
          let fracIdx := (Array.range p.nvars).find? fun i =>
            if isIntVar p.vars[i]! then
              let v := sol.x[i]!
              Float.abs (v - Float.round v) > eps
            else false
          match fracIdx with
          | none =>
            -- 整數解：整數變數取整後重算目標值
            let x := (Array.range p.nvars).map fun i =>
              if isIntVar p.vars[i]! then Float.round (sol.x[i]!) else sol.x[i]!
            let value := (Array.range p.nvars).foldl (fun acc i => acc + p.obj[i]! * x[i]!) 0.0
            match best with
            | some (_, bv) => if value > bv + 1.0e-9 then best := some (x, value)
            | none => best := some (x, value)
          | some i =>
            -- 分支：x_i ≤ ⌊v⌋ 先探索，x_i ≥ ⌊v⌋+1 後探索
            let v := sol.x[i]!
            let k := Float.floor v
            let up := ge (unitRow p.nvars i) (k + 1.0)
            let down := le (unitRow p.nvars i) k
            stack := (#[up] ++ node) :: stack
            stack := (#[down] ++ node) :: stack
    if stack.isEmpty then break
  if !stack.isEmpty then exhausted := false
  -- 結果彙整
  let finish (x : Array Float) (value : Float) (st : Status) (msg : String) :
      Solution := { status := st, x, value, nodes, message := msg }
  if unbounded then
    return finish (Array.replicate p.nvars 0.0) 0.0 .unbounded
      s!"線性鬆弛無界（展開 {nodes} 個節點）"
  match best with
  | none =>
    if exhausted then
      return finish (Array.replicate p.nvars 0.0) 0.0 .infeasible
        s!"找不到可行整數解（展開 {nodes} 個節點）"
    else
      return finish (Array.replicate p.nvars 0.0) 0.0 .limit
        s!"節點上限 {maxNodes} 內未找到整數解"
  | some (x, value) =>
    if exhausted then
      return finish x value .optimal s!"找到最優解"
    else
      return finish x value .limit s!"節點上限 {maxNodes}，回傳目前最佳解"

/-- 說明文字用的模型描述（規則同 python-mip 的 add_var / +=）。 -/
def addInt (lb : Float := 0.0) : VarSpec := { kind := .integer, lb }
def addBin : VarSpec := { kind := .binary, lb := 0.0, ub := some 1.0 }
def addCont (lb : Float := 0.0) (ub : Option Float := none) : VarSpec :=
  { kind := .continuous, lb, ub }

end MILP
end Opt
