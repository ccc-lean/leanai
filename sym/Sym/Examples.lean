import Sym

open Sym

def x : Expr := sym "x"
def y : Expr := sym "y"

-- 化簡與三角
#eval toString (simplify (x / x))                              -- 1
#eval toString (simplify ((x + 1) ^ 2))                        -- x^2 + 2*x + 1
#eval toString (simplify (Expr.sin x ^ 2 + Expr.cos x ^ 2))    -- 1
#eval toString (expand (Expr.sin (2 * x)))                     -- 2*cos(x)*sin(x)
#eval toString (expand (Expr.cos (x + y)))                     -- cos(x)*cos(y) - sin(x)*sin(y)

-- 積分（不定積分含 C）
#eval (indefinite "x" (2 * x)).map toString                    -- x^2 + C
#eval (integrate "x" (x * Expr.exp x)).map toString            -- exp(x)*x - exp(x)
#eval (integrate "x" (Expr.log x)).map toString                -- log(x)*x - x
#eval (integrate "x" (1 / (x ^ 2 + 1))).map toString           -- atan(x)
#eval (integrate "x" (1 / (x ^ 2 - 1))).map toString           -- -(1/2)*log(x + 1) + (1/2)*log(x - 1)
#eval (integrate "x" (x / (x ^ 2 + 4 * x + 5))).map toString   -- 有 atan 與 log 的部分分式
#eval (integrate "x" (Expr.sqrt x)).map toString               -- (2/3)*sqrt(x)^3
#eval (integrate "x" (Expr.tan x)).map toString                -- -log(cos(x))
#eval (integrate "x" (Expr.atan x)).map toString               -- atan(x)*x - (1/2)*log(x^2 + 1)
#eval (integrate "x" (Expr.sin (x ^ 2))).isNone                -- true（非初等積分）
#eval (defIntegral "x" 0 2 (3 * x ^ 2 + 1)).map toString       -- 10

-- 極限
#eval match limit "x" 0 (Expr.sin x / x) with | some v => toString v | none => "none"  -- 1
#eval match limitEx "x" (1 / x) 0 1 with | .posInf => "+∞" | _ => "其他"              -- 右極限 +∞
#eval match limitEx "x" (1 / x) 0 0 with | .undefined => "不存在" | _ => "其他"       -- 雙側不存在
#eval match limitInfEx "x" ((2 * x + 1) / (x - 3)) true with | .finite v => toString v | _ => "其他"  -- 2

-- 因式分解與求根
#eval (factorPoly "x" (x ^ 4 + 4)).map toString                -- (x^2 - 2*x + 2)*(x^2 + 2*x + 2)
#eval (factorPoly "x" (x ^ 5 - x)).map toString                -- x*(x - 1)*(x + 1)*(x^2 + 1)
#eval solvePoly "x" (x ^ 4 - 5 * x ^ 2 + 4)                    -- roots [1, -1, 2, -2]

-- 方程組（線性與非線性）
#eval solveLinear ["x", "y"] [x + y - 3, x - y - 1]            -- unique [2, 1]
#eval solveSystem ["x", "y"] [x ^ 2 + y ^ 2 - 5, x * y - 2]    -- 四組解

-- 矩陣
#eval toString (Matrix.det (Matrix.ofRows [[x, 1], [2, y]]))   -- x*y - 2
#eval toString (Matrix.hessian (x ^ 2 * y) ["x", "y"])
