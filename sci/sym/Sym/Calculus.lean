import Sym.RatInt

namespace Sym

/-- 對變數 `v` 求偏導數（未化簡）。 -/
def diff (v : String) : Expr → Expr
  | .num _ => Expr.num 0
  | .var x => if x == v then Expr.num 1 else Expr.num 0
  | .add a b => Expr.add (diff v a) (diff v b)
  | .mul a b => Expr.add (Expr.mul (diff v a) b) (Expr.mul a (diff v b))
  | .neg a => Expr.neg (diff v a)
  | .inv a => Expr.neg (Expr.mul (diff v a) (Expr.pow a (-2)))
  | .pow a n => Expr.mul (Expr.mul (Expr.num (n : Rat)) (Expr.pow a (n - 1))) (diff v a)
  | .sin a => Expr.mul (Expr.cos a) (diff v a)
  | .cos a => Expr.mul (Expr.neg (Expr.sin a)) (diff v a)
  | .tan a => Expr.mul (diff v a) (Expr.pow (Expr.cos a) (-2))
  | .atan a => Expr.mul (diff v a) (Expr.inv (Expr.add (Expr.num 1) (Expr.pow a 2)))
  | .exp a => Expr.mul (Expr.exp a) (diff v a)
  | .log a => Expr.mul (diff v a) (Expr.pow a (-1))
  | .sqrt a => Expr.mul (Expr.mul (diff v a) (Expr.num ((1 : Rat) / 2))) (Expr.pow (Expr.sqrt a) (-1))

/-- 將變數 `v` 替換為表達式 `r`。 -/
def subst (v : String) (r : Expr) : Expr → Expr
  | .num n => .num n
  | .var x => if x == v then r else .var x
  | .add a b => .add (subst v r a) (subst v r b)
  | .mul a b => .mul (subst v r a) (subst v r b)
  | .neg a => .neg (subst v r a)
  | .inv a => .inv (subst v r a)
  | .pow a n => .pow (subst v r a) n
  | .sin a => .sin (subst v r a)
  | .cos a => .cos (subst v r a)
  | .tan a => .tan (subst v r a)
  | .atan a => .atan (subst v r a)
  | .exp a => .exp (subst v r a)
  | .log a => .log (subst v r a)
  | .sqrt a => .sqrt (subst v r a)

/-- 若 p 對表達式的任一子節點成立則為真。 -/
partial def anyNode (p : Expr → Bool) (e : Expr) : Bool :=
  if p e then true else
  match e with
  | .num _ => false
  | .var _ => false
  | .add a b => anyNode p a || anyNode p b
  | .mul a b => anyNode p a || anyNode p b
  | .neg a => anyNode p a
  | .inv a => anyNode p a
  | .pow a _ => anyNode p a
  | .sin a => anyNode p a
  | .cos a => anyNode p a
  | .tan a => anyNode p a
  | .atan a => anyNode p a
  | .exp a => anyNode p a
  | .log a => anyNode p a
  | .sqrt a => anyNode p a

def isLinTerm (x : String) (t : Mono × Rat) : Bool :=
  match t.1 with
  | [] => true
  | [(.var v, k)] => v == x && k == 1
  | _ => false

/-- 若 arg = p·x + (常數)，回傳 p。 -/
def linearCoeff (x : String) (arg : Expr) : Option Rat :=
  let p := toPoly arg
  if p.all (isLinTerm x) then
    (p.find? (fun t => !t.1.isEmpty)).map (fun t => t.2)
  else none

/-- 若 arg = p·x（p 可為符號常數，如 √2），回傳 p 的表達式。 -/
def linearCoeffE (x : String) (arg : Expr) : Option Expr :=
  let p := toPoly arg
  let xterms := p.filter (fun t => t.1.any (fun q => q.1 == Expr.var x))
  match xterms with
  | [t] =>
    let xa : Expr := Expr.var x
    let rest := t.1.filter (fun q => !(q.1 == xa))
    if t.1.any (fun q => q.1 == xa && q.2 == 1) && rest.all (fun q => !((freeVars q.1).contains x))
    then some (fromPoly [(rest, t.2)]) else none
  | _ => none

