import NM.Kinematics
import Sym

/-!
# 符號力學：Euler–Lagrange 方程

對一個廣義座標 q，拉格朗日量 L(q, q̇) 給出運動方程
  d/dt(∂L/∂q̇) − ∂L/∂q = 0。
時間微分使用鏈鎖律：d/dt f(q, q̇) = ∂f/∂q · q̇ + ∂f/∂q̇ · q̈。
全部使用 `Sym` 的符號微分與標準化。
-/

namespace NM

open Sym

/-- 符號座標 q、q̇、q̈。 -/
def qSym : Expr := sym "q"
def qdSym : Expr := sym "qd"
def qddSym : Expr := sym "qdd"

/-- 全時間導數 d/dt f（q, q̇），q̈ 以符號 qdd 表示。 -/
def totalTimeDeriv (f : Expr) : Expr :=
  Expr.add (Expr.mul (diff "q" f) qdSym) (Expr.mul (diff "qd" f) qddSym)

/-- 由拉格朗日量得到運動方程的左側 d/dt(∂L/∂q̇) − ∂L/∂q（已標準化）。 -/
def eulerLagrange (L : Expr) : Expr :=
  normalize (Expr.sub (totalTimeDeriv (diff "qd" L)) (diff "q" L))

/-- 檢驗 E 是否與 expected 相同（差為零）。 -/
def matchesEOM (E expected : Expr) : Bool := equiv (Expr.sub E expected) 0

end NM
