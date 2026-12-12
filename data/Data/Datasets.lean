import Data.Datasets.Data
import Lib

namespace Data.Datasets

/-! ## 資料集（第一階段；對齊 sklearn 的 `datasets` 模組）

內嵌資料集的數值為原始值（未標準化）；`loadDiabetes` 使用 NCSU 的原始版本
（sklearn 內建版為標準化後的數值，R² 會略有差異）。
合成資料集使用 `lib` 的 PCG32 亂數，相同種子可重現。 -/

/-- 資料集：X 每列一筆觀測；分類資料的標籤在 `y`（0 起算），
    迴歸資料的目標在 `yReg`（此時 `y` 為空）。 -/
structure Dataset where
  X : Array (Array Float)
  y : Array Nat
  yReg : Array Float
  featureNames : Array String
  targetNames : Array String
  description : String
deriving Inhabited, Repr

/-- 鳶尾花分類資料集，等同 sklearn 的 `load_iris`
    （Fisher (1936)；150 筆 × 4 特徵、3 類，每類 50 筆）。 -/
def loadIris : Dataset :=
  { X := irisX, y := irisY, yReg := #[],
    featureNames := #["sepal_length", "sepal_width", "petal_length", "petal_width"],
    targetNames := #["setosa", "versicolor", "virginica"],
    description := "Fisher 的鳶尾花資料集：150 筆 × 4 特徵、3 類，每類 50 筆。" }

/-- 紅酒分類資料集，等同 sklearn 的 `load_wine`
    （178 筆 × 13 特徵、3 類：59/71/48 筆；原始特徵值）。 -/
def loadWine : Dataset :=
  { X := wineX, y := wineY, yReg := #[],
    featureNames := #["alcohol", "malic_acid", "ash", "alcalinity_of_ash", "magnesium",
      "total_phenols", "flavanoids", "nonflavanoid_phenols", "proanthocyanins",
      "color_intensity", "hue", "od280/od315", "proline"],
    targetNames := #["class_0", "class_1", "class_2"],
    description := "UCI 紅酒資料集：178 筆 × 13 特徵、3 類（葡萄品種）。" }

/-- 糖尿病迴歸資料集，對應 sklearn 的 `load_diabetes`
    （442 筆 × 10 特徵；此為 NCSU 原始值版本，sklearn 內建版已標準化）。
    目標值在 `yReg`（25–346），`y` 為空。 -/
def loadDiabetes : Dataset :=
  { X := diabetesX, y := #[], yReg := diabetesY,
    featureNames := #["age", "sex", "bmi", "bp", "s1", "s2", "s3", "s4", "s5", "s6"],
    targetNames := #[],
    description := "糖尿病進展的迴歸資料集：442 筆 × 10 特徵（Efron et al. 2004）。" }

/-- 合成分群資料，等同 sklearn 的 `make_blobs`：
    群心均勻取自 [-10, 10]，各點為群心 + `clusterStd` × 常態雜訊。 -/
def makeBlobs (nSamples nFeatures nCenters : Nat) (clusterStd : Float)
    (seed : UInt64 := 42) : Dataset := Id.run do
  let mut rng := Lib.Rng.setSeed seed
  -- 群心
  let mut centers : Array (Array Float) := #[]
  for _ in [0:nCenters] do
    let mut c : Array Float := #[]
    for _ in [0:nFeatures] do
      let (u, r') := Lib.Rng.runifWith rng (-10.0) 10.0
      c := c.push u
      rng := r'
    centers := centers.push c
  -- 樣本
  let mut X : Array (Array Float) := #[]
  let mut y : Array Nat := #[]
  for _ in [0:nSamples] do
    let (cIdx, r1) := Lib.Rng.nextBounded rng nCenters
    rng := r1
    let mut row : Array Float := #[]
    for j in [0:nFeatures] do
      let (v, r2) := Lib.Rng.rnormWith rng (centers[cIdx]![j]!) clusterStd
      row := row.push v
      rng := r2
    X := X.push row
    y := y.push cIdx
  return { X := X, y := y, yReg := #[], featureNames := (Array.range nFeatures).map (fun j => s!"f{j + 1}"), targetNames := (Array.range nCenters).map (fun c => s!"class_{c}"), description := s!"合成 blobs：{nSamples} 筆 × {nFeatures} 特徵、{nCenters} 群。" }

/-- 合成迴歸資料，等同 sklearn 的 `make_regression`：
    X ~ N(0,1)、係數 ~ U[-5,5]、y = X·coef + noise·N(0,1)。 -/
def makeRegression (nSamples nFeatures : Nat) (noise : Float)
    (seed : UInt64 := 42) : Dataset := Id.run do
  let mut rng := Lib.Rng.setSeed seed
  let mut coef : Array Float := #[]
  for _ in [0:nFeatures] do
    let (c, r') := Lib.Rng.runifWith rng (-5.0) 5.0
    coef := coef.push c
    rng := r'
  let mut X : Array (Array Float) := #[]
  let mut yReg : Array Float := #[]
  for _ in [0:nSamples] do
    let mut row : Array Float := #[]
    let mut target := 0.0
    for j in [0:nFeatures] do
      let (v, r') := Lib.Rng.rnormWith rng 0 1
      row := row.push v
      target := target + v * coef[j]!
      rng := r'
    let (nz, r') := Lib.Rng.rnormWith rng 0 noise
    target := target + nz
    yReg := yReg.push target
    rng := r'
    X := X.push row
  return { X := X, y := #[], yReg := yReg, featureNames := (Array.range nFeatures).map (fun j => s!"f{j + 1}"), targetNames := #[], description := s!"合成迴歸：{nSamples} 筆 × {nFeatures} 特徵、雜訊 {noise}。" }

/-- 合成二/多類分類資料（簡化版 `make_classification`）：
    各類以沿第一軸均勻分布的類別均值位移產生（`classSep` 控制可分性），
    特徵為均值 + N(0,1) 雜訊。 -/
def makeClassification (nSamples nFeatures nClasses : Nat) (classSep : Float)
    (seed : UInt64 := 42) : Dataset := Id.run do
  let mut rng := Lib.Rng.setSeed seed
  let mut X : Array (Array Float) := #[]
  let mut y : Array Nat := #[]
  for i in [0:nSamples] do
    let c := i % nClasses
    let shift := classSep * (c.toFloat - (nClasses - 1).toFloat / 2)
    let mut row : Array Float := #[]
    for j in [0:nFeatures] do
      let mean := if j == 0 then shift else 0.0
      let (v, r') := Lib.Rng.rnormWith rng mean 1.0
      row := row.push v
      rng := r'
    X := X.push row
    y := y.push c
  return { X := X, y := y, yReg := #[], featureNames := (Array.range nFeatures).map (fun j => s!"f{j + 1}"), targetNames := (Array.range nClasses).map (fun c => s!"class_{c}"), description := s!"合成分類：{nSamples} 筆 × {nFeatures} 特徵、{nClasses} 類。" }

end Data.Datasets
