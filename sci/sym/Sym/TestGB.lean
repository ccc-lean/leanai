import Sym
open Sym

def x : Expr := sym "x"
def y : Expr := sym "y"
def z : Expr := sym "z"

-- 圓與對角線：Gröbner 基底（字典序 x > y）
#eval (groebner ["x", "y"] [x ^ 2 + y ^ 2 - 1, x - y]).map (fun G => G.length)

-- 理想成員：2y² − 1 = (x² + y² − 1) − (x − y)(x + y) ∈ ⟨x² + y² − 1, x − y⟩
#eval match groebner ["x", "y"] [x ^ 2 + y ^ 2 - 1, x - y] with
  | some G => inIdeal ["x", "y"] G (2 * y ^ 2 - 1)
  | none => none
-- 非成員：y 不在理想中
#eval match groebner ["x", "y"] [x ^ 2 + y ^ 2 - 1, x - y] with
  | some G => inIdeal ["x", "y"] G y
  | none => none

-- 線性方程組：x = 2, y = 1
#eval (solveGB ["x", "y"] [x + y - 3, x - y - 1]).map (fun ss => ss.map (fun s => s.map (fun p => (p.1, toString p.2))))

-- 圓與直線（有理解）：(2, 1)、(−1, −2)
#eval (solveGB ["x", "y"] [x ^ 2 + y ^ 2 - 5, x - y - 1]).map List.length

-- 圓與對角線（無理解）：x = y = ±√2/2，應有兩組解且皆通過驗證
#eval (solveGB ["x", "y"] [x ^ 2 + y ^ 2 - 1, x - y]).map (fun ss => ss.map (fun s => s.map (fun p => (p.1, toString p.2))))

-- 不相容：x = 1 且 x = 2 ⇒ 無解
#eval solveGB ["x", "y"] [x - 1, x - 2]

-- 三變數線性：x = y = z = 2
#eval (solveGB ["x", "y", "z"] [x + y + z - 6, x - y, y - z]).map (fun ss => ss.map (fun s => s.map (fun p => (p.1, toString p.2))))

-- 三變數非線性：x² + y² = 4，z = x + y，x − z = 1 ⇒ 有解且都通過驗證
#eval (solveGB ["x", "y", "z"] [x ^ 2 + y ^ 2 - 4, z - x - y, x - z - 1]).map List.length
