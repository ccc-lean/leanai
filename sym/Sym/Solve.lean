import Sym.Factor
import Sym.Calculus
import Sym.Groebner

namespace Sym

inductive SolveResult where
  | noSolution
  | allReals
  | roots (rs : List Expr)
  | unsupported (msg : String)
  deriving Repr

/-- 一元多項式求根（係數低次到高次）。有理根與二次因式的無理根皆以精確形式給出。 -/
def solveUPoly (p : UPoly) : SolveResult :=
  let t := uTrim p
  if t.isEmpty then .allReals
  else
    let fs := (factorQ t).2.eraseDups
    if fs.any (fun f => uDeg f ≥ 3) then
      .unsupported "存在次數 ≥ 3 且沒有有理根的不可約因式，無法以根式精確表示"
    else
      let rootsOf (f : UPoly) : List Expr :=
        if uDeg f == 1 then [Expr.num (-(f.getD 0 0))]
        else if uDeg f == 2 && f.getD 1 0 * f.getD 1 0 - 4 * f.getD 0 0 ≥ 0 then
          let rt := quadRoots 1 (f.getD 1 0) (f.getD 0 0)
          [rt.1, rt.2]
        else []
      .roots (fs.foldl (fun (acc : List Expr) (f : UPoly) => acc ++ rootsOf f) []).eraseDups

/-- 解單變數多項式方程 e = 0。 -/
def solvePoly (x : String) (e : Expr) : SolveResult :=
  match coeffsIn x e with
  | none => .unsupported "僅支援單一變數、係數為常數的多項式"
  | some cs => solveUPoly cs

inductive SystemResult where
  | unique (vals : List Rat)
  | noSolution
  | underdetermined
  | unsupported (msg : String)
  deriving Repr

def termOk (vars : List String) (t : Mono × Rat) : Bool :=
  match t.1 with
  | [] => true
  | [(.var v, k)] => vars.contains v && k == 1
  | _ => false

/-- 把線性方程 e = 0 轉成一列：各變數係數，最後一欄為常數的相反數。 -/
def eqRow (vars : List String) (e : Expr) : Option (Array Rat) :=
  let p := toPoly e
  if p.all (termOk vars) then
    let coeff : String → Rat := fun v =>
      (p.filter (fun t => t.1 == [(Expr.var v, 1)])).foldl (fun s t => s + t.2) 0
    let constPart : Rat := (p.filter (fun t => t.1.isEmpty)).foldl (fun s t => s + t.2) 0
    some ((vars.map coeff ++ [-constPart]).toArray)
  else none

def finishSystem (n : Nat) (rows : List (Array Rat)) : SystemResult :=
  let m := gaussJordan n rows.toArray
  let inconsistent := m.any (fun row => (row.extract 0 n).all (fun v => v == 0) && row[n]! != 0)
  let rank := (m.filter (fun row => (row.extract 0 n).any (fun v => v != 0))).size
  if inconsistent then .noSolution
  else if rank == n then .unique ((List.range n).map (fun i => m[i]![n]!))
  else .underdetermined

/-- 解線性方程組（數值係數）。 -/
def solveLinear (vars : List String) (eqs : List Expr) : SystemResult :=
  match eqs.mapM (eqRow vars) with
  | none => .unsupported "僅支援線性方程組，且出現的變數必須都在列表中"
  | some rows => finishSystem vars.length rows

/-- 若 e 只含一個變數且該變數在 vars 中，回傳它。 -/
def singleVar? (e : Expr) (vars : List String) : Option String :=
  match (freeVars e).eraseDups with
  | [v] => if vars.contains v then some v else none
  | _ => none

/-- 若 e 關於 v 是線性的，回傳 v 的解。 -/
def linearSolveFor (v : String) (e : Expr) : Option Expr :=
  let p := toPoly e
  let isV : Mono → Bool := fun m => m == [(Expr.var v, 1)]
  let hasV : Mono → Bool := fun m => m.any (fun q => q.1 == Expr.var v)
  if p.all (fun t => !(hasV t.1) || isV t.1) then
    let a : Rat := (p.filter (fun t => isV t.1)).foldl (fun s t => s + t.2) 0
    let b : Expr := fromPoly (p.filter (fun t => !(hasV t.1)))
    if a == 0 then none else some (Expr.mul (Expr.neg b) (Expr.num ((1 : Rat) / a)))
  else none

def isNumE : Expr → Bool
  | .num _ => true
  | _ => false

def findLinear (vars : List String) (eqs : List Expr) : Option (String × Expr × List Expr) :=
  eqs.findSome? (fun e =>
    (vars.findSome? (fun v => (linearSolveFor v e).map (fun ex => (v, ex)))).map
      (fun p => (p.1, p.2, eqs.erase e)))

def backSub (s : List (String × Expr)) (ex : Expr) : Expr :=
  normalize (s.foldl (fun acc p => subst p.1 p.2 acc) ex)

/-- 雙變數多項式：各 y 次數的係數（每個係數為 x 的一元多項式）。 -/
def monoXY (x y : String) : Mono → Option (Nat × Nat)
  | [] => some (0, 0)
  | (a, k) :: rest =>
    match monoXY x y rest with
    | none => none
    | some (i, j) =>
      if k < 0 then none
      else if a == Expr.var x then some (i + k.toNat, j)
      else if a == Expr.var y then some (i, j + k.toNat)
      else none

