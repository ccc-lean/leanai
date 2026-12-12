import Sym.Poly

namespace Sym

/-- 一元有理係數多項式（係數由低次到高次）。 -/
abbrev UPoly := List Rat

def uTrim (p : UPoly) : UPoly := (p.reverse.dropWhile (fun c => c == 0)).reverse
def uIsZero (p : UPoly) : Bool := (uTrim p).isEmpty
def uDeg (p : UPoly) : Nat := (uTrim p).length - 1
def uLead (p : UPoly) : Rat := ((uTrim p).getLast?).getD 0

def uAdd (p q : UPoly) : UPoly :=
  (List.range (max p.length q.length)).map (fun i => p.getD i 0 + q.getD i 0)

def uScale (c : Rat) (p : UPoly) : UPoly := p.map (fun a => c * a)

def uSub (p q : UPoly) : UPoly := uAdd p (uScale (-1) q)

def uMul : UPoly → UPoly → UPoly
  | [], _ => []
  | a :: ps, q => uAdd (uScale a q) (0 :: uMul ps q)

def uPow (p : UPoly) : Nat → UPoly
  | 0 => [1]
  | k + 1 => uMul (uPow p k) p

def uEval (p : UPoly) (t : Rat) : Rat := p.reverse.foldl (fun acc c => acc * t + c) 0

def uMonic (p : UPoly) : UPoly :=
  if uIsZero p then [] else uScale ((1 : Rat) / uLead p) (uTrim p)

/-- p(-x) 的係數。 -/
def uNegX (p : UPoly) : UPoly :=
  (List.range p.length).map (fun i => if i % 2 == 0 then p.getD i 0 else -p.getD i 0)

partial def uDivmod (n d : UPoly) : UPoly × UPoly :=
  let nt := uTrim n
  let dt := uTrim d
  if dt.isEmpty then ([], nt)
  else if nt.length < dt.length then ([], nt)
  else
    let k := nt.length - dt.length
    let c := nt.getLast! / dt.getLast!
    let sub := uSub nt (uScale c (List.replicate k 0 ++ dt))
    let qr := uDivmod sub dt
    (uAdd (List.replicate k 0 ++ [c]) qr.1, qr.2)

/-- 精確除法；有餘式時回傳 none。 -/
def uExactDiv (n d : UPoly) : Option UPoly :=
  let qr := uDivmod n d
  if uIsZero qr.2 then some qr.1 else none

partial def uGcd (a b : UPoly) : UPoly :=
  if uIsZero b then uMonic a else uGcd b (uDivmod a b).2

/-- Lagrange 內插。 -/
def uInterpolate (pts : List (Rat × Rat)) : UPoly :=
  pts.foldl (fun (acc : UPoly) (pt : Rat × Rat) =>
    let others := pts.filter (fun q => q.1 != pt.1)
    let basis := others.foldl (fun (b : UPoly) (q : Rat × Rat) => uMul b [-q.1, 1]) [1]
    let denom := others.foldl (fun (d : Rat) (q : Rat × Rat) => d * (pt.1 - q.1)) 1
    uAdd acc (uScale (pt.2 / denom) basis)) []

/-- 取出 e 關於 x 的係數表（由低次到高次）。非單一變數多項式時回傳 none。 -/
def coeffsIn (x : String) (e : Expr) : Option (List Rat) :=
  let xa : Expr := .var x
  let raw : Option (List (Nat × Rat)) :=
    (toPoly e).mapM (fun t =>
      match t.1 with
      | [] => some (0, t.2)
      | [(a, k)] => if a == xa && k ≥ 0 then some (k.toNat, t.2) else none
      | _ => none)
  match raw with
  | none => none
  | some cs =>
    let d := cs.foldl (fun acc p => max acc p.1) 0
    some ((List.range (d + 1)).map fun i =>
      (cs.filter (fun p => p.1 == i)).foldl (fun s p => s + p.2) 0)

/-- 單項 c·x^k。 -/
def polyTerm (x : String) (c : Rat) (k : Nat) : Expr :=
  if k == 0 then Expr.num c
  else
    let xp := if k == 1 then Expr.var x else Expr.pow (Expr.var x) (k : Int)
    if c == 1 then xp else Expr.mul (Expr.num c) xp

/-- 係數（高次到低次）轉為表達式，負項以減號表示。 -/
def polyExprHL (x : String) (cs : List Rat) : Expr :=
  let n := cs.length
  let ts := (((List.range n).zip cs).filter (fun p => p.2 != 0)).map (fun p =>
    if p.2 < 0 then Expr.neg (polyTerm x (-p.2) (n - 1 - p.1))
    else polyTerm x p.2 (n - 1 - p.1))
  match ts with
  | [] => Expr.num 0
  | t :: rest => rest.foldl (fun acc u => Expr.add acc u) t

/-- 係數（低次到高次）轉為表達式。 -/
def uToExpr (x : String) (p : UPoly) : Expr := polyExprHL x p.reverse

