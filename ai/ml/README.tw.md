# ml：類 scikit-learn 的機器學習套件

[English](README.md) | [繁體中文](README.tw.md)

純 Lean 實作的機器學習函式庫，API 對齊 scikit-learn 的 estimator 風格（`fit` → 模型物件 → `predict`）。所有演算法確定可重現（以種子控制隨機性）。繪圖功能（`ML.Plot`）依賴 `../rplot`，像 sklearn 搭配 matplotlib 一樣把訓練結果畫成圖並在瀏覽器顯示。

## 模組與功能

| 模組 | 內容 |
|---|---|
| `ML.Metrics` | `accuracyScore`、`meanSquaredError`、`meanAbsoluteError`、`r2Score`、`confusionMatrix`、precision / recall / F1（單類別與 macro）、`classificationReport`（文字報表） |
| `Data.Preprocess` / `Data.Scaler` (in `data/`) | `StandardScaler`、`MinMaxScaler`（fit / transform / fitTransform）、`polyFeatures`（多項式特徵）、`trainTestSplit`、種子式偽亂數 |
| `ML.LinearModel` | `LinearRegression`（正規方程）、`Ridge`（L2）、`Lasso`（L1 座標下降）、`LogisticRegression`（梯度下降、`predictProba`） |
| `ML.Neighbors` | `KNeighborsClassifier`（歐氏距離、多數決） |
| `ML.Tree` | `DecisionTreeClassifier`（CART、Gini 不純度、`maxDepth`、`minSamplesSplit`） |
| `ML.Cluster` | `kMeans`（Lloyd 演算法，回傳 `centroids`、`labels`、`inertia`、`nIter`；`predict`/`predictAll` 分派新資料） |
| `ML.Decompose` | `PCAModel`（包裝 `RStat.prcomp`：`fit`/`transform`/`inverseTransform`、解釋變異比例） |
| `ML.ModelSelect` | `Classifier`/`Regressor` 介面（各模型 `toClassifier`/`toRegressor`）、`kFoldIndices`/`stratifiedKFoldIndices`、`crossValScore`/`crossValScoreReg`、`gridSearch`/`gridSearchReg` |
| `ML.Plot` | `scatterLabeled`（類別上色散佈圖）、`plotRegression`（資料點＋預測線）、`plotClusters`（分群＋群心十字）、`plotDecisionBoundary`（網格決策邊界）；搭配 `RPlot.showPlots` 在瀏覽器顯示 |

## 使用範例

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

## 繪圖：訓練結果視覺化

`ML.Plot` 提供 sklearn 搭配 matplotlib 風格的繪圖；用 `RPlot.showPlots` 在瀏覽器顯示（自動啟動本機 HTTP 伺服器並開啟瀏覽器，Ctrl-C 結束）：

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

## 範例指令

```bash
cd ml
lake build                          # 編譯函式庫
lake env lean --run Demo.lean       # 五個演算法的完整示範（終端機輸出）
lake env lean --run PlotDemo.lean   # 訓練後畫圖並在瀏覽器顯示（Ctrl-C 結束）
lake env lean --run tests/Check.lean  # 12 項結構性測試（需全數 PASS）
```

## 設計說明

- **資料格式**：特徵矩陣為 `Array (Array Float)`（每列一筆樣本），標籤為 `Array Nat`，與 `rstat` 的風格一致。
- **錯誤處理**：所有可能失敗的操作（維度不符、奇異矩陣、參數超出範圍）回傳 `Except String`。
- **可重現性**：`trainTestSplit` 與 `kMeans` 的隨機性由種子決定（線性同餘產生器），相同種子必得相同結果。
- **繪圖**：`ML.Plot` 依賴 `../rplot`（rplot 又依賴 rstat），因此資料夾需與 rplot、rstat 在同一層。
- **已知限制**：樣本數以平方時間的樸素實作為主，適合學習與小資料；決策樹不支援回歸與剪枝；k-means 不支援 k-means++ 初始化；`plotDecisionBoundary` 只支援二維特徵。
