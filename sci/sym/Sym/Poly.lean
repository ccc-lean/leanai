import Sym.Expr

namespace Sym

/-- 單項式：(原子, 整數次數) 的列表。 -/
abbrev Mono := List (Expr × Int)

/-- 多項式：(單項式, 有理係數) 的列表，依次數由高到低排序，無零係數。 -/
abbrev Poly := List (Mono × Rat)

def monoKey (m : Mono) : String :=
  String.intercalate "*" (m.map fun p => toString p.1 ++ "^" ++ toString p.2)

def monoDeg (m : Mono) : Int := m.foldl (fun s p => s + p.2) 0

/-- 排序：總次數高的在前，同次數再依字串排序。 -/
def monoLt (a b : Mono) : Bool :=
  if monoDeg a != monoDeg b then decide (monoDeg a > monoDeg b)
  else decide (monoKey a < monoKey b)

private def addAtomRaw : Mono → (Expr × Int) → Mono
  | [], p => [p]
  | (b, k) :: rest, (a, n) =>
    if a == b then (if k + n == 0 then rest else (b, k + n) :: rest)
    else if toString a < toString b then (a, n) :: (b, k) :: rest
    else (b, k) :: addAtomRaw rest (a, n)

/-- 把原子 `a^n` 乘入單項式。 -/
def addAtom (m : Mono) (p : Expr × Int) : Mono :=
  if p.2 == 0 then m else addAtomRaw m p

def monoMul (m₁ m₂ : Mono) : Mono := m₂.foldl addAtom m₁

def monoPow (m : Mono) (k : Int) : Mono :=
  if k == 0 then [] else m.map fun p => (p.1, p.2 * k)

def ratZPow (r : Rat) (m : Int) : Rat :=
  if m ≥ 0 then r ^ m.toNat else (r ^ m.natAbs)⁻¹

/-- 根號原子的化簡：sqrt(q)^k = q^(k/2) · sqrt(q)^(k mod 2)。 -/
def reduceSqrtAtoms : Mono → Rat → Mono × Rat
  | [], c => ([], c)
  | (a, k) :: rest, c =>
    let r := reduceSqrtAtoms rest c
    match a with
    | .sqrt (.num q) =>
      let coef := r.2 * ratZPow q (Int.ediv k 2)
      if Int.emod k 2 == 0 then (r.1, coef) else (addAtom r.1 (a, 1), coef)
    | _ => (addAtom r.1 (a, k), r.2)

def normTerm (t : Mono × Rat) : Mono × Rat := reduceSqrtAtoms t.1 t.2

private def addTermRaw : Poly → (Mono × Rat) → Poly
  | [], t => if t.2 == 0 then [] else [t]
  | (m, c) :: rest, t =>
    if m == t.1 then (if c + t.2 == 0 then rest else (m, c + t.2) :: rest)
    else if monoLt t.1 m then (if t.2 == 0 then (m, c) :: rest else t :: (m, c) :: rest)
    else (m, c) :: addTermRaw rest t

/-- 把一項加入多項式，合併同類項並保持排序。 -/
def addTerm (p : Poly) (t : Mono × Rat) : Poly := addTermRaw p (normTerm t)

def polyAdd (p q : Poly) : Poly := q.foldl addTerm p

def polyMul (p q : Poly) : Poly :=
  p.foldl (fun acc t => q.foldl (fun acc' u => addTerm acc' (monoMul t.1 u.1, t.2 * u.2)) acc) []

def polyNeg (p : Poly) : Poly := p.map fun t => (t.1, -t.2)

def polyOne : Poly := [([], 1)]

def polyPow (p : Poly) : Nat → Poly
  | 0 => polyOne
  | n + 1 => polyMul (polyPow p n) p

def atomP (a : Expr) : Poly := [([(a, 1)], 1)]

/-- 把 `a^n` 轉成因子表達式（n > 0）。 -/
def factorE (p : Expr × Int) : Expr :=
  if p.2 == 1 then p.1 else Expr.pow p.1 p.2

/-- 原子 `inv b` 的指數 n 等價於 `b` 的指數 -n；其他原子保持不變。 -/
def baseExp (p : Expr × Int) : Expr × Int :=
  match p.1 with
  | .inv b => (b, -p.2)
  | _ => (p.1, p.2)

