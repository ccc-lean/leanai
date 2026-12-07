# ml 功能藍圖（補足 sklearn 的重要功能：資料集與經典方法）

接續 [`roadmap1_tensor.md`](roadmap1_tensor.md)、[`roadmap2_rstat.md`](roadmap2_rstat.md)、
[`roadmap3_rplot.md`](roadmap3_rplot.md)。

## 現況

ml 目前提供：`LinearRegression`（含 ridge）、`LogisticRegression`、`KNeighborsClassifier`、
`DecisionTreeClassifier`、`kMeans`、`trainTestSplit`、`Metrics`（accuracy/MSE/R²/
confusionMatrix/precision/recall/F1/macroF1）、繪圖工具（`ML.Plot`）。

## 規劃原則

- **不與其他套件重複**：
  - 矩陣運算用 `tensor`；可重現亂數與抽樣用 `lib`（`Lib.Rng`）。
  - 統計推論（t 檢定、ANOVA）與 `prcomp` 的數值核心在 `rstat`；ml 只包裝成 sklearn 風格 API。
  - 神經網路不做（那是 `nn` 的工作）。
- API 對齊 sklearn：`fit`/`predict`/`predictProba`/`score` 慣例、資料集 `load_*`。
- 資料集以 Lean 陣列字面值內嵌（體積可控），並附上特徵說明與 R/sklearn 的典型結果供驗證。
- 驗證方式：`tests/Check.lean` 結構性測試（既有 12 項）+ 各資料集上訓練/評分的
  已知基準（如 iris 的 logistic 準確率、diabetes 的線性迴歸 R²）。

## 第一階段：資料集（✅ 已完成；`ML.Datasets`）

已實作：`loadIris`/`loadWine`/`loadDiabetes`（內嵌 UCI/Fisher 原文資料，`ML/Datasets/Data.lean` 共 794 行字面值）與 `makeBlobs`/`makeRegression`/`makeClassification`（`Lib.Rng` 可重現）。統一回傳 `Dataset` 結構（X/y/yReg/featureNames/targetNames/description）。已知基準驗證：iris 各類 50 筆且 setosa sepal_length 均值 5.006、wine 各類 59/71/48、diabetes y 均值 152.133；訓練基準：kNN 在 iris 70/30 切分準確率 0.933、LinearRegression 在 diabetes R² 0.518。

| 函數 | sklearn 對應 | 說明 |
|---|---|---|
| `loadIris` | `load_iris` | 鳶尾花：150 筆 × 4 特徵、3 類（setosa/versicolor/virginica），內嵌 |
| `loadWine` | `load_wine` | 紅酒：178 筆 × 13 特徵、3 類，內嵌 |
| `loadDiabetes` | `load_diabetes` | 糖尿病：442 筆 × 10 特徵的迴歸資料（目標值 25–346），內嵌 |
| `makeBlobs` | `make_blobs` | 合成分群資料：n 群、給群心與標準差（用 `Lib.Rng` 可重現） |
| `makeRegression` | `make_regression` | 合成迴歸資料：線性組合 + 高斯雜訊（`Lib.Rng`） |
| `makeClassification` | `make_classification` | 合成二/多類分類資料（線性可分 + 雜訊） |

回傳格式統一為 `Dataset`：`{ X : Array (Array Float), y : Array Nat, featureNames, targetNames, description }`（迴歸資料的 y 為連續值，另以 `RegressionDataset` 或 `yReg : Array Float` 欄位）。

## 第二階段：經典分類器補完（✅ 已完成）

已於 `ML/NaiveBayes.lean`、`ML/Svm.lean`、`ML/Forest.lean` 實作：`GaussianNB`（iris 訓練準確率 0.96，與 sklearn 一致）、`LinearSVC`（Pegasos 全域步數衰減 + OvR，iris 0.9667、可分資料 1.0）、`RandomForestClassifier`（bootstrap + 特徵子隨機 + 多數決，iris 訓練 1.0、測試 0.889）。

| 模型 | sklearn 對應 | 說明 |
|---|---|---|
| `GaussianNB` | `naive_bayes.GaussianNB` | 高斯單純貝氏：各類各特徵估 mean/var，預測時算對數後驗 |
| `LinearSVC` | `svm.LinearSVC` | 線性支援向量機：hinge loss + 次梯度下降（二元；多元用 one-vs-rest） |
| `RandomForestClassifier` | `ensemble.RandomForestClassifier` | 決策樹 bagging：bootstrap 抽樣 + 特徵子隨機 + 多數決（重用 `Tree` 的 split） |

## 第三階段：經典迴歸與前處理（✅ 已完成）

