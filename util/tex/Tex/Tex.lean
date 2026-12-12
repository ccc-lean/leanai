import Lean
open Lean Meta Elab Command

/-!
# Tex：把 Lean 4 的項與定理陳述轉成 LaTeX

- 以優先順序決定括號（不做多餘的括號）。
- 支援：量詞、λ、邏輯、比較、算術、冪、分數、取模、整除、列表、數對、if-then-else、
  後繼、字串，以及一般函數應用。
- 名稱跳脫：下標（`x_1`）、撇號（`x'`）、希臘字母（`α`）、底線與未知常數。
-/

namespace Tex

/-- 轉換結果：優先順序（越大越緊密）與 LaTeX 字串。 -/
structure R where
  prec : Nat
  s : String

/-- 原子（最高優先順序，不需要括號）。 -/
def atomR (s : String) : R := ⟨1000, s⟩

/-- 若子式優先順序低於 m，加上括號。 -/
def need (r : R) (m : Nat) : String :=
  if r.prec < m then "(" ++ r.s ++ ")" else r.s

/-- 中置二元運算。kind：0 左結合，1 右結合，2 不結合（關係式）。 -/
def infixR (op : String) (p kind : Nat) (l r : R) : R :=
  let lm := if kind == 1 || kind == 2 then p + 1 else p
  let rm := if kind == 0 || kind == 2 then p + 1 else p
  ⟨p, need l lm ++ " " ++ op ++ " " ++ need r rm⟩

def greekMap : List (Char × String) :=
  [('α', "\\alpha"), ('β', "\\beta"), ('γ', "\\gamma"), ('δ', "\\delta"),
   ('ε', "\\varepsilon"), ('ζ', "\\zeta"), ('η', "\\eta"), ('θ', "\\theta"),
   ('ι', "\\iota"), ('κ', "\\kappa"), ('λ', "\\lambda"), ('μ', "\\mu"),
   ('ν', "\\nu"), ('ξ', "\\xi"), ('π', "\\pi"), ('ρ', "\\rho"), ('σ', "\\sigma"),
   ('τ', "\\tau"), ('φ', "\\varphi"), ('χ', "\\chi"), ('ψ', "\\psi"), ('ω', "\\omega"),
   ('Γ', "\\Gamma"), ('Δ', "\\Delta"), ('Σ', "\\Sigma"), ('Π', "\\Pi"), ('Ω', "\\Omega")]

/-- 單一字元的 LaTeX 寫法。 -/
def escChar (c : Char) : String :=
  match greekMap.lookup c with
  | some s => s
  | none => if c == '\'' then "^{\\prime}" else c.toString

/-- 變數名稱：`x_1` → `x_{1}`；多字母名稱使用 \mathrm。 -/
def varName (s : String) : String :=
  match s.splitOn "_" with
  | [] => ""
  | base :: rest =>
    let b := String.join (base.toList.map escChar)
    let plainLen := (base.replace "'" "").length
    let bodyStr := if plainLen > 1 && rest.isEmpty then "\\mathrm{" ++ b ++ "}" else b
    if rest.isEmpty then bodyStr
    else bodyStr ++ "_{" ++ ",".intercalate rest ++ "}"

/-- 常數名稱（跳脫底線）。 -/
def constName (s : String) : String :=
  "\\operatorname{" ++ String.join (s.toList.map (fun c => if c == '_' then "\\_" else c.toString)) ++ "}"

/-- 內建的常數名稱對應到 LaTeX 集合符號。 -/
def constTex (n : Name) : String :=
  match n.toString with
  | "Nat"   => "\\mathbb{N}"
  | "Int"   => "\\mathbb{Z}"
  | "Rat"   => "\\mathbb{Q}"
  | "Real"  => "\\mathbb{R}"
  | "Bool"  => "\\mathbb{B}"
  | "True"  => "\\top"
  | "False" => "\\bot"
  | "String" => "\\mathrm{String}"
  | s       => constName s

/-- 運算子表：(名稱, 參數個數, 左參數索引, 右參數索引, LaTeX 運算子, 優先順序, 結合性)。 -/
def infixTable : List (String × Nat × Nat × Nat × String × Nat × Nat) :=
  [("And", 2, 0, 1, "\\land", 35, 1),
   ("Or", 2, 0, 1, "\\lor", 30, 1),
   ("Iff", 2, 0, 1, "\\leftrightarrow", 20, 2),
   ("Eq", 3, 1, 2, "=", 50, 2),
   ("Ne", 3, 1, 2, "\\neq", 50, 2),
   ("LE.le", 4, 2, 3, "\\le", 50, 2),
   ("LT.lt", 4, 2, 3, "<", 50, 2),
   ("GE.ge", 4, 2, 3, "\\ge", 50, 2),
   ("GT.gt", 4, 2, 3, ">", 50, 2),
   ("Dvd.dvd", 4, 2, 3, "\\mid", 50, 2),
   ("HAdd.hAdd", 6, 4, 5, "+", 65, 0),
   ("HSub.hSub", 6, 4, 5, "-", 65, 0),
   ("HAppend.hAppend", 6, 4, 5, "\\mathbin{+\\!\\!+}", 65, 0),
   ("HMul.hMul", 6, 4, 5, "\\cdot", 70, 0),
   ("HMod.hMod", 6, 4, 5, "\\bmod", 70, 0)]

-- 把 Lean 的項轉成 LaTeX（相互遞迴）。
mutual

