/-!
# ProbExpert 推理核心：貝氏網路 + 變數消去

- 變數皆為布林值。
- 每個節點有父節點列表與條件機率表（CPT）：完整的父節點取值 ↦ P(節點 = true | 父節點)。
- 建模時可以直接給 CPT，也可以用 noisy-OR（`causes` / `leak`）自動展開成 CPT。
- 推理：
  - 變數消去（VE）：因子乘積、求和消去，依最小代價選擇消去順序。
  - 列舉（參考實作）：枚舉所有世界，用於交叉驗證。
全部使用有理數，結果可精確驗證。
-/

namespace ProbExpert

abbrev Assign := List (String × Bool)

/-- 節點：父節點與 CPT（每一列為完整的父節點取值與 P(true)）。 -/
structure Node where
  name : String
  parents : List String
  cpt : List (Assign × Rat)

/-- 模型：節點列表與證據。 -/
structure Model where
  nodes : List Node
  evidence : List (String × Bool)

/-- DSL 的語句。 -/
inductive Stmt where
  | prior (v : String) (p : Rat)
  | causes (c e : String) (p : Rat)
  | leak (v : String) (p : Rat)
  | cpt (v : String) (conds : Assign) (p : Rat)
  | evidence (v : String) (b : Bool)

/-- 所有布林取值組合（對應給定的變數列表）。 -/
def allAssigns : List String → List Assign
  | [] => [[]]
  | v :: vs =>
    (allAssigns vs).foldr (fun a acc => ((v, true) :: a) :: ((v, false) :: a) :: acc) []

/-- 列 row 是否與父節點取值 a 完全對應。 -/
def rowMatches (parents : List String) (row : Assign) (a : Assign) : Bool :=
  parents.all (fun p => row.lookup p == a.lookup p)

/-- P(節點 = true | 父節點取值 a)。 -/
def Node.probTrue (n : Node) (a : Assign) : Rat :=
  match n.cpt.find? (fun r => rowMatches n.parents r.1 a) with
  | some r => r.2
  | none => 0

/-- 節點的 CPT 檢查：機率範圍、列完整且不重複。 -/
def Node.check (n : Node) : Option String :=
  if n.cpt.isEmpty then some s!"變數 {n.name} 沒有定義機率"
  else if n.cpt.any (fun r => r.2 < 0 || r.2 > 1) then
    some s!"變數 {n.name} 的 CPT 含有超出 [0,1] 的機率"
  else if !(allAssigns n.parents).all (fun a =>
      (n.cpt.filter (fun r => rowMatches n.parents r.1 a)).length == 1) then
    some s!"變數 {n.name} 的 CPT 列不完整或重複（父節點：{n.parents}）"
  else none

/-- 依 noisy-OR 產生完整 CPT：P(e | 父) = 1 − (1 − leak) · Π_{c 為真} (1 − p_c)。 -/
def noisyRows (causeMap : List (String × Rat)) (leak : Rat) : List (Assign × Rat) :=
  (allAssigns (causeMap.map (fun c => c.1))).map (fun a =>
    let prodNeg := causeMap.foldl (fun acc c =>
      if (a.lookup c.1).getD false then acc * (1 - c.2) else acc) 1
    (a, 1 - (1 - leak) * prodNeg))

/-- 由語句建立單一節點。優先順序：明確 CPT > noisy-OR（causes/leak） > prior。 -/
def buildNode (ss : List Stmt) (v : String) : Node :=
  let cptRows : List (Assign × Rat) := ss.filterMap (fun s =>
    match s with
    | .cpt w g p => if w == v then some (g, p) else none
    | _ => none)
  let causeMap : List (String × Rat) := ss.filterMap (fun s =>
    match s with
    | .causes c e p => if e == v then some (c, p) else none
    | _ => none)
  let leak : Rat := ((ss.filterMap (fun s =>
    match s with
    | .leak w p => if w == v then some p else none
    | _ => none)).getLast?).getD 0
  let priorRows : List (Assign × Rat) := ss.filterMap (fun s =>
    match s with
    | .prior w p => if w == v then some ([], p) else none
    | _ => none)
  if !cptRows.isEmpty then
    { name := v, parents := (cptRows.head!.1.map (fun p => p.1)), cpt := cptRows }
  else if !causeMap.isEmpty then
    { name := v, parents := causeMap.map (fun c => c.1), cpt := noisyRows causeMap leak }
  else
    { name := v, parents := [], cpt := priorRows }

