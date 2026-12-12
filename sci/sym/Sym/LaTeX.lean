import Sym.Expr

/-!
# 表達式轉 LaTeX

- 依運算子優先順序決定括號（加法 65、乘法 70、負號 75、冪 80、原子 1000）。
- 有理數與分數轉為 `\frac`，負冪次轉為分式，`a·x⁻¹` 轉為 `\frac{a}{x}`。
- 數字與符號相鄰時省略乘號（`2x`），其餘用 `\cdot`。
- 變數：`pi` → `\pi`、希臘字母、`x_1` → `x_{1}`、多字母名稱 → `\mathrm{…}`。
-/

namespace Sym

structure TR where
  prec : Nat
  s : String

instance : Inhabited TR := ⟨{ prec := 0, s := "" }⟩

def atomT (s : String) : TR := ⟨1000, s⟩

/-- 優先順序低於 m 時加括號。 -/
def wrapT (r : TR) (m : Nat) : String :=
  if r.prec < m then "\\left(" ++ r.s ++ "\\right)" else r.s

def greekTex : List (String × String) :=
  [("alpha", "\\alpha"), ("beta", "\\beta"), ("gamma", "\\gamma"), ("delta", "\\delta"),
   ("epsilon", "\\epsilon"), ("theta", "\\theta"), ("lambda", "\\lambda"), ("mu", "\\mu"),
   ("nu", "\\nu"), ("pi", "\\pi"), ("rho", "\\rho"), ("sigma", "\\sigma"), ("tau", "\\tau"),
   ("phi", "\\phi"), ("omega", "\\omega"), ("th", "\\theta"), ("ph", "\\phi")]

/-- 變數名稱的 LaTeX 寫法。 -/
def varTex (s : String) : String :=
  match s.splitOn "_" with
  | [] => ""
  | base :: rest =>
    let b := match greekTex.lookup base with
      | some g => g
      | none => if base.length > 1 then "\\mathrm{" ++ base ++ "}" else base
    if rest.isEmpty then b else b ++ "_{" ++ ",".intercalate rest ++ "}"

def ratTex (q : Rat) : TR :=
  let a := q.num.natAbs
  let neg := q.num < 0
  if q.den == 1 then
    if neg then ⟨75, "-" ++ toString a⟩ else ⟨1000, toString a⟩
  else
    let body := "\\frac{" ++ toString a ++ "}{" ++ toString q.den ++ "}"
    if neg then ⟨75, "-" ++ body⟩ else ⟨1000, body⟩

partial def texT (e : Expr) : TR :=
  match e with
  | .num q => ratTex q
  | .var s => atomT (varTex s)
  | .add a (.neg b) =>
    let l := texT a
    let r := texT b
    ⟨65, wrapT l 65 ++ " - " ++ wrapT r 66⟩
  | .add a b =>
    let l := texT a
    let r := texT b
    ⟨65, wrapT l 65 ++ " + " ++ wrapT r 66⟩
  | .mul a (.inv b) =>
    ⟨1000, "\\frac{" ++ (texT a).s ++ "}{" ++ (texT b).s ++ "}"⟩
  | .mul (.num q) b =>
    if q == 1 then texT b
    else if q == -1 then ⟨75, "-" ++ wrapT (texT b) 75⟩
    else
      let rb := texT b
      if rb.prec ≥ 1000 || (match b with | .sin _ | .cos _ | .tan _ | .atan _ | .log _ | .sqrt _ => true | _ => false)
      then ⟨70, (ratTex q).s ++ rb.s⟩
      else ⟨70, (ratTex q).s ++ " \\cdot " ++ wrapT rb 71⟩
  | .mul a b =>
    let l := texT a
    let r := texT b
    ⟨70, wrapT l 70 ++ " \\cdot " ++ wrapT r 71⟩
  | .neg a => ⟨75, "-" ++ wrapT (texT a) 75⟩
  | .inv a => atomT ("\\frac{1}{" ++ (texT a).s ++ "}")
  | .pow a n =>
    if n < 0 then
      let base := wrapT (texT a) 90
      atomT ("\\frac{1}{" ++ base ++ (if n == -1 then "" else "^{" ++ toString (-n) ++ "}") ++ "}")
    else ⟨80, wrapT (texT a) 90 ++ "^{" ++ toString n ++ "}"⟩
  | .sqrt a => atomT ("\\sqrt{" ++ (texT a).s ++ "}")
  | .sin a => atomT ("\\sin\\left(" ++ (texT a).s ++ "\\right)")
  | .cos a => atomT ("\\cos\\left(" ++ (texT a).s ++ "\\right)")
  | .tan a => atomT ("\\tan\\left(" ++ (texT a).s ++ "\\right)")
  | .atan a => atomT ("\\arctan\\left(" ++ (texT a).s ++ "\\right)")
  | .exp a => atomT ("e^{" ++ (texT a).s ++ "}")
  | .log a => atomT ("\\ln\\left(" ++ (texT a).s ++ "\\right)")

/-- 把表達式轉成 LaTeX 字串。 -/
def toLaTeX (e : Expr) : String := (texT e).s

/-- 向量（分量列表）的 LaTeX：(a, b, c)。 -/
def vecToLaTeX (v : List Expr) : String :=
  "\\left(" ++ ",\\; ".intercalate (v.map toLaTeX) ++ "\\right)"

end Sym