/-- 基本函數的不定積分（內層為 p·x，p 可為符號常數）。 -/
def directAntideriv (x : String) (f : Expr) : Option Expr :=
  match f with
  | .sin a => (linearCoeffE x a).map (fun p => Expr.mul (Expr.neg (Expr.inv p)) (Expr.cos a))
  | .cos a => (linearCoeffE x a).map (fun p => Expr.mul (Expr.inv p) (Expr.sin a))
  | .exp a => (linearCoeffE x a).map (fun p => Expr.mul (Expr.inv p) (Expr.exp a))
  | _ => none

/-- c·x^n·rest 形式的冪次積分。 -/
def integratePower (x : String) (c : Rat) (n : Int) (rest : Mono) : Option Expr :=
  let restE : Expr := fromPoly [(rest, c)]
  let xa : Expr := .var x
  if n == -1 then some (Expr.mul restE (Expr.log xa))
  else some (Expr.mul restE (Expr.mul (Expr.num (1 / ((n + 1 : Int) : Rat))) (Expr.pow xa (n + 1))))

/-- ∫ P / b，b 為線性式。 -/
def invIntegral (x : String) (pE : Expr) (b : Expr) : Option Expr :=
  (linearCoeffE x b).map (fun p => Expr.mul pE (Expr.mul (Expr.inv p) (Expr.log b)))

/-- ∫ tan(ax+b) = -(1/a)·log(cos(ax+b))。 -/
def tanRes (x : String) (pE : Expr) (a : Expr) : Option Expr :=
  (linearCoeffE x a).map (fun p => Expr.mul pE (Expr.mul (Expr.neg (Expr.inv p)) (Expr.log (Expr.cos a))))

def tanCase (x : String) (pE : Expr) (n : Int) (f : Expr) (k : Int) (g : Expr) (j : Int) : Option Expr :=
  if n != 0 then none
  else
    match f, g with
    | .sin a, .cos b => if k == 1 && j == -1 && a == b then tanRes x pE a else none
    | .cos b, .sin a => if k == -1 && j == 1 && a == b then tanRes x pE a else none
    | _, _ => none

/-- 待定係數法：∫ P(x) e^{ax} sin(bx) dx 或 ∫ P(x) e^{ax} cos(bx) dx（a、b 有理）。
    設 F = e^{ax}(Q₁ sin bx + Q₂ cos bx)，對 Q₁、Q₂ 的係數解線性方程組。 -/
def ansatzExpTrig (a b : Rat) (P : UPoly) (isSin : Bool) : Option Expr :=
  let Pt := uTrim P
  let d := if Pt.isEmpty then 0 else uDeg Pt
  let n := 2 * (d + 1)
  -- 未知數：第 i 個為 Q₁ 的係數 q1_i，第 d+1+i 個為 Q₂ 的係數 q2_i
  let rowS (j : Nat) : Array Rat :=
    let coeffs := (List.range n).map (fun u =>
      if u < d + 1 then
        (if u == j then a else 0) + (if u == j + 1 then ((j + 1 : Nat) : Rat) else 0)
      else
        (if u - (d + 1) == j then -b else 0))
    (coeffs ++ [if isSin then Pt.getD j 0 else 0]).toArray
  let rowC (j : Nat) : Array Rat :=
    let coeffs := (List.range n).map (fun u =>
      if u < d + 1 then
        (if u == j then b else 0)
      else
        (if u - (d + 1) == j then a else 0) + (if u - (d + 1) == j + 1 then ((j + 1 : Nat) : Rat) else 0))
    (coeffs ++ [if isSin then 0 else Pt.getD j 0]).toArray
  let rows := (List.range (d + 1)).map rowS ++ (List.range (d + 1)).map rowC
  let m := gaussJordan n rows.toArray
  if !((List.range n).all (fun i => m[i]![i]! == 1)) then none
  else
    let q1 : UPoly := (List.range (d + 1)).map (fun i => m[i]![n]!)
    let q2 : UPoly := (List.range (d + 1)).map (fun i => m[d + 1 + i]![n]!)
    let x := Expr.var "x"
    let trigPart := Expr.add (Expr.mul (uToExpr "x" q1) (Expr.sin (Expr.mul (Expr.num b) x)))
                             (Expr.mul (uToExpr "x" q2) (Expr.cos (Expr.mul (Expr.num b) x)))
    some (Expr.mul (Expr.exp (Expr.mul (Expr.num a) x)) trigPart)