/-- 模型中出現的變數名稱（依首次出現順序，去重）。 -/
def Stmt.mentioned : Stmt → List String
  | .prior v _ => [v]
  | .causes c e _ => [c, e]
  | .leak v _ => [v]
  | .cpt v g _ => v :: g.map (fun p => p.1)
  | .evidence v _ => [v]

/-- 由語句列表建立模型（節點依首次出現順序；證據語句不產生節點）。 -/
def Model.ofStmts (ss : List Stmt) : Model :=
  let names := (ss.filter (fun s => match s with
    | .evidence _ _ => false
    | _ => true)).foldl (fun (acc : List String) s => acc ++ s.mentioned) []
  let ev : List (String × Bool) := ss.filterMap (fun s =>
    match s with
    | .evidence v b => some (v, b)
    | _ => none)
  { nodes := names.eraseDups.map (buildNode ss), evidence := ev }

/-- 所有未定義或錯誤的情況：回傳第一個錯誤訊息。 -/
partial def topoReady (nodes : List Node) (done : List String) : Bool :=
  let ready := nodes.filter (fun n => !(done.contains n.name) && n.parents.all (fun p => done.contains p))
  if ready.isEmpty then nodes.all (fun n => done.contains n.name)
  else topoReady nodes (done ++ ready.map (fun n => n.name))

def Model.validate (m : Model) : Option String :=
  let nodeErr := m.nodes.foldl (fun (acc : Option String) n =>
    match acc with
    | some e => some e
    | none => n.check) none
  match nodeErr with
  | some e => some e
  | none =>
    let names := m.nodes.map (fun n => n.name)
    match m.nodes.find? (fun n => n.parents.any (fun p => !names.contains p)) with
    | some n => some s!"變數 {n.name} 的父節點未定義"
    | none =>
      match m.evidence.find? (fun e => !names.contains e.1) with
      | some e => some s!"證據變數 {e.1} 未定義"
      | none => if topoReady m.nodes [] then none else some "網路含有循環（不是有向無環圖）"

/-! ## 因子與變數消去 -/

/-- 因子：變數範圍（scope）與以 scope 的二進位編號索引的表格。 -/
structure Factor where
  scope : List String
  table : List Rat

def idxOf (scope : List String) (a : Assign) : Nat :=
  (List.range scope.length).foldl (fun acc k =>
    if (a.lookup (scope.getD k "")).getD false then acc + 2 ^ k else acc) 0

def assignOf (scope : List String) (i : Nat) : Assign :=
  (List.range scope.length).map (fun k => (scope.getD k "", (i / 2 ^ k) % 2 == 1))

def Factor.fromFn (scope : List String) (fn : Assign → Rat) : Factor :=
  { scope := scope, table := (List.range (2 ^ scope.length)).map (fun i => fn (assignOf scope i)) }

def Factor.get (f : Factor) (a : Assign) : Rat := f.table.getD (idxOf f.scope a) 0

def Factor.mul (f g : Factor) : Factor :=
  let scope := f.scope ++ g.scope.filter (fun v => !(f.scope.contains v))
  Factor.fromFn scope (fun a => f.get a * g.get a)

def Factor.sumOut (f : Factor) (v : String) : Factor :=
  Factor.fromFn (f.scope.erase v) (fun a => f.get ((v, true) :: a) + f.get ((v, false) :: a))

def Factor.restrict (f : Factor) (v : String) (b : Bool) : Factor :=
  if f.scope.contains v then Factor.fromFn (f.scope.erase v) (fun a => f.get ((v, b) :: a)) else f

def Factor.unit : Factor := Factor.fromFn [] (fun _ => 1)

/-- 節點的 CPT 因子：範圍為父節點加上節點本身。 -/
def Node.toFactor (n : Node) : Factor :=
  Factor.fromFn (n.parents ++ [n.name]) (fun a =>
    if (a.lookup n.name).getD false then n.probTrue a else 1 - n.probTrue a)

/-- 消去代價：消去 v 後產生的因子範圍大小。 -/
def elimCost (fs : List Factor) (v : String) : Nat :=
  ((fs.filter (fun f => f.scope.contains v)).foldl (fun acc f => acc ++ f.scope) []).eraseDups.length

