import Opt.Random
import Opt.HillClimb

/-! 實數編碼遺傳演算法（求最大值）：精英保留 + 錦標賽選擇 + 算術交配 + 常態突變，
    搜尋空間為 `bounds` 給定的盒子。 -/

namespace Opt

/-- 遺傳演算法結果。 -/
structure GAResult where
  best : Array Float   -- 最佳個體
  bestScore : Float    -- 適應度（越大越好）
  generations : Nat    -- 演化世代數

/-- 錦標賽選擇：隨機取 `k` 個個體，回傳其中適應度最高者。 -/
def tournament (pop : Array (Array Float)) (fits : Array Float) (k : Nat) (rng : Lib.Rng) :
    Array Float × Lib.Rng :=
  Id.run do
    let mut rng := rng
    let mut best := pop[0]!
    let mut bestF := -1.0e300
    for _ in [0:k] do
      let (idx, r) := rng.nextBounded pop.size
      rng := r
      if fits[idx]! > bestF then
        best := pop[idx]!
        bestF := fits[idx]!
    return (best, rng)

/-- 實數編碼遺傳演算法（求最大值；需 `popSize ≥ 1`）：
    每代保留適應度前 `elite` 名，其餘以錦標賽選雙親、算術交配產生，
    再以機率 `mutRate` 對各基因做尺度 `mutScale` 的常態突變（夾限在盒子內）。
    回傳結果與終態亂數產生器。 -/
def genetic (fitness : Array Float → Float) (bounds : Array (Float × Float)) (rng : Lib.Rng)
    (popSize : Nat := 40) (generations : Nat := 100) (elite : Nat := 2)
    (mutRate : Float := 0.15) (mutScale : Float := 0.2) : GAResult × Lib.Rng :=
  Id.run do
    let mut rng := rng
    -- 初始族群：盒子內均勻隨機
    let mut pop : Array (Array Float) := #[]
    for _ in [0:popSize] do
      let (x, r) := randomInBox bounds rng
      rng := r
      pop := pop.push x
    let mut best := pop[0]!
    let mut bestF := fitness best
    for _ in [0:generations] do
      let fits := pop.map fitness
      for i in [0:pop.size] do
        if fits[i]! > bestF then
          best := pop[i]!
          bestF := fits[i]!
      -- 精英：適應度前 elite 名直接保留
      let order := (Array.range pop.size).mergeSort fun a b => fits[a]! > fits[b]!
      let eliteIdx := order.extract 0 (min elite pop.size)
      let mut newPop : Array (Array Float) := #[]
      for i in [0:eliteIdx.size] do
        newPop := newPop.push pop[eliteIdx[i]!]!
      -- 交配與突變填滿下一代
      while newPop.size < popSize do
        let (p1, r1) := tournament pop fits 3 rng
        let (p2, r2) := tournament pop fits 3 r1
        let (a, r3) := r2.nextFloat
        rng := r3
        let mut child := (Array.range bounds.size).map fun i =>
          a * p1[i]! + (1.0 - a) * p2[i]!
        for i in [0:child.size] do
          let (u, r4) := rng.nextFloat
          rng := r4
          if u < mutRate then
            let (gm, r5) := rng.rnormWith
            rng := r5
            let (lo, hi) := bounds[i]!
            child := child.set! i (min hi (max lo (child[i]! + mutScale * (hi - lo) * gm)))
        newPop := newPop.push child
      pop := newPop
    -- 最後一族群的評估
    let finalFits := pop.map fitness
    for i in [0:pop.size] do
      if finalFits[i]! > bestF then
        best := pop[i]!
        bestF := finalFits[i]!
    return (⟨best, bestF, generations⟩, rng)

end Opt
