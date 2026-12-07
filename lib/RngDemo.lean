import Lib

open Lib

def main : IO Unit := do
  -- setSeed：相同種子產生相同序列（可重現）
  let r := Rng.setSeed 42
  let (a1, r1) := Rng.rnormWith r 0 1
  let (a2, _) := Rng.rnormWith r1 0 1
  let r' := Rng.setSeed 42
  let (b1, _) := Rng.rnormWith r' 0 1
  IO.println s!"種子 42 的前兩個常態亂數：{a1}, {a2}（重現一致 = {a1 == b1}）"
  -- 均勻與整數
  let (u, r2) := Rng.runifWith r1 2 5
  let (k, _) := Rng.nextBounded r2 6
  IO.println s!"runif [2,5) = {u}、nextBounded 6 = {k}"
  -- 抽樣
  let (s1, _) := Rng.sampleWith (Rng.setSeed 7) #[1.0, 2.0, 3.0, 4.0, 5.0] 3 false
  let (s2, _) := Rng.sampleWith (Rng.setSeed 7) #[1.0, 2.0, 3.0, 4.0, 5.0] 5 true
  IO.println s!"sample 不放回 3/5 = {s1}"
  IO.println s!"sample 可放回 5/5 = {s2}"
  -- 洗牌
  IO.println s!"shuffledIndices 10（種子 7）= {Rng.shuffledIndices 10 7}"
  -- 統計檢查：10000 個常態的均值與標準差
  let mut sum := 0.0
  let mut sumSq := 0.0
  let mut rr := Rng.setSeed 1
  for _ in [0:10000] do
    let (z, rr') := Rng.rnormWith rr 0 1
    sum := sum + z
    sumSq := sumSq + z * z
    rr := rr'
  let n := 10000.0
  let mu := sum / n
  let sd := Float.sqrt (sumSq / n - mu * mu)
  IO.println s!"10000 個常態：均值 = {mu}（≈0）、標準差 = {sd}（≈1）"