def gaussJordan (n : Nat) (rows : Array (Array Rat)) : Array (Array Rat) := Id.run do
  let mut m := rows
  let mut r := 0
  for c in [0:n] do
    let mut piv : Option Nat := none
    for i in [r:m.size] do
      if piv.isNone && m[i]![c]! != 0 then
        piv := some i
    match piv with
    | none => pure ()
    | some p =>
      let tmp := m[r]!
      m := m.set! r m[p]!
      m := m.set! p tmp
      let pr := m[r]!
      let pv := pr[c]!
      let pr' := pr.map (fun v => v / pv)
      m := m.set! r pr'
      for i in [0:m.size] do
        if i != r then
          let f := m[i]![c]!
          if f != 0 then
            m := m.set! i (List.zipWith (fun a b => a - f * b) (m[i]!).toList pr'.toList).toArray
      r := r + 1
  return m

/-- 行列式（高斯消去，有理數）。 -/
def detRat (n : Nat) (rows : Array (Array Rat)) : Rat := Id.run do
  let mut m := rows
  let mut det : Rat := 1
  for c in [0:n] do
    let mut piv : Option Nat := none
    for i in [c:n] do
      if piv.isNone && m[i]![c]! != 0 then
        piv := some i
    match piv with
    | none => det := 0
    | some p =>
      if p != c then
        let tmp := m[c]!
        m := m.set! c m[p]!
        m := m.set! p tmp
        det := -det
      let pv := m[c]![c]!
      det := det * pv
      for i in [c+1:n] do
        let f := m[i]![c]! / pv
        if f != 0 then
          m := m.set! i (List.zipWith (fun a b => a - f * b) (m[i]!).toList (m[c]!).toList).toArray
  return det

def natDivisors (n : Nat) : List Nat :=
  if n == 0 || n > 100000 then []
  else (List.range (n + 1)).filter (fun d => d ≥ 1 && n % d == 0)

def signedDivs (v : Rat) : List Rat :=
  (natDivisors v.num.natAbs).foldl (fun (acc : List Rat) (d : Nat) => acc ++ [(d : Rat), -(d : Rat)]) []

def cartesian : List (List Rat) → List (List Rat)
  | [] => [[]]
  | xs :: rest => xs.foldr (fun x acc => (cartesian rest).map (fun t => x :: t) ++ acc) []

/-- 整係數多項式的有理根候選（有理根定理）並篩選。 -/
def uRatRoots (p : UPoly) : List Rat :=
  let t := uTrim p
  let a0 := (t.headD 0).num.natAbs
  let an := (uLead t).num.natAbs
  let ps := natDivisors a0
  let qs := natDivisors an
  let cands := ps.foldl (fun (acc : List Rat) (a : Nat) =>
    qs.foldl (fun (acc' : List Rat) (b : Nat) => acc' ++ [(a : Rat) / (b : Rat), -((a : Rat) / (b : Rat))]) acc) []
  (cands.filter (fun r => uEval t r == 0)).eraseDups

def uIntegerize (p : UPoly) : UPoly :=
  let L : Nat := (uTrim p).foldl (fun acc c => Nat.lcm acc c.den) 1
  p.map (fun c => c * (L : Rat))

/-- Kronecker 方法：尋找次數為 k 的整係數因式。 -/
def uKronecker (p : UPoly) (k : Nat) : Option UPoly :=
  let pts : List Rat := List.map (fun (i : Nat) => (i : Rat)) (List.range (k + 1))
  let vals := pts.map (fun t => uEval p t)
  if vals.any (fun v => v == 0) then none
  else
    let cand := vals.map signedDivs
    if (cand.map List.length).foldl (fun a b => a * b) 1 > 200000 then none
    else
      (cartesian cand).findSome? (fun ys =>
        let g := uTrim (uInterpolate (List.zip pts ys))
        if g.length == k + 1 && uIsZero (uDivmod p g).2 then some g else none)

mutual

/-- 把整係數多項式分解為有理係數不可約因式（未單位化）。 -/
partial def factorIntPoly (p : UPoly) : List UPoly :=
  let t := uTrim (uIntegerize p)
  if uDeg t == 0 then []
  else if t.headD 1 == 0 then [[0, 1]] ++ factorIntPoly (t.drop 1)
  else if uDeg t == 1 then [t]
  else rootOrKron t

partial def rootOrKron (t : UPoly) : List UPoly :=
  match uRatRoots t with
  | r :: _ => [[-r, 1]] ++ factorIntPoly (uDivmod t [-r, 1]).1
  | [] => kronSplit t

partial def kronSplit (t : UPoly) : List UPoly :=
  match ((List.range (uDeg t / 2)).map (fun i => i + 1)).findSome? (fun k => uKronecker t k) with
  | some g => factorIntPoly g ++ factorIntPoly (uDivmod t g).1
  | none => [t]

end

/-- 因式分解：回傳首項係數與單位化的不可約因式（可重複）。 -/
def factorQ (p : UPoly) : Rat × List UPoly :=
  let t := uTrim p
  if t.isEmpty then (0, []) else (uLead t, (factorIntPoly t).map uMonic)

/-- 把重複的因式合併為 (因式, 次數)。 -/
def groupFactors (fs : List UPoly) : List (UPoly × Nat) :=
  fs.foldl (fun (acc : List (UPoly × Nat)) (f : UPoly) =>
    if acc.any (fun g => g.1 == f) then acc.map (fun g => if g.1 == f then (g.1, g.2 + 1) else g)
    else acc ++ [(f, 1)]) []

end Sym