/-- 乘積 c·x^n·(e^{ax})·(sin 或 cos)（rest 必須為常數）的待定係數積分。 -/
def expTrigProduct (x : String) (c : Rat) (n : Int) (rest : Mono) (f g : Expr) (k j : Int) : Option Expr :=
  let restOk := rest.isEmpty
  if !restOk || n < 0 || k != 1 || j != 1 then none
  else
    let P : UPoly := List.replicate n.toNat 0 ++ [c]
    match f, g with
    | .exp ea, .sin sb => (do
        let a ← linearCoeff x ea
        let b ← linearCoeff x sb
        ansatzExpTrig a b P true)
    | .exp ea, .cos cb => (do
        let a ← linearCoeff x ea
        let b ← linearCoeff x cb
        ansatzExpTrig a b P false)
    | .sin sb, .exp ea => (do
        let a ← linearCoeff x ea
        let b ← linearCoeff x sb
        ansatzExpTrig a b P true)
    | .cos cb, .exp ea => (do
        let a ← linearCoeff x ea
        let b ← linearCoeff x cb
        ansatzExpTrig a b P false)
    | _, _ => none

/-- 多項式乘有理函數的積分（部分分式）。 -/
def ratTermIntegral (x : String) (c : Rat) (m : Mono) : Option Expr :=
  match termRationalAux x m with
  | none => none
  | some (n, d, rest) =>
    (integrateRatFun x (uScale c n) d).map (fun F => Expr.mul (fromPoly [(rest, 1)]) F)

mutual

/-- 不定積分（不含積分常數 C）。 -/
partial def integrate (x : String) (e : Expr) : Option Expr := do
  let parts ← (toPoly e).mapM (fun t => integrateTerm x t.1 t.2)
  pure (normalize (parts.foldl (fun acc t => Expr.add acc t) (Expr.num 0)))

partial def integrateTerm (x : String) (m : Mono) (c : Rat) : Option Expr :=
  let xa : Expr := .var x
  let n : Int := ((m.find? (fun p => p.1 == xa)).map (fun p => p.2)).getD 0
  let others : Mono := m.filter (fun p => !(p.1 == xa))
  let rest : Mono := others.filter (fun p => !((freeVars p.1).contains x))
  let dep : Mono := others.filter (fun p => (freeVars p.1).contains x)
  if dep.isEmpty then integratePower x c n rest
  else
    match integrateDep x c n rest dep with
    | some r => some r
    | none => ratTermIntegral x c m

partial def integrateDep (x : String) (c : Rat) (n : Int) (rest dep : Mono) : Option Expr :=
  let pE : Expr := Expr.mul (Expr.num c) (Expr.mul (fromPoly [(rest, 1)]) (Expr.pow (Expr.var x) n))
  match dep with
  | [(f, k)] => integrateOneAtom x pE n f k
  | [(f, k), (g, j)] =>
    match tanCase x pE n f k g j with
    | some r => some r
    | none => expTrigProduct x c n rest f g k j
  | _ => none

partial def integrateOneAtom (x : String) (pE : Expr) (n : Int) (f : Expr) (k : Int) : Option Expr :=
  match f with
  | .sqrt L => integrateSqrt x pE n L k
  | _ =>
    if k == 1 then integrateSingle x pE n f
    else if k == -1 then
      (match f with
        | .inv b => integrate x (Expr.mul pE b)
        | _ => none)
    else none

partial def integrateSingle (x : String) (pE : Expr) (n : Int) (f : Expr) : Option Expr :=
  if n < 0 then none
  else
    match f with
    | .sin _ => trigExpIntegral x pE n f
    | .cos _ => trigExpIntegral x pE n f
    | .exp _ => trigExpIntegral x pE n f
    | .log a => integrateLogTerm x pE a
    | .atan a => integrateAtanTerm x pE a
    | .inv b => if n == 0 then invIntegral x pE b else none
    | _ => none

partial def trigExpIntegral (x : String) (pE : Expr) (n : Int) (f : Expr) : Option Expr :=
  if n == 0 then (directAntideriv x f).map (fun G => Expr.mul pE G)
  else tabular x pE f

