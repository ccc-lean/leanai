import Lib.Rng

/-! 亂數取樣輔助：重用 util/lib 的 PCG32 產生器 `Lib.Rng`（`setSeed`/`nextFloat`/
    `rnormWith`），提供最佳化演算法常用的盒子均勻取樣。 -/

namespace Opt

/-- 在盒子 `bounds`（每維一組上下界）內均勻取一點。 -/
def randomInBox (bounds : Array (Float × Float)) (rng : Lib.Rng) : Array Float × Lib.Rng :=
  bounds.foldl (fun acc b =>
    let (u, r) := acc.2.runifWith (b.1) (b.2)
    (acc.1.push u, r)) (#[], rng)

end Opt
