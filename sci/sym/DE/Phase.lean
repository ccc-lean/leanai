/-!
# 二維線性系統的相平面分類（精確有理數）

系統 x' = A x，A = [[a, b], [c, d]]。由跡 τ = a + d、行列式 Δ = ad − bc
與判別式 τ² − 4Δ 分類平衡點（原點）。
-/

namespace DE

inductive PhaseType where
  | saddle
  | stableNode
  | unstableNode
  | stableDegenerate
  | unstableDegenerate
  | stableSpiral
  | unstableSpiral
  | center
  | degenerateSystem
  deriving Repr, BEq

def classify2D (a b c d : Rat) : PhaseType :=
  let tr := a + d
  let det := a * d - b * c
  let disc := tr * tr - 4 * det
  if det == 0 then .degenerateSystem
  else if det < 0 then .saddle
  else if disc > 0 then (if tr < 0 then .stableNode else .unstableNode)
  else if disc == 0 then (if tr < 0 then .stableDegenerate else .unstableDegenerate)
  else if tr < 0 then .stableSpiral
  else if tr > 0 then .unstableSpiral
  else .center

end DE