/-- 表格法：∫ P·G = P·H − ∫ P'·H，其中 H = ∫G。 -/
partial def tabular (x : String) (P G : Expr) : Option Expr :=
  if normalize P == Expr.num 0 then some (Expr.num 0)
  else do
    let H ← integrate x G
    let rest ← tabular x (diff x P) H
    pure (Expr.sub (Expr.mul P H) rest)

/-- ∫ P·log(ax+b) = Q·log(ax+b) − ∫ Q·a/(ax+b)，其中 Q = ∫P。 -/
partial def integrateLogTerm (x : String) (pE : Expr) (a : Expr) : Option Expr := do
  let p ← linearCoeffE x a
  let Q ← integrate x pE
  let R ← integrate x (Expr.mul (Expr.mul Q p) (Expr.inv a))
  pure (Expr.sub (Expr.mul Q (Expr.log a)) R)

/-- ∫ P·atan(a) = Q·atan(a) − ∫ Q·a'/(1+a²)，其中 Q = ∫P。 -/
partial def integrateAtanTerm (x : String) (pE : Expr) (a : Expr) : Option Expr := do
  let p ← linearCoeffE x a
  let Q ← integrate x pE
  let R ← integrate x (Expr.mul (Expr.mul Q p) (Expr.inv (Expr.add (Expr.num 1) (Expr.pow a 2))))
  pure (Expr.sub (Expr.mul Q (Expr.atan a)) R)

/-- sqrt(ax+b)^k 與多項式的積分（k 為奇數且 k ≥ -1）：令 u = sqrt(ax+b)。 -/
partial def integrateSqrt (x : String) (pE : Expr) (n : Int) (L : Expr) (k : Int) : Option Expr :=
  if decide (n < 0) || decide (k < -1) || Int.emod k 2 != 1 then none
  else do
    let a ← linearCoeff x L
    let b : Rat := ((toPoly L).filter (fun t => t.1.isEmpty)).foldl (fun s t => s + t.2) 0
    let uN := "_u"
    let xu : Expr := Expr.mul (Expr.add (Expr.pow (Expr.var uN) (2 : Int)) (Expr.num (-b))) (Expr.num ((1 : Rat) / a))
    let integrand : Expr := Expr.mul (Expr.num ((2 : Rat) / a)) (Expr.mul (subst x xu pE) (Expr.pow (Expr.var uN) (k + 1)))
    let F ← integrate uN integrand
    pure (normalize (subst uN (Expr.sqrt L) F))

end

/-- 定積分 ∫_a^b e dx（牛頓-萊布尼茲）。 -/
def defIntegral (x : String) (a b e : Expr) : Option Expr := do
  let F ← integrate x e
  pure (normalize (Expr.sub (subst x b F) (subst x a F)))

/-- 不定積分並加上積分常數 C。 -/
def indefinite (x : String) (e : Expr) : Option Expr :=
  (integrate x e).map (fun F => Expr.add F (Expr.var "C"))

/-- 極限的結果。 -/
inductive LimitRes where
  | finite (e : Expr)
  | posInf
  | negInf
  | undefined
  | unknown
  deriving Repr

/-- 去除 x = a 處的共同零點。 -/
partial def cancelCommon (N D : UPoly) (a : Rat) : UPoly × UPoly :=
  if uEval N a == 0 && uEval D a == 0 then
    cancelCommon (uDivmod N [-a, 1]).1 (uDivmod D [-a, 1]).1 a
  else (N, D)

/-- D 在 a 處的零點重數，以及除去 (x-a)^m 後的 D。 -/
partial def poleOrder (D : UPoly) (a : Rat) (m : Nat) : Nat × UPoly :=
  if uEval D a == 0 then poleOrder (uDivmod D [-a, 1]).1 a (m + 1) else (m, D)

