import Tensor
import RStat.Descriptive

namespace RStat

/-! ## 多元統計（第五階段）：PCA 與馬氏距離（矩陣運算使用 tensor） -/

/-- 主成分分析結果，對應 R 的 `prcomp`。 -/
structure PCA where
  loadings : Array (Array Float)  -- 特徵向量（欄 = 主成分）
  sdev : Array Float              -- 主成分標準差 = sqrt(特徵值)
  center : Array Float            -- 各特徵均值
  scores : Array (Array Float)    -- 各觀測的主成分分數（中心化後投影）
  proportionVar : Array Float     -- 各主成分的解釋變異比例
deriving Repr, Inhabited

/-- 主成分分析，等同 R 的 `prcomp(X, center = TRUE, scale. = FALSE)`：
    對共變異數矩陣（除以 n − 1）做對稱特徵分解（使用 tensor 的 `eigSym`），
    特徵值遞減排列，分數 = 中心化資料投影到特徵向量。 -/
def prcomp (X : Array (Array Float)) : Except String PCA := do
  unless X.size >= 2 do throw "prcomp: 需要至少兩筆觀測"
  let n := X.size
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "prcomp: 各列特徵數不一致"
  let nf := n.toFloat
  let center := (Array.range p).map fun j => X.foldl (fun acc row => acc + row[j]!) 0 / nf
  let covM ← covMatrix X
  let covND : Tensor.NDArray Float :=
    { shape := #[p, p], data := (Array.range (p * p)).map fun k => covM[k / p]![k % p]! }
  let (vals, vecs) ← Tensor.NDArray.eigSym covND
  let sdev := vals.data.map (fun lam => Float.sqrt (fmax2 lam 0.0))
  let totVar := vals.data.foldl (· + ·) 0.0
  let prop := if totVar > 0 then sdev.map (fun s => s * s / totVar)
              else (Array.range p).map (fun _ => 0.0)
  -- scores = 中心化 X @ V（V 的欄為特徵向量）
  let scoresData := (Array.range (n * p)).map fun k =>
    let i := k / p
    let j := k % p
    (Array.range p).foldl (fun acc t =>
      acc + (X[i]![t]! - center[t]!) * vecs.data[t * p + j]!) 0.0
  return {
    loadings := (Array.range p).map fun i => (Array.range p).map fun j => vecs.data[i * p + j]!,
    sdev := sdev,
    center := center,
    scores := (Array.range n).map fun i => (Array.range p).map fun j => scoresData[i * p + j]!,
    proportionVar := prop }
where
  fmax2 (a b : Float) : Float := if a < b then b else a

/-- 馬氏距離：sqrt((x − center)ᵀ Σ⁻¹ (x − center))，
    類似 `mahalanobis(x, center, cov)`（Σ 為 p×p 共變異矩陣，用 tensor 反矩陣）。 -/
def mahalanobis (x center : Array Float) (cov : Array (Array Float)) : Except String Float := do
  let p := x.size
  unless p == center.size && p == cov.size && cov.all (fun row => row.size == p) do
    throw "mahalanobis: 維度不符（cov 需為 p×p 方陣）"
  let d : Array Float := (Array.range p).map fun i => x[i]! - center[i]!
  let covND : Tensor.NDArray Float :=
    { shape := #[p, p], data := (Array.range (p * p)).map fun k => cov[k / p]![k % p]! }
  let inv ← Tensor.NDArray.inv covND
  -- dᵀ Σ⁻¹ d
  let td := (Array.range p).map fun i =>
    (Array.range p).foldl (fun acc j => acc + inv.data[i * p + j]! * d[j]!) 0.0
  let quad := (Array.range p).foldl (fun acc i => acc + d[i]! * td[i]!) 0.0
  if quad < 0 then return 0.0 else return Float.sqrt quad

/-- 對矩陣 X 的每一列計算馬氏距離，等同 R 的 `mahalanobis(X, center, cov)`。 -/
def mahalanobisAll (X : Array (Array Float)) (center : Array Float)
    (cov : Array (Array Float)) : Except String (Array Float) := do
  unless X.all (fun row => row.size == center.size) do
    throw "mahalanobisAll: 特徵數不符"
  (Array.range X.size).mapM (fun i => mahalanobis X[i]! center cov)

end RStat
