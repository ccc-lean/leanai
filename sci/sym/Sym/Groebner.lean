import Sym.Calculus
import Sym.Eval

/-!
# Gröbner 基底與一般多項式方程組（字典序）

- 多項式以指數向量表示，變數順序即字典序（第一個變數最大）。
- Buchberger 演算法計算理想的 Gröbner 基底。
- 理想成員判定：約化後為零。
- 方程組求解：以字典序三角化，從最後一個變數開始逐一回代，
  每一步解一元方程（一次或二次，係數可為符號常數如 √2）。
  所有解都代回原方程驗證。
-/

namespace Sym

/-- 指數向量（依變數列表的順序）。 -/
abbrev EV := List Nat

/-- 多項式：(指數向量, 係數)，依字典序由大到小排列、無零係數。 -/
abbrev MP := List (EV × Rat)

/-- 字典序比較 a > b。 -/
def evGt : EV → EV → Bool
  | [], _ => false
  | _ :: _, [] => false
  | x :: xs, y :: ys => if x > y then true else if x < y then false else evGt xs ys

def evSub (a b : EV) : EV := List.zipWith (fun x y => x - y) a b
def evAdd (a b : EV) : EV := List.zipWith (· + ·) a b
def evLcm (a b : EV) : EV := List.zipWith max a b
def evDivides (a b : EV) : Bool := (List.zipWith (fun x y => decide (x ≤ y)) a b).all id

/-- 依字典序插入一項，合併同類項。 -/
def mpInsert (t : EV × Rat) : MP → MP
  | [] => [t]
  | u :: us =>
    if t.1 == u.1 then
      (let c := t.2 + u.2
       if c == 0 then us else (u.1, c) :: us)
    else if evGt t.1 u.1 then t :: u :: us
    else u :: mpInsert t us

def mpAdd (p q : MP) : MP := q.foldl (fun acc t => mpInsert t acc) p
def mpScale (c : Rat) (p : MP) : MP := p.map (fun t => (t.1, c * t.2))
def mpSub (p q : MP) : MP := mpAdd p (mpScale (-1) q)

/-- 單項式 c·x^e 乘以 p。（單項式序保持排序。） -/
def mpMulTerm (e : EV) (c : Rat) (p : MP) : MP := p.map (fun t => (evAdd e t.1, c * t.2))

/-- 在 G 中找首項可整除 e 的多項式。 -/
def findDivisor (G : List MP) (e : EV) : Option MP :=
  G.find? (fun g => match g with
    | [] => false
    | h :: _ => evDivides h.1 e)

/-- 完全約化：把每一項盡量用 G 約去，保留不可約的項。 -/
partial def reduceG (G : List MP) : MP → MP
  | [] => []
  | t :: rest =>
    match findDivisor G t.1 with
    | some g =>
      match g with
      | h :: _ =>
        let e := evSub t.1 h.1
        let c := t.2 / h.2
        reduceG G (mpSub (t :: rest) (mpMulTerm e c g))
      | [] => t :: reduceG G rest
    | none => t :: reduceG G rest

/-- S-多項式。 -/
def sPoly (f g : MP) : MP :=
  match f, g with
  | hf :: _, hg :: _ =>
    let L := evLcm hf.1 hg.1
    mpSub (mpMulTerm (evSub L hf.1) (1 / hf.2) f) (mpMulTerm (evSub L hg.1) (1 / hg.2) g)
  | _, _ => []

/-- 首一化。 -/
def monic (p : MP) : MP :=
  match p with
  | [] => []
  | h :: _ => mpScale (1 / h.2) p

def pairsOf (n : Nat) : List (Nat × Nat) :=
  (((List.range n).map (fun i => (List.range n).map (fun j => (i, j)))).foldl (· ++ ·) []).filter
    (fun p => p.1 < p.2)

/-- Buchberger 演算法（每輪加入一個新的約化 S-多項式）。 -/
partial def gbLoop (G : List MP) (fuel : Nat) : List MP :=
  if fuel == 0 then G
  else
    let n := G.length
    let newOnes := (pairsOf n).foldl (fun (acc : List MP) (ij : Nat × Nat) =>
      let r := reduceG G (sPoly (G.getD ij.1 []) (G.getD ij.2 []))
      if r.isEmpty then acc else acc ++ [monic r]) []
    match newOnes with
    | [] => G
    | r :: _ => gbLoop (G ++ [r]) (fuel - 1)

/-- 理想 ⟨eqs⟩ 的 Gröbner 基底（變數順序為字典序）。 -/
def groebner (vs : List String) (eqs : List Expr) : Option (List MP) :=
  let monoEV (m : Mono) : Option EV :=
    if m.all (fun q => match q.1 with
        | .var v => vs.contains v && decide (q.2 ≥ 0)
        | _ => false)
    then some (vs.map (fun v => ((m.find? (fun q => q.1 == Expr.var v)).map (fun q => q.2.toNat)).getD 0))
    else none
  let toMP (e : Expr) : Option MP :=
    (toPoly e).foldl (fun (acc : Option MP) (t : Mono × Rat) =>
      match acc, monoEV t.1 with
      | some p, some ev => some (mpInsert (ev, t.2) p)
      | _, _ => none) (some [])
  match eqs.mapM toMP with
  | none => none
  | some ps => some (gbLoop ((ps.map monic).filter (fun p => !p.isEmpty)) 300)

