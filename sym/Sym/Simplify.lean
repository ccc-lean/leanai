import Sym.Poly

namespace Sym

/-- 化簡：展開、合併同類項、約分、三角恆等式，輸出標準形式。 -/
def simplify (e : Expr) : Expr := normalize e

/-- 兩個表達式在標準形式下是否相同。 -/
def equiv (a b : Expr) : Bool := normalize a == normalize b

end Sym