已於 `ML/Preprocess.lean`、`ML/LinearModel.lean`、`ML/Decompose.lean`、`ML/Cluster.lean` 實作：
`polyFeatures`（特徵順序對齊 sklearn，iris 已測）、`Lasso`（中心化 + 座標下降 soft-threshold，
還原直線、特徵選擇與 α 極大收縮皆通過）、`Ridge` 獨立模型（重用正規方程）、
`PCAModel`（包裝 `rstat.prcomp`，iris 第一主成分解釋變異比例 ≈ 0.9246 與 sklearn 一致、
全主成分 transform + inverseTransform 可無損重建）、`KMeansResult.predict`/`predictAll`
（新資料分派到最近群心，訓練資料與 `labels` 一致）。

| 項目 | sklearn 對應 | 說明 |
|---|---|---|
| `PolynomialFeatures` | `preprocessing.PolynomialFeatures` | 產生多項式與交互特徵（degree 參數，不含偏誤項可選） |
| `Lasso` | `linear_model.Lasso` | L1 座標下降（soft-threshold），帶 `alpha` |
| `Ridge` 獨立化 | `linear_model.Ridge` | 現有 `LinearRegression.fit(ridge)` 拆出獨立模型型別 |
| `PCA` | `decomposition.PCA` | 包裝 `rstat.prcomp`：`fit`/`transform`/`inverseTransform`、解釋變異比例 |
| `KMeans` 補完 | `KMeans.predict` | 新資料分派到最近群心（目前只有 fit） |

## 第四階段：模型選擇與評估補完（✅ 已完成）

已於 `ML/ModelSelect.lean`、`ML/Metrics.lean` 實作：
`Classifier`/`Regressor` 結構型別（包住各模型的 `predictAll`，`score` 分別為準確率/R²），
五個分類模型（kNN/Tree/NB/SVM/Forest）與三個迴歸模型（Linear/Ridge/Lasso）都提供
`toClassifier`/`toRegressor` 包裝；`kFoldIndices`（洗牌）與 `stratifiedKFoldIndices`
（各類別輪流發牌，每折類別比例相近）；`crossValScore`（分層可選）與 `crossValScoreReg`
（R²）；`gridSearch`/`gridSearchReg`（名稱 + fit 閉函數的候選陣列，共用同一組折，
回傳 `GridSearchResult`：bestIdx/bestParams/bestScore/meanScores/allScores）；
`meanAbsoluteError` 與 `classificationReport`（每類 precision/recall/F1/support +
accuracy + macro avg 的文字報表）。

| 函數 | sklearn 對應 | 說明 |
|---|---|---|
| `crossValScore` | `cross_val_score` | K 折交叉驗證（分層可選）：接 `fit`/`score` 型別類的模型 |
| `gridSearch` | `GridSearchCV` | 網格搜尋 + 交叉驗證，回傳最佳參數與分數 |
| `meanAbsoluteError` | `mean_absolute_error` | MAE |
| `classificationReport` | `classification_report` | 每類 precision/recall/F1 的文字報表 |

模型抽象：定義 `Classifier` 與 `Regressor` 結構型別（fit/score 介面），
讓 `crossValScore`/`gridSearch` 能對所有模型運作（函數值模型物件）。

## 第五階段（暫緩）

- `load_digits`（8×8 影像，體積大）。
- `Pipeline` 串接、`OneHotEncoder`。
- SVM 的核技巧（RBF）、GradientBoosting、DBSCAN。
- `GridSearchCV` 的平行搜尋。

## 里程碑

| 階段 | 內容 | 狀態 |
|---|---|---|
| ✅ 已完成 | Linear/Logistic Regression、kNN、DecisionTree、kMeans、trainTestSplit、Metrics、ML.Plot | — |
| ✅ 第一階段 | loadIris/loadWine/loadDiabetes（內嵌原文資料）+ makeBlobs/makeRegression/makeClassification（Lib.Rng 可重現）；kNN iris 0.933、diabetes R² 0.518 | 完成 |
| ✅ 第二階段 | GaussianNB（iris 0.96）、LinearSVC（iris 0.967）、RandomForestClassifier（訓練 1.0） | 完成 |
| ✅ 第三階段 | polyFeatures（sklearn 順序）、Lasso（座標下降）、Ridge 獨立化、PCAModel（iris PC1 比例 0.9246）、KMeans.predict | 完成 |
| ✅ 第四階段 | Classifier/Regressor 介面、kFold/stratifiedKFold、crossValScore(Reg)、gridSearch(Reg)、MAE、classificationReport | 完成 |
| ❌ 第五階段 | digits、Pipeline、核 SVM、GBDT | 不做 |
