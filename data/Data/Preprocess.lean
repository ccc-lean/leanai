import Lib

/-! # Data.Preprocess：資料切分與多項式特徵（原 ML.Preprocess） -/

namespace Data

/-- 將資料切成訓練集與測試集，等同 sklearn 的 `train_test_split`
（以 PCG32 種子決定洗牌順序；亂數實作在 `Lib.Rng`，相同種子可重現）。 -/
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
  let (perm, _) := Lib.Rng.shuffledIndicesWith (Lib.Rng.setSeed seed) n
  let testIdx := perm.take nTest
  let trainIdx := perm.drop nTest
  let Xtr := trainIdx.map (X[·]!)
  let Xte := testIdx.map (X[·]!)
  let ytr := trainIdx.map (y[·]!)
  let yte := testIdx.map (y[·]!)
  return (Xtr, Xte, ytr, yte)

/-- 產生多項式與交互特徵，等同 sklearn 的 `PolynomialFeatures(degree, include_bias)`。
    特徵順序對齊 sklearn：[偏誤?, x0, x1, …, x0², x0x1, x1², …]（索引組合按字典序）。 -/
def polyFeatures (X : Array (Array Float)) (degree : Nat := 2)
    (includeBias : Bool := true) : Except String (Array (Array Float)) := do
  if X.size == 0 then throw "polyFeatures: 沒有樣本"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "polyFeatures: 各列特徵數不一致"
  -- 生成所有特徵索引組合（非遞減索引、長度 1..degree），按字典序
  let combos : Array (Array Nat) := Id.run do
    let mut cur : Array (Array Nat) := (Array.range p).map (fun j => #[j])
    let mut all := cur
    for _ in [1:degree] do
      let mut next : Array (Array Nat) := #[]
      for c in cur do
        let last := c[c.size - 1]!
        for j in [last:p] do
          next := next.push (c.push j)
      all := all ++ next
      cur := next
    return all
  let full := if includeBias then (#[#[]] ++ combos) else combos
  return X.map fun row =>
    full.map fun combo =>
      combo.foldl (fun acc j => acc * row[j]!) 1.0

end Data