def bivarCoeffs (x y : String) (e : Expr) : Option (List UPoly) :=
  match (toPoly e).mapM (fun t => (monoXY x y t.1).map (fun ij => (ij.1, ij.2, t.2))) with
  | none => none
  | some ts =>
    let dy := ts.foldl (fun acc t => max acc t.2.1) 0
    some ((List.range (dy + 1)).map (fun j =>
      ts.foldl (fun (acc : UPoly) (t : Nat × Nat × Rat) =>
        if t.2.1 == j then uAdd acc (List.replicate t.1 0 ++ [t.2.2]) else acc) []))

/-- 結式 Res_y(f, g) 在 x = t 處的值（Sylvester 行列式）。m、n 為 y 的形式次數。 -/
def resultantAt (fc gc : List UPoly) (t : Rat) (m n : Nat) : Rat :=
  let fa := (fc.map (fun p => uEval p t)).reverse
  let ga := (gc.map (fun p => uEval p t)).reverse
  let N := m + n
  let rowsF := (List.range n).map (fun i =>
    (List.range N).map (fun col => if i ≤ col && col - i ≤ m then fa.getD (col - i) 0 else 0))
  let rowsG := (List.range m).map (fun i =>
    (List.range N).map (fun col => if i ≤ col && col - i ≤ n then ga.getD (col - i) 0 else 0))
  detRat N ((rowsF ++ rowsG).map (fun r => r.toArray)).toArray

/-- 對有理根 r，求 f(r,y) 與 g(r,y) 的公共根。 -/
def solutionsAtRoot (x y : String) (fc gc : List UPoly) (r : Rat) : Option (List (List (String × Expr))) :=
  let G := fc.map (fun p => uEval p r)
  let H := gc.map (fun p => uEval p r)
  if uIsZero G && uIsZero H then none
  else
    let g := uGcd G H
    let dg := uDeg g
    if uIsZero g then none
    else if dg == 0 then some []
    else if dg == 1 then some [[(x, Expr.num r), (y, Expr.num (-(g.getD 0 0) / uLead g))]]
    else
      match solveUPoly g with
      | .roots rs => some (rs.map (fun v => [(x, Expr.num r), (y, v)]))
      | _ => none

/-- 雙變數方程組：以結式消去 y，求 x 的有理根後回代。 -/
def solveTwoVar (x y : String) (f g : Expr) : Option (List (List (String × Expr))) :=
  match bivarCoeffs x y f, bivarCoeffs x y g with
  | some fc, some gc =>
    let m := fc.length - 1
    let n := gc.length - 1
    let dxf := fc.foldl (fun acc p => max acc (uDeg p)) 0
    let dxg := gc.foldl (fun acc p => max acc (uDeg p)) 0
    let B := dxf * n + dxg * m
    let pts : List (Rat × Rat) := List.map (fun (i : Nat) => ((i : Rat), resultantAt fc gc (i : Rat) m n)) (List.range (B + 1))
    let R := uTrim (uInterpolate pts)
    if uIsZero R then none
    else
      let fr := factorQ R
      if fr.2.any (fun q => uDeg q ≥ 2) then none
      else
        let roots := ((fr.2.filter (fun q => uDeg q == 1)).map (fun q => -(q.getD 0 0))).eraseDups
        let perRoot := roots.mapM (fun r => solutionsAtRoot x y fc gc r)
        match perRoot with
        | none => none
        | some xss => some (xss.foldl (fun acc xs => acc ++ xs) [])
  | _, _ => none

mutual

/-- 一般方程組求解（每步消去一個變數）。 -/
partial def solveSystemAux (vars : List String) (eqs0 : List Expr) : Option (List (List (String × Expr))) :=
  let eqs := (eqs0.map normalize).filter (fun e => e != Expr.num 0)
  if eqs.any isNumE then some []
  else if vars.isEmpty then (if eqs.isEmpty then some [[]] else none)
  else
    match eqs.findSome? (fun e => (singleVar? e vars).map (fun v => (v, e))) with
    | some (v, e) => solveUni vars eqs v e
    | none => solveLin vars eqs

partial def solveUni (vars : List String) (eqs : List Expr) (v : String) (e : Expr) :
    Option (List (List (String × Expr))) :=
  match solvePoly v e with
  | .noSolution => some []
  | .roots rs =>
    let branches := rs.mapM (fun r =>
      (solveSystemAux (vars.erase v) (eqs.map (fun q => subst v r q))).map
        (fun sols => sols.map (fun s => (v, r) :: s)))
    branches.map (fun xss => xss.foldl (fun acc xs => acc ++ xs) [])
  | _ => none

partial def solveLin (vars : List String) (eqs : List Expr) : Option (List (List (String × Expr))) :=
  match findLinear vars eqs with
  | none => none
  | some (v, ex, rest) =>
    (solveSystemAux (vars.erase v) (rest.map (fun q => subst v ex q))).map
      (fun sols => sols.map (fun s => (v, backSub s ex) :: s))

end

/-- 解多項式方程組 eqs = 0。回傳每組解（變數, 值）；none 表示超出支援範圍。 -/
def solveSystem (vars : List String) (eqs : List Expr) : Option (List (List (String × Expr))) :=
  match solveSystemAux vars eqs with
  | some s => some s
  | none =>
    match vars, eqs with
    | [x, y], [f, g] =>
      match solveTwoVar x y (normalize f) (normalize g) with
      | some s => some s
      | none => solveGB vars eqs
    | _, _ => solveGB vars eqs

end Sym