/-- 選擇代價最小的隱藏變數。 -/
def pickVar (fs : List Factor) (hidden : List String) : String :=
  hidden.foldl (fun best v => if elimCost fs v < elimCost fs best then v else best) (hidden.headD "")

/-- 依序消去所有隱藏變數。 -/
partial def eliminate (fs : List Factor) (hidden : List String) : List Factor :=
  match hidden with
  | [] => fs
  | _ =>
    let v := pickVar fs hidden
    let rel := fs.filter (fun f => f.scope.contains v)
    let rest := fs.filter (fun f => !(f.scope.contains v))
    let prod := rel.foldl (fun acc f => acc.mul f) Factor.unit
    eliminate (rest ++ [prod.sumOut v]) (hidden.erase v)

/-- 以變數消去計算 P(q = true | 證據)。 -/
def posteriorVE (m : Model) (q : String) : Option Rat :=
  match m.evidence.lookup q with
  | some b => some (if b then 1 else 0)
  | none =>
    let fs := m.evidence.foldl (fun (acc : List Factor) e =>
      acc.map (fun f => f.restrict e.1 e.2)) (m.nodes.map Node.toFactor)
    let hidden := (m.nodes.map (fun n => n.name)).filter (fun v =>
      v != q && (m.evidence.lookup v).isNone)
    let rem := eliminate fs hidden
    let tot := rem.foldl (fun acc f => acc.mul f) Factor.unit
    let t := tot.get [(q, true)]
    let f := tot.get [(q, false)]
    if t + f == 0 then none else some (t / (t + f))

/-! ## 列舉（參考實作） -/

/-- 世界的聯合機率。 -/
def weight (m : Model) (a : Assign) : Rat :=
  m.nodes.foldl (fun w n =>
    let p := n.probTrue a
    w * (if (a.lookup n.name).getD false then p else 1 - p)) 1

def consistentWith (a : Assign) (ev : List (String × Bool)) : Bool :=
  ev.all (fun e => (a.lookup e.1) == some e.2)

def posteriorEnum (m : Model) (q : String) : Option Rat :=
  let ws := (allAssigns (m.nodes.map (fun n => n.name))).filter (fun a => consistentWith a m.evidence)
  let tot := ws.foldl (fun s a => s + weight m a) 0
  let num := ws.foldl (fun s a => if (a.lookup q).getD false then s + weight m a else s) 0
  if tot == 0 then none else some (num / tot)

/-! ## 報告 -/

def ratToFloat (q : Rat) : Float := Float.ofInt q.num / Float.ofNat q.den

def fmtProb (r : Rat) : String :=
  let f := ratToFloat r
  let whole := f.floor
  let frac := ((f - whole) * 10000).round.toUInt64.toNat
  let fracStr := toString frac
  let pad := String.ofList (List.replicate (4 - fracStr.length) (Char.ofNat 48))
  s!"{whole.toUInt64.toNat}.{pad ++ fracStr}（精確值 {r}）"

/-- 單一變數的後驗報告（變數消去）。 -/
def reportOne (m : Model) (q : String) : String :=
  match m.validate with
  | some e => s!"模型錯誤：{e}"
  | none =>
    match posteriorVE m q with
    | none => s!"P({q} | 證據) 未定義：證據的機率為 0"
    | some r => s!"P({q} | 證據) = {fmtProb r}"

/-- 所有非證據變數的後驗報告。 -/
def reportAll (m : Model) : String :=
  match m.validate with
  | some e => s!"模型錯誤：{e}"
  | none =>
    let lines := (m.nodes.filter (fun n => (m.evidence.lookup n.name).isNone)).map
      (fun n => reportOne m n.name)
    "\n".intercalate lines

/-- 交叉驗證：變數消去與列舉是否對所有非證據變數給出完全相同的結果。 -/
def verifyVE (m : Model) : String :=
  match m.validate with
  | some e => s!"模型錯誤：{e}"
  | none =>
    let bad := (m.nodes.filter (fun n => (m.evidence.lookup n.name).isNone)).filter
      (fun n => posteriorVE m n.name != posteriorEnum m n.name)
    if bad.isEmpty then "驗證通過：變數消去與列舉結果完全一致"
    else s!"驗證失敗：{bad.map (fun n => n.name)}"

end ProbExpert