/-- 有理函數在有限點 a 的極限（side：1 右極限、-1 左極限、0 雙側）。 -/
def ratLimitPoint (N0 D0 : UPoly) (a : Rat) (side : Int) : LimitRes :=
  if uIsZero N0 then .finite (Expr.num 0)
  else
    let cd := cancelCommon N0 D0 a
    let N := cd.1
    let D := cd.2
    let nv := uEval N a
    let dv := uEval D a
    if dv != 0 then .finite (Expr.num (nv / dv))
    else
      let po := poleOrder D a 0
      let m := po.1
      let D1 := po.2
      let s : Rat := nv / uEval D1 a
      if side == 0 && m % 2 == 1 then .undefined
      else
        let sideSign : Rat := if side == -1 && m % 2 == 1 then -1 else 1
        if s * sideSign > 0 then .posInf else .negInf

/-- 有理函數在 ±∞ 的極限。 -/
def ratLimitInf (N0 D0 : UPoly) (pos : Bool) : LimitRes :=
  let N := uTrim (if pos then N0 else uNegX N0)
  let D := uTrim (if pos then D0 else uNegX D0)
  if uIsZero N then .finite (Expr.num 0)
  else
    let dN := uDeg N
    let dD := uDeg D
    let ratio := uLead N / uLead D
    if dN < dD then .finite (Expr.num 0)
    else if dN == dD then .finite (Expr.num ratio)
    else if ratio > 0 then .posInf else .negInf

/-- 有限點極限的通用方法：代入、0/0 用羅必達（僅限超越函數）。 -/
partial def limitAt (x : String) (a : Expr) (fuel : Nat) (e : Expr) : Option Expr :=
  match fuel with
  | 0 => none
  | k + 1 =>
    let (nu, de) := (match e with
      | .mul p (.inv q) => (p, q)
      | .inv q => (Expr.num 1, q)
      | _ => (e, Expr.num 1))
    let nv := normalize (subst x a nu)
    let dv := normalize (subst x a de)
    if nv == Expr.num 0 && dv == Expr.num 0 then
      limitAt x a k (Expr.mul (diff x nu) (Expr.inv (diff x de)))
    else if anyNode (fun t => match t with
        | .inv (.num q) => q == 0
        | .log (.num q) => q == 0
        | _ => false) nv
      || anyNode (fun t => match t with
        | .inv (.num q) => q == 0
        | .log (.num q) => q == 0
        | _ => false) dv
      || dv == Expr.num 0 then none
    else some (normalize (Expr.mul nv (Expr.inv dv)))

/-- 極限（一般形式）：有理函數走精確路線；其餘以代入與羅必達處理。 -/
def limitEx (x : String) (e : Expr) (a : Expr) (side : Int) : LimitRes :=
  match a, ratOfExpr x e with
  | .num q, some nd =>
    let r := reduceFrac nd.1 nd.2
    ratLimitPoint r.1 r.2 q side
  | _, _ =>
    match limitAt x a 12 e with
    | some v => .finite v
    | none => .unknown

/-- 在 ±∞ 的極限（僅有理函數）。 -/
def limitInfEx (x : String) (e : Expr) (pos : Bool) : LimitRes :=
  match ratOfExpr x e with
  | some nd =>
    let r := reduceFrac nd.1 nd.2
    ratLimitInf r.1 r.2 pos
  | none => .unknown

/-- 雙側有限極限，只回傳有限值。 -/
def limit (x : String) (a e : Expr) : Option Expr :=
  match limitEx x e a 0 with
  | .finite v => some v
  | _ => none

/-- 前 k 階導數的列表：[e, e', e'', ...]。 -/
def nthDerivs (x : String) : Nat → Expr → List Expr
  | 0, e => [e]
  | k + 1, e => e :: nthDerivs x k (diff x e)

def factorial : Nat → Nat
  | 0 => 1
  | k + 1 => (k + 1) * factorial k

/-- 在 x = a 處展開到 n 階的 Taylor 多項式。 -/
def taylor (x : String) (a : Expr) (n : Nat) (e : Expr) : Expr :=
  let ds := nthDerivs x n e
  let terms := (ds.zip (List.range (n + 1))).map (fun p =>
    Expr.mul (Expr.mul (subst x a p.1) (Expr.pow (Expr.add (Expr.var x) (Expr.neg a)) (p.2 : Int)))
      (Expr.num (1 / ((factorial p.2 : Nat) : Rat))))
  normalize (terms.foldl (fun acc t => Expr.add acc t) (Expr.num 0))

end Sym
