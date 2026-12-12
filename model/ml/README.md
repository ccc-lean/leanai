# ml: A scikit-learn-style Machine Learning Package

[English](README.md) | [繁體中文](README.tw.md)

A machine learning library implemented in pure Lean, with an API aligned to the scikit-learn estimator style (`fit` → model object → `predict`). All algorithms are deterministic and reproducible (randomness is seed-controlled). The plotting functionality (`ML.Plot`) depends on `../rplot`, drawing training results into charts displayed in the browser, much like sklearn paired with matplotlib.

## Modules and Features

| Module | Contents |
|---|---|
| `ML.Metrics` | `accuracyScore`, `meanSquaredError`, `meanAbsoluteError`, `r2Score`, `confusionMatrix`, precision / recall / F1 (per-class and macro), `classificationReport` (text report) |
| `Data.Preprocess` / `Data.Scaler` (in `data/`) | `StandardScaler`, `MinMaxScaler` (fit / transform / fitTransform), `polyFeatures` (polynomial features), `trainTestSplit`, seeded pseudo-random numbers |
| `ML.LinearModel` | `LinearRegression` (normal equations), `Ridge` (L2), `Lasso` (L1 coordinate descent), `LogisticRegression` (gradient descent, `predictProba`) |
| `ML.Neighbors` | `KNeighborsClassifier` (Euclidean distance, majority vote) |
| `ML.Tree` | `DecisionTreeClassifier` (CART, Gini impurity, `maxDepth`, `minSamplesSplit`) |
| `ML.Cluster` | `kMeans` (Lloyd's algorithm, returns `centroids`, `labels`, `inertia`, `nIter`; `predict`/`predictAll` assign new data) |
| `ML.Decompose` | `PCAModel` (wraps `RStat.prcomp`: `fit`/`transform`/`inverseTransform`, explained variance ratio) |
| `ML.ModelSelect` | `Classifier`/`Regressor` interfaces (`toClassifier`/`toRegressor` for each model), `kFoldIndices`/`stratifiedKFoldIndices`, `crossValScore`/`crossValScoreReg`, `gridSearch`/`gridSearchReg` |
| `ML.Plot` | `scatterLabeled` (color-coded scatter plot by class), `plotRegression` (data points + prediction line), `plotClusters` (clusters + centroids marked with crosses), `plotDecisionBoundary` (grid-based decision boundary); displayed in the browser via `RPlot.showPlots` |

## Usage Example

```lean
import ML

open ML

def main : IO Unit := do
  -- 訓練資料：每筆一列
  let X : Array (Array Float) := #[#[0, 0], #[0.5, 0.2], #[4, 4], #[4.5, 4.2]]
  let y : Array Nat := #[0, 0, 1, 1]

  -- kNN 分類
  let knn ← match KNeighborsClassifier.fit { k := 3 } X y with
    | .ok m => pure m | .error e => throw (IO.userError e)
  let pred ← match knn.predictAll #[#[1.0, 1.0]] with
    | .ok v => pure v | .error e => throw (IO.userError e)
  IO.println s!"kNN 預測 = {pred}"
```

## Plotting: Visualizing Training Results

`ML.Plot` provides plotting in the style of sklearn paired with matplotlib; use `RPlot.showPlots` to display charts in the browser (it automatically starts a local HTTP server and opens the browser; press Ctrl-C to stop):

```lean
import ML
import ML.Plot

open ML RPlot

def main : IO Unit := do
  let X : Array (Array Float) := #[#[0, 0], #[0.5, 0.2], #[4, 4], #[4.5, 4.2]]
  let y : Array Nat := #[0, 0, 1, 1]
  let tree ← match DecisionTreeClassifier.fit { maxDepth := 3 } X y with
    | .ok m => pure m | .error e => throw (IO.userError e)
  let cls (x : Array Float) : Nat :=
    match tree.predict x with | .ok v => v | .error _ => 0
  let p := plotDecisionBoundary cls X y "決策樹的決策邊界"
  showPlots #[p] 8080 "ML 繪圖"
```

## Example Commands

```bash
cd ml
lake build                          # 編譯函式庫
lake env lean --run Demo.lean       # 五個演算法的完整示範（終端機輸出）
lake env lean --run PlotDemo.lean   # 訓練後畫圖並在瀏覽器顯示（Ctrl-C 結束）
lake env lean --run tests/Check.lean  # 12 項結構性測試（需全數 PASS）
```

## Design Notes

- **Data format**: the feature matrix is `Array (Array Float)` (one sample per row) and labels are `Array Nat`, consistent with the style of `rstat`.
- **Error handling**: all operations that may fail (dimension mismatch, singular matrix, out-of-range parameters) return `Except String`.
- **Reproducibility**: randomness in `trainTestSplit` and `kMeans` is determined by a seed (a linear congruential generator); the same seed always yields the same results.
- **Plotting**: `ML.Plot` depends on `../rplot` (which in turn depends on rstat), so this folder must sit alongside rplot and rstat at the same level.
- **Known limitations**: implementations are mostly naive with quadratic-time sampling behavior, suited for learning and small datasets; the decision tree does not support regression or pruning; k-means does not support k-means++ initialization; `plotDecisionBoundary` only supports two-dimensional features.