partial def texR (e0 : Expr) : MetaM R := do
  let e := (← instantiateMVars e0).consumeMData
  match e with
  | .const n _ => return atomR (constTex n)
  | .fvar id => return atomR (varName (← id.getDecl).userName.toString)
  | .mvar _ => return atomR "?"
  | .sort l =>
    if l == Level.zero then return atomR "\\mathrm{Prop}" else return atomR "\\mathrm{Type}"
  | .lit (.natVal k) => return atomR (toString k)
  | .lit (.strVal s) => return atomR ("\\text{\"" ++ s ++ "\"}")
  | .forallE n t b bi =>
    if b.hasLooseBVars then
      withLocalDecl n bi t fun x => do
        let body ← texR (b.instantiate1 x)
        return ⟨0, "\\forall " ++ varName n.toString ++ " : " ++ (← typeStr t) ++ ", " ++ body.s⟩
    else
      let arrow := if (← isProp t) then "\\Rightarrow" else "\\to"
      let l ← texR t
      let r ← texR b
      return infixR arrow 25 1 l r
  | .lam n t b bi =>
    withLocalDecl n bi t fun x => do
      let body ← texR (b.instantiate1 x)
      return ⟨0, "\\lambda " ++ varName n.toString ++ " . " ++ body.s⟩
  | .app .. => appR e
  | _ => return atomR ("\\texttt{" ++ toString (← ppExpr e) ++ "}")

/-- 類型的字串（用於量詞的範圍）。 -/
partial def typeStr (t : Expr) : MetaM String := do
  return (← texR t).s

/-- 應用：依頭部常數走特判，否則一般函數應用。 -/
partial def appR (e : Expr) : MetaM R := do
  let args := e.getAppArgs
  match e.getAppFn.consumeMData with
  | .const n _ => constAppR n.toString args
  | f =>
    let fr ← texR f
    let strs ← args.mapM (fun a => do return (← texR a).s)
    return atomR (need fr 1000 ++ "(" ++ ", ".intercalate strs.toList ++ ")")

/-- 把連續的 List.cons 收集為元素列表。 -/
partial def listElems (args : Array Expr) : MetaM (List String) := do
  -- List.cons α a l
  let hd ← texR args[1]!
  let tl := args[2]!
  match tl.getAppFn.consumeMData, tl.getAppArgs with
  | .const n _, targs =>
    if n.toString == "List.nil" then return [hd.s]
    else if n.toString == "List.cons" && targs.size == 3 then
      return hd.s :: (← listElems targs)
    else return [hd.s, (← texR tl).s]
  | _, _ => return [hd.s, (← texR tl).s]

partial def constAppR (n : String) (args : Array Expr) : MetaM R := do
  let arg (i : Nat) : MetaM R := texR args[i]!
  -- 中置運算
  match infixTable.find? (fun row => row.1 == n && row.2.1 == args.size) with
  | some (_, _, li, ri, op, p, kind) =>
    return infixR op p kind (← arg li) (← arg ri)
  | none =>
  match n, args.size with
  | "Not", 1 =>
    let a ← arg 0
    return ⟨40, "\\neg " ++ need a 40⟩
  | "Neg.neg", 3 =>
    let a ← arg 2
    return ⟨75, "-" ++ need a 75⟩
  | "HDiv.hDiv", 6 =>
    let a ← arg 4
    let b ← arg 5
    return atomR ("\\frac{" ++ a.s ++ "}{" ++ b.s ++ "}")
  | "HPow.hPow", 6 =>
    let a ← arg 4
    let b ← arg 5
    return ⟨80, need a 90 ++ "^{" ++ b.s ++ "}"⟩
  | "OfNat.ofNat", 3 => arg 1
  | "Nat.zero", 0 => return atomR "0"
  | "Nat.succ", 1 =>
    let a ← arg 0
    return ⟨65, need a 65 ++ " + 1"⟩
  | "Exists", 2 =>
    match args[1]! with
    | .lam x t b bi =>
      withLocalDecl x bi t fun v => do
        let body ← texR (b.instantiate1 v)
        return ⟨0, "\\exists " ++ varName x.toString ++ " : " ++ (← typeStr t) ++ ", " ++ body.s⟩
    | _ => genericAppR n args
  | "ite", 5 =>
    let c ← arg 1
    let t ← arg 3
    let f ← arg 4
    return atomR ("\\begin{cases} " ++ t.s ++ " & \\text{if } " ++ c.s ++
      " \\\\ " ++ f.s ++ " & \\text{otherwise} \\end{cases}")
  | "List.nil", 1 => return atomR "[]"
  | "List.cons", 3 =>
    let elems ← listElems args
    return atomR ("[" ++ ", ".intercalate elems ++ "]")
  | "Prod.mk", 4 =>
    let a ← arg 2
    let b ← arg 3
    return atomR ("(" ++ a.s ++ ", " ++ b.s ++ ")")
  | _, _ => genericAppR n args

partial def genericAppR (n : String) (args : Array Expr) : MetaM R := do
  let strs ← args.mapM (fun a => do return (← texR a).s)
  if args.isEmpty then return atomR (constTex (String.toName n))
  return atomR (constName n ++ "(" ++ ", ".intercalate strs.toList ++ ")")

end

end Tex

open Tex in
/-- `#tex 定理名`：在訊息中輸出該定理陳述的 LaTeX。 -/
elab "#tex " id:ident : command => do
  let some ci := (← getEnv).find? id.getId
    | throwError "找不到 {id.getId}"
  let s ← liftTermElabM (do return (← texR ci.type).s)
  logInfo m!"{id.getId}\n$${s}$$"
