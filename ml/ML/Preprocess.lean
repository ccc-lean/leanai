import RStat

namespace ML

/-- 將資料切成訓練集與測試集，等同 sklearn 的 `train_test_split`
（以 PCG32 種子決定洗牌順序；亂數實作在 `RStat.Rng`，相同種子可重現）。 -/
def trainTestSplit (X : Array (Array Float)) (y : Array Nat)
    (testRatio : Float := 0.25) (seed : UInt64 := 42) :
    Except String (Array (Array Float) × Array (Array Float) × Array Nat × Array Nat) := do
  unless X.size == y.size do
    throw s!"trainTestSplit: X 與 y 長度不符（{X.size} 與 {y.size}）"
  unless X.all (fun row => row.size == X[0]!.size) do
    throw "trainTestSplit: 各列特徵數不一致"
  let n := X.size
  if n < 2 then throw "trainTestSplit: 樣本數至少要 2"
  let mut nTest := (n.toFloat * testRatio).round.toUInt64.toNat
  if nTest == 0 then nTest := 1
  if nTest ≥ n then nTest := n - 1
  let (perm, _) := RStat.Rng.shuffledIndicesWith (RStat.Rng.setSeed seed) n
  let testIdx := perm.take nTest
  let trainIdx := perm.drop nTest
  let Xtr := trainIdx.map (X[·]!)
  let Xte := testIdx.map (X[·]!)
  let ytr := trainIdx.map (y[·]!)
  let yte := testIdx.map (y[·]!)
  return (Xtr, Xte, ytr, yte)

end ML