def numerAtoms (m : Mono) : Mono := (m.map baseExp).filter (fun p => p.2 > 0)

def denomAtoms (m : Mono) : Mono :=
  ((m.map baseExp).filter (fun p => p.2 < 0)).map (fun p => (p.1, -p.2))

def productOf (m : Mono) : Option Expr :=
  match m with
  | [] => none
  | p :: ps => some (ps.foldl (fun acc q => Expr.mul acc (factorE q)) (factorE p))

/-- 把係數乘到乘積鏈的最左邊，輸出 `a*x*y` 而非 `a*(x*y)`。 -/
def scaleExpr (a : Rat) : Expr → Expr
  | .mul l r => Expr.mul (scaleExpr a l) r
  | e => Expr.mul (Expr.num a) e

def termBody (m : Mono) (a : Rat) : Expr :=
  let num := productOf (numerAtoms m)
  let den := productOf (denomAtoms m)
  match num, den with
  | none, none => Expr.num a
  | some n, none => if a == 1 then n else scaleExpr a n
  | none, some d => if a == 1 then Expr.inv d else Expr.mul (Expr.num a) (Expr.inv d)
  | some n, some d => Expr.mul (if a == 1 then n else scaleExpr a n) (Expr.inv d)

def termExpr (t : Mono × Rat) : Expr :=
  let a : Rat := if t.2 < 0 then -t.2 else t.2
  if t.2 < 0 then Expr.neg (termBody t.1 a) else termBody t.1 a

/-- 多項式轉回標準形式的表達式。 -/
def fromPoly (p : Poly) : Expr :=
  match p with
  | [] => Expr.num 0
  | t :: ts => ts.foldl (fun acc u => Expr.add acc (termExpr u)) (termExpr t)

/-- 倒數：單項式直接反轉指數；多項式則保留為 `inv` 原子。 -/
def invPoly : Poly → Poly
  | [] => atomP (Expr.inv (Expr.num 0))
  | [(m, c)] => [normTerm (monoPow m (-1), c⁻¹)]
  | p => atomP (Expr.inv (fromPoly p))

def powPoly (p : Poly) : Int → Poly
  | .ofNat n => polyPow p n
  | .negSucc n => invPoly (polyPow p (n + 1))

partial def squareFreeAux (d n s : Nat) : Nat × Nat :=
  if d * d > n then (s, n)
  else if n % (d * d) == 0 then squareFreeAux d (n / (d * d)) (s * d)
  else squareFreeAux (d + 1) n s

/-- n = s² · r，r 無平方因子。 -/
def squareFree (n : Nat) : Nat × Nat := squareFreeAux 2 n 1

/-- 有理數 q > 0 的平方根：化為 s·sqrt(r)。 -/
def sqrtRatP (q : Rat) : Poly :=
  let n := q.num.toNat * q.den
  let sr := squareFree n
  let coeff : Rat := (sr.1 : Rat) / (q.den : Rat)
  if sr.2 == 1 then [([], coeff)]
  else [([(Expr.sqrt (Expr.num (sr.2 : Rat)), 1)], coeff)]

def sqrtP : Expr → Poly
  | .num q =>
    if q < 0 then atomP (Expr.sqrt (Expr.num q))
    else if q == 0 then []
    else sqrtRatP q
  | e => atomP (Expr.sqrt e)

/-- 若表達式是 c·pi（c 有理數），回傳 c。 -/
def piCoeffE : Expr → Option Rat
  | .var "pi" => some 1
  | .mul (.num c) (.var "pi") => some c
  | .neg e => (piCoeffE e).map (fun c => -c)
  | _ => none

def scaleP (c : Rat) (p : Poly) : Poly := polyMul [([], c)] p

/-- sin(θ) 在 θ = s·π/12（s = 0…6）的精確值。 -/
def sinBase (s : Int) : Poly :=
  if s == 0 then []
  else if s == 1 then polyAdd (scaleP (1/4) (sqrtP (Expr.num 6))) (scaleP (-1/4) (sqrtP (Expr.num 2)))
  else if s == 2 then scaleP (1/2) polyOne
  else if s == 3 then scaleP (1/2) (sqrtP (Expr.num 2))
  else if s == 4 then scaleP (1/2) (sqrtP (Expr.num 3))
  else if s == 5 then polyAdd (scaleP (1/4) (sqrtP (Expr.num 6))) (scaleP (1/4) (sqrtP (Expr.num 2)))
  else polyOne