/-- 理想成員判定：e ∈ ⟨G⟩？ -/
def inIdeal (vs : List String) (G : List MP) (e : Expr) : Option Bool :=
  let toMP (e : Expr) : Option MP :=
    (toPoly e).foldl (fun (acc : Option MP) (t : Mono × Rat) =>
      let ev : Option EV := if t.1.all (fun q => match q.1 with
          | .var v => vs.contains v && decide (q.2 ≥ 0)
          | _ => false)
        then some (vs.map (fun v => ((t.1.find? (fun q => q.1 == Expr.var v)).map (fun q => q.2.toNat)).getD 0))
        else none
      match acc, ev with
      | some p, some e' => some (mpInsert (e', t.2) p)
      | _, _ => none) (some [])
  match toMP e with
  | some p => some (reduceG G p).isEmpty
  | none => none

/-- 指數向量對應的單項式表達式。 -/
def evToExpr (vs : List String) (ev : EV) : Expr :=
  (vs.zip ev).foldl (fun acc (p : String × Nat) =>
    if p.2 == 0 then acc else Expr.mul acc (Expr.pow (Expr.var p.1) (p.2 : Int))) (Expr.num 1)

def mpToExpr (vs : List String) (p : MP) : Expr :=
  p.foldl (fun acc t => Expr.add acc (Expr.mul (Expr.num t.2) (evToExpr vs t.1))) (Expr.num 0)

/-- 把 e 中變數 v 的各次係數（Expr，低次到高次）取出；其餘變數不允許。 -/
def univCoeffs (v : String) (e : Expr) : Option (List Expr) :=
  let terms := toPoly e
  if terms.any (fun t => t.1.any (fun q => match q.1 with
      | .var w => w != v
      | _ => true)) then none
  else
    let degOf (t : Mono × Rat) : Nat := ((t.1.find? (fun q => q.1 == Expr.var v)).map (fun q => q.2.toNat)).getD 0
    let deg := terms.foldl (fun acc t => max acc (degOf t)) 0
    some ((List.range (deg + 1)).map (fun j =>
      fromPoly ((terms.filter (fun t => degOf t == j)).map
        (fun t => (t.1.filter (fun q => !(q.1 == Expr.var v)), t.2)))))

/-- 解 c0 + c1·v + c2·v² = 0 的實根（係數可為符號常數）。 -/
def univRoots (cs : List Expr) : Option (List Expr) :=
  match cs with
  | [c0] => if normalize c0 == Expr.num 0 then none else some []
  | [c0, c1] => some [normalize (Expr.mul (Expr.neg c0) (Expr.inv c1))]
  | [c0, c1, c2] =>
    let disc := normalize (Expr.sub (Expr.mul c1 c1) (Expr.mul (Expr.num 4) (Expr.mul c0 c2)))
    let numericNeg := (freeVars disc).isEmpty && decide (Sym.eval (fun _ => 0) disc < 0)
    if numericNeg then some []
    else
      let sq := Expr.sqrt disc
      let r1 := normalize (Expr.mul (Expr.add (Expr.neg c1) sq) (Expr.inv (Expr.mul (Expr.num 2) c2)))
      let r2 := normalize (Expr.mul (Expr.sub (Expr.neg c1) sq) (Expr.inv (Expr.mul (Expr.num 2) c2)))
      some [r1, r2]
  | _ => none

/-- 依變數順序由後往前回代。 -/
partial def gbSolveAux (vs : List String) (G : List MP) (rem : List String)
    (assigned : List (String × Expr)) : Option (List (List (String × Expr))) :=
  match rem with
  | [] => some [assigned]
  | v :: more =>
    let exprs := G.map (fun p => normalize (assigned.foldl (fun acc a => subst a.1 a.2 acc) (mpToExpr vs p)))
    -- 候選：只含 v 的非零多項式；選擇次數最低者
    let cands := exprs.filter (fun e => e != Expr.num 0 && (freeVars e).eraseDups.all (fun w => w == v))
    let withCoeffs := cands.filterMap (fun e => (univCoeffs v e).map (fun cs => (cs.length, cs)))
    let best := withCoeffs.foldl (fun (acc : Option (Nat × List Expr)) (c : Nat × List Expr) =>
      match acc with
      | none => some c
      | some b => if c.1 < b.1 then some c else some b) none
    match best with
    | none => none
    | some (_, cs) =>
      match univRoots cs with
      | none => none
      | some roots =>
        let branches := roots.mapM (fun r => gbSolveAux vs G more ((v, r) :: assigned))
        branches.map (fun xss => xss.foldl (fun acc xs => acc ++ xs) [])

/-- 數值驗證：所有原方程在解處的值接近零。 -/
def verifySolution (eqs : List Expr) (sol : List (String × Expr)) : Bool :=
  eqs.all (fun e =>
    let s := normalize (sol.foldl (fun acc a => subst a.1 a.2 acc) e)
    s == Expr.num 0 || decide (Float.abs (Sym.eval (fun _ => 0) s) < 1e-9))

/-- 一般多項式方程組求解（Gröbner 三角化 + 回代 + 驗證）。
    回傳每組解（依 vs 順序的 (變數, 值)）；none 表示超出支援範圍。 -/
def solveGB (vs : List String) (eqs : List Expr) : Option (List (List (String × Expr))) :=
  match groebner vs eqs with
  | none => none
  | some G =>
    if G.any (fun p => match p with
        | [(ev, _)] => ev.all (fun k => k == 0)
        | _ => false)
    then some []
    else
      match gbSolveAux vs G vs.reverse [] with
      | none => none
      | some sols =>
        some ((sols.map (fun s => vs.map (fun v => (v, (s.lookup v).getD (Expr.num 0))))).filter
          (fun s => verifySolution eqs s))

end Sym
