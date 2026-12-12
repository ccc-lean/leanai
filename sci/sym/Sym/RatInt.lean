import Sym.Univ

namespace Sym

/-- 冪次原子 a^k 的分子與分母。a 必須是 x 的多項式，或某多項式的倒數（inv b）。 -/
def atomRat (x : String) (a : Expr) (k : Int) : Option (UPoly × UPoly) :=
  match a with
  | .inv b =>
    (coeffsIn x b).map (fun P =>
      if k > 0 then ([1], uPow P k.toNat) else (uPow P (-k).toNat, [1]))
  | _ =>
    (coeffsIn x a).map (fun P =>
      if k > 0 then (uPow P k.toNat, [1]) else ([1], uPow P (-k).toNat))

/-- 單項式中 x 相關的因子化為分子與分母；其餘（與 x 無關）的因子保留為 rest。 -/
def termRationalAux (x : String) : Mono → Option (UPoly × UPoly × Mono)
  | [] => some ([1], [1], [])
  | (a, k) :: rest =>
    match termRationalAux x rest with
    | none => none
    | some (n0, d0, r0) =>
      if (freeVars a).contains x then
        (atomRat x a k).map (fun nd => (uMul n0 nd.1, uMul d0 nd.2, r0))
      else some (n0, d0, (a, k) :: r0)

/-- 單項式 c·m 的有理函數表示；只接受 rest 為空的情形（用於極限）。 -/
def ratTermOf (x : String) (t : Mono × Rat) : Option (UPoly × UPoly) :=
  match termRationalAux x t.1 with
  | some (n, d, rest) => if rest.isEmpty then some (uScale t.2 n, d) else none
  | none => none

/-- 整個表達式化為 N/D（僅限 x 的有理函數，係數為有理數）。 -/
def ratOfExpr (x : String) (e : Expr) : Option (UPoly × UPoly) :=
  match (toPoly e).mapM (fun t => ratTermOf x t) with
  | none => none
  | some parts =>
    some (parts.foldl (fun (acc : UPoly × UPoly) (nd : UPoly × UPoly) =>
      (uAdd (uMul acc.1 nd.2) (uMul nd.1 acc.2), uMul acc.2 nd.2)) ([], [1]))

/-- 約去分子與分母的公因式。 -/
def reduceFrac (N D : UPoly) : UPoly × UPoly :=
  if uIsZero N then ([], [1])
  else
    let g := uGcd N D
    match uExactDiv N g, uExactDiv D g with
    | some n, some d => (n, d)
    | _, _ => (N, D)

/-- 多項式的不定積分（直接構造，不含常數）。 -/
def intPolyExpr (x : String) (p : UPoly) : Expr :=
  ((List.range p.length).map (fun k =>
    Expr.mul (Expr.num (p.getD k 0 / ((k + 1 : Nat) : Rat))) (Expr.pow (Expr.var x) ((k + 1 : Nat) : Int)))).foldl
    (fun acc t => Expr.add acc t) (Expr.num 0)

/-- 線性式 x + a0。 -/
def linPlus (x : String) (a0 : Rat) : Expr :=
  if a0 == 0 then Expr.var x
  else if a0 > 0 then Expr.add (Expr.var x) (Expr.num a0)
  else Expr.add (Expr.var x) (Expr.neg (Expr.num (-a0)))

/-- 部分分式的項：一次因式的冪 (x+a)^j，或二次不可約因式 (x²+px+q)。 -/
inductive PartKind where
  | lin : UPoly → Nat → PartKind
  | quad : UPoly → PartKind

/-- 一個因式群組的部分分式項與對應的基底多項式。 -/
def partsOf (Dm : UPoly) (g : UPoly × Nat) : Option (List (PartKind × List UPoly)) :=
  let f := g.1
  let m := g.2
  if uDeg f == 1 then
    some ((List.range m).map (fun i => (PartKind.lin f (i + 1), [(uDivmod Dm (uPow f (i + 1))).1])))
  else if uDeg f == 2 && m == 1 then
    let q := (uDivmod Dm f).1
    some [(PartKind.quad f, [uMul [0, 1] q, q])]
  else none

def linTerm (x : String) (f : UPoly) (j : Nat) (A : Rat) : Expr :=
  let lin := linPlus x (f.getD 0 0)
  if j == 1 then Expr.mul (Expr.num A) (Expr.log lin)
  else
    Expr.mul (Expr.num (A / ((1 - (j : Int) : Int) : Rat))) (Expr.pow lin (1 - (j : Int)))

/-- (Bx + C)/(x² + px + q) 的積分，其中 q - p²/4 > 0。 -/
def quadTerm (x : String) (f : UPoly) (B C : Rat) : Option Expr :=
  let q := f.getD 0 0
  let p := f.getD 1 0
  let s2 := q - p * p / 4
  if s2 ≤ 0 then none
  else
    let K := C - B * p / 2
    let sq := Expr.inv (Expr.sqrt (Expr.num s2))
    let logPart := Expr.mul (Expr.num (B / 2)) (Expr.log (uToExpr x f))
    let arg := Expr.mul (Expr.add (Expr.var x) (Expr.num (p / 2))) sq
    some (Expr.add logPart (Expr.mul (Expr.num K) (Expr.mul sq (Expr.atan arg))))

/-- 依項種類消耗解向量。 -/
def buildParts (x : String) : List PartKind → List Rat → Option (List Expr)
  | [], _ => some []
  | PartKind.lin f j :: ks, A :: rest => do
    let es ← buildParts x ks rest
    pure (linTerm x f j A :: es)
  | PartKind.quad f :: ks, B :: C :: rest => do
    let e ← quadTerm x f B C
    let es ← buildParts x ks rest
    pure (e :: es)
  | _, _ => none

/-- 有理函數 N/D 的不定積分（部分分式分解）。 -/
def integrateRatFun (x : String) (N D0 : UPoly) : Option Expr :=
  let D := uTrim D0
  let Nn := uTrim N
  if D.isEmpty then none
  else if uDeg D == 0 then some (intPolyExpr x (uScale (1 / D.getD 0 1) Nn))
  else
    let qr := uDivmod Nn D
    let lc := uLead D
    let Dm := uMonic D
    let d := uDeg Dm
    let r' := uScale ((1 : Rat) / lc) qr.2
    let fr := factorQ Dm
    match (groupFactors fr.2).mapM (partsOf Dm) with
    | none => none
    | some groups =>
      let flat := groups.foldl (fun (acc : List (PartKind × List UPoly)) (g : List (PartKind × List UPoly)) => acc ++ g) []
      let kinds := flat.map (fun p => p.1)
      let bas := flat.foldl (fun (acc : List UPoly) (p : PartKind × List UPoly) => acc ++ p.2) []
      let count := kinds.foldl (fun (acc : Nat) (k : PartKind) =>
        match k with
        | .lin _ _ => acc + 1
        | .quad _ => acc + 2) 0
      if count != d || d == 0 then none
      else
        let rows := (List.range d).map (fun i =>
          (bas.map (fun b => b.getD i 0)) ++ [r'.getD i 0])
        let m := gaussJordan d (rows.map (fun r => r.toArray)).toArray
        let pivotsOk := (List.range d).all (fun i => m[i]![i]! == 1)
        if !pivotsOk then none
        else
          let sol : List Rat := (List.range d).map (fun i => m[i]![d]!)
          match buildParts x kinds sol with
          | none => none
          | some es => some (es.foldl (fun acc e => Expr.add acc e) (intPolyExpr x qr.1))

end Sym