/-- sin(kπ/12) 的精確值（k 為整數）。 -/
def sinPi12 (k : Int) : Poly :=
  let r := Int.emod k 24
  let negSign := decide (r ≥ 12)
  let r' := if negSign then r - 12 else r
  let s := if r' > 6 then 12 - r' else r'
  let p := sinBase s
  if negSign then polyNeg p else p

def cosPi12 (k : Int) : Poly := sinPi12 (k + 6)

/-- sin(c·π) 與 cos(c·π)：當 12c 為整數時給出精確值，否則保留為原子。 -/
def sinE (na : Expr) : Poly :=
  match piCoeffE na with
  | some c => if (c * 12).den == 1 then sinPi12 (c * 12).num else atomP (Expr.sin na)
  | none => atomP (Expr.sin na)

def cosE (na : Expr) : Poly :=
  match piCoeffE na with
  | some c => if (c * 12).den == 1 then cosPi12 (c * 12).num else atomP (Expr.cos na)
  | none => atomP (Expr.cos na)

def sinP : Expr → Poly
  | .num q => if q == 0 then [] else atomP (Expr.sin (Expr.num q))
  | .neg b => polyNeg (sinP b)
  | e => atomP (Expr.sin e)

def cosP : Expr → Poly
  | .num q => if q == 0 then polyOne else atomP (Expr.cos (Expr.num q))
  | .neg b => cosP b
  | e => atomP (Expr.cos e)

/-- 若 e = sin(a)^2 的一個因子，回傳 sin(a)。 -/
def sinSqOf (p : Expr × Int) : Option Expr :=
  match p.1 with
  | .sin a => if p.2 == 2 then some (Expr.sin a) else none
  | _ => none

def sinToCos : Expr → Expr
  | .sin a => Expr.cos a
  | e => e

/-- 尋找 M·sin²a + M·cos²a 的配對並化為 M。 -/
def pythagStep (p : Poly) (m : Mono) (c : Rat) (s : Expr) : Option Poly :=
  let base := m.filter (fun q => !(q.1 == s && q.2 == 2))
  let partner := addAtom base (sinToCos s, 2)
  match p.find? (fun t => t.1 == partner) with
  | some t =>
    if t.2 == c then some (addTerm (p.filter (fun u => !(u.1 == m) && !(u.1 == partner))) (base, c))
    else none
  | none => none

def pythagFirst (p : Poly) : Option Poly :=
  p.findSome? (fun t => (t.1.findSome? sinSqOf).bind (fun s => pythagStep p t.1 t.2 s))

partial def pythagPoly (p : Poly) : Poly :=
  match pythagFirst p with
  | some q => pythagPoly q
  | none => p

mutual

/-- 把表達式轉為標準多項式。三角、指數、對數、根號與多項式倒數視為原子。 -/
partial def toPoly : Expr → Poly
  | .num q => if q == 0 then [] else [([], q)]
  | .var x => atomP (.var x)
  | .add a b => polyAdd (toPoly a) (toPoly b)
  | .mul a b => polyMul (toPoly a) (toPoly b)
  | .neg a => polyNeg (toPoly a)
  | .inv a => invPoly (toPoly a)
  | .pow a k => powPoly (toPoly a) k
  | .sin a => sinE (normalize a)
  | .cos a => cosE (normalize a)
  | .exp a =>
    let na := normalize a
    if na == Expr.num 0 then polyOne else atomP (Expr.exp na)
  | .log a =>
    let na := normalize a
    if let .exp b := na then toPoly b
    else if na == Expr.num 1 then [] else atomP (Expr.log na)
  | .tan a => polyMul (sinP (normalize a)) (invPoly (cosP (normalize a)))
  | .atan a =>
    let na := normalize a
    if na == Expr.num 0 then [] else atomP (Expr.atan na)
  | .sqrt a => sqrtP (normalize a)

/-- 標準形式：展開、合併同類項、套用 sin²+cos²=1。 -/
partial def normalize (e : Expr) : Expr := fromPoly (pythagPoly (toPoly e))

end

end Sym
