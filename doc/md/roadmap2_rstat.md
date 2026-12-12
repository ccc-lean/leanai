# rstat 功能藍圖（對齊 R，補足統計功能）

接續 [`roadmap1_tensor.md`](roadmap1_tensor.md)（已完成）。本文件規劃 `rstat` 尚缺的統計功能，
並記錄 `ml` 的功能搬遷計畫（只留真正的機器學習部分）。

## 規劃原則

- **不與其他套件重複**：
  - 矩陣運算（solve、inv、lstsq、eigSym、SVD）→ 直接依賴 `tensor`，不重寫。
  - 標準化、迴歸「擬合與預測」、分類/分群/評分 → 屬 `ml`，rstat 只做 `ml` 沒有的「統計推論」。
  - tensor 已有的 convolve/FFT/積分等數值工具不搬進 rstat。
- API 對齊 R：`d/p/q/r` 分佈函數、htest 輸出格式、`lm`/`summary` 版面。
- 驗證方式沿用 `tests/run_check.sh`：`tests/Check.lean` 輸出高精度數值，與 SciPy（`scipy.stats`）逐項比對，相對誤差 1e-7 以內。

## ml 功能搬遷計畫

| ml 現有 | 去向 | 理由 |
|---|---|---|
| `Preprocess.nextRand` / `rand01` / `shuffledIndices`（LCG） | **搬獨立的 `lib` 套件**（`Lib.Rng`，改用較佳的 PCG32） | 亂數是通用工具，sci/tensor/rstat/ml 都可能使用 |
| `Preprocess.StandardScaler` / `MinMaxScaler` | **搬 rstat**（第一階段） | 純統計轉換：mean/sd/min/max 皆為 rstat 既有函數 |
| `Preprocess.trainTestSplit` | 留 ml，改用 rstat 的抽樣 | 資料集切分是 ML 工作流 |
| `LinearModel.solveLinearSystem` | **刪除**，改用 `tensor` 的 `solve` | tensor 已有（含選軸選主元） |
| `LinearModel.LinearRegression`（ridge、predict） | 留 ml，內部改用 `tensor.lstsq` | 擬合與預測是 ML；統計推論版歸 rstat 的 `lm` |
| `LinearModel.LogisticRegression` | 留 ml | 真正 ML（分類器） |
| `Metrics` / `Neighbors` / `Tree` / `Cluster` / `Plot` | 留 ml | 真正 ML |

搬遷後的依賴關係：`rstat` 依賴 `tensor`（需要矩陣運算時）；`ml` 依賴 `tensor` 與 `rstat`（與現行依賴 `rplot→rstat` 併存）。

## 第一階段：敘述統計補完（✅ 已完成）

已於 `RStat/Descriptive.lean` 實作並與 SciPy 對照：`rank`（并列平均，= `rankdata(method="average")`）、`skewness`/`kurtosis`（g1/g2 母體動差版）、`IQR`、`mad`（R 常數 1.4826）、`table`、`covMatrix`/`corMatrix`（= `np.cov`/`np.corrcoef`）。

| 函數 | R 對應 | 說明 |
|---|---|---|
| `rank` | `rank(x)` | 秩（并列取平均，ties = "average"）；後續 wilcox/spearman 的基礎 |
| `skewness` / `kurtosis` | e1071 慣例 | 偏態與峰態（文件註明採 g1/g2 或修正版公式） |
| `IQR` | `IQR(x)` | 四分位距（重用 `quantile`） |
| `mad` | `mad(x)` | `1.4826 × median\|x − median\|` |
| `table` | `table(x)` | 次數表（值 → 出現次數） |
| `covMatrix` / `corMatrix` | `cov(X)` / `cor(X)` | 變異數/相關矩陣（輸入為列 = 觀測的矩陣） |

## 第二階段：可重現亂數與抽樣（✅ 已完成；實作於獨立 `lib` 套件）

`Lib.Rng`（PCG32，與官方 pcg_basic 演算法一致、Python 參考實作逐值相同）：`setSeed`、`runifWith`/`rnormWith`/`rexpWith`/`rpoisWith`/`rbinomWith`/`rgeomWith`/`rmultinomWith`、`sampleWith`（可/不可放回）、`shuffledIndices`。

| 函數 | R 對應 | 說明 |
|---|---|---|
| `Rng` + `setSeed` | `set.seed` | PCG32 亂數狀態型別（可重現；有別於 ml 內部用的 LCG） |
| `runifWith` / `rnormWith` / … | — | 各 `r*` 函數的「帶狀態」版本，與現有 `IO.rand` 版並存 |
| `sample` | `sample(x, n, replace)` | 抽樣（可放回/不可放回） |
| `sampleIndices` | — | 打亂索引（ml 的 `shuffledIndices` 搬入） |

## 第三階段：假設檢定（✅ 已完成；htest 輸出沿用）

已於 `RStat/Tests.lean` 實作並在 tests/run_check.sh 與 SciPy 對照：`«binom.test»`（精確二項 + Clopper–Pearson 區間）、`«prop.test»`（單一比例卡方 + Yates 校正 + Wilson 區間）、`«chisq.test»`（適合度）、`«chisq.testInd»`（獨立性）、`«var.test»`（F 檢定）、`«cor.test»`（Pearson + Fisher z 區間）、`corTestSpearman`（t 近似）、`«wilcox.test»`/`wilcoxPaired`（常態近似含 tie 與連續性校正，方向照 R）、`«ks.test»`/`ksTestTwo`（漸近 Kolmogorov 分佈）、`aov`（單因子 ANOVA 表）。`HTest` 新增 `statName` 欄位（t/X-squared/F/D），空的 `nullName`/`estimate` 會省略對應輸出區塊。

| 函數 | R 對應 | 說明 |
|---|---|---|
| `binom.test` | `binom.test` | 精確二項檢定（Clopper–Pearson 信賴區間） |
| `prop.test` | `prop.test` | 比例檢定（卡方；含 Yates 連續性校正選項） |
| `chisq.test` | `chisq.test` | 適合度檢定與獨立性檢定（期望值、自由度、p 值） |
| `var.test` | `var.test` | 兩變異數比 F 檢定（重用 `qf`/`pf`） |
| `cor.test` | `cor.test` | Pearson（t 分佈）與 Spearman（秩 + 常態近似） |
| `wilcox.test` | `wilcox.test` | Mann–Whitney U 與 Wilcoxon signed-rank（常態近似含 tie 校正） |
| `ks.test` | `ks.test` | Kolmogorov–Smirnov 單/雙樣本（漸近 p 值） |
| `anova` | `aov` + `anova` | 單因子變異數分析（F 檢定 + ANOVA 表輸出） |

## 第四階段：線性模型 `lm`（✅ 已完成；統計推論）

已於 `RStat/Lm.lean` 實作並在 tests/run_check.sh 與 numpy/scipy 對照：`lm`（SVD 求解係數、殘差、擬合值、σ̂²、vcov = σ̂²(ZᵀZ)⁻¹）、`LmResult.format`（summary.lm 版面：殘差摘要、係數表、Residual SE、R²/adj R²、F 檢定）、`predictLm`（信賴/預測區間，t 分佈）。矩陣運算（lstsq/matmul/inv/transpose）全部使用 tensor，未重寫。注意：R 的 F 檢定分子自由度不含截距。

矩陣運算全部使用 `tensor`（`lstsq`、`solve`、`inv`、`matmul`、`transpose`），rstat 只做統計層：

| 函數 | R 對應 | 說明 |
|---|---|---|
| `lm` | `lm(y ~ X)` | 係數（`tensor.lstsq`）、殘差、擬合值 |
| `summary.lm` | `summary(lm)` | 係數標準誤（`(XᵀX)⁻¹σ̂²` 對角線）、t 值、p 值、R²、adj R²、F 統計量、版面輸出 |
| `confint` | `confint(lm)` | 係數信賴區間 |
| `predict` | `predict(lm)` | 新資料預測 + 信賴/預測區間 |
| `anova.lm` | `anova(lm)` | 迴歸的 F 檢定表 |

（`ml.LinearRegression` 只有擬合與預測、無推論，兩者互補不重複。）

## 第五階段：更多分佈與多元統計（✅ 已完成）

已實作並與 scipy/numpy 對照：

- `dhyper`/`phyper`/`qhyper`（`RStat.Dist`）+ `rhyper`（IO）：對照 `scipy.stats.hypergeom` ✓
- `dmultinom`/`rmultinom`（`RStat.Dist`）+ `rmultinomWith`（`Lib.Rng`）：對照 `scipy.stats.multinomial` ✓
- `prcomp`（`RStat.Multivar.lean`）：共變異矩陣 + tensor 的 `eigSym`，輸出 sdev/loadings/scores/解釋變異比例，sdev 與 `np.linalg.eigh` 完全一致 ✓
- `mahalanobis`/`mahalanobisAll`：用 `tensor.inv`，與 `scipy.spatial.distance.mahalanobis` 一致 ✓
- `glm`（binomial 推論）：暫緩（ml 已有預測版，避免重複）

| 項目 | R 對應 | 說明 |
|---|---|---|
| `dhyper`/`phyper`/`qhyper` | Hypergeometric | 超幾何分佈（`lchoose` 已有） |
| `dmultinom` / `rmultinom` | Multinomial | 多項分佈 |
| `prcomp` | `prcomp` | 主成分分析：用 `tensor.eigSym` 對相關/共變異矩陣分解，輸出 loadings、解釋變異比例、分數 |
| `mahalanobis` | `mahalanobis` | 馬氏距離（`tensor.inv` 共變異矩陣） |
| `glm`（binomial 推論） | `glm(family=binomial)` | 視需求：IRLS + Wald z 檢定（ml 已有預測版，暫緩以避免重複） |

## 里程碑

| 階段 | 內容 | 狀態 |
|---|---|---|
| ✅ 已完成 | 15 種分佈 d/p/q/r、描述統計、`t.test`、117 頭 SciPy 比對 | — |
| ✅ ml 搬遷 | RNG 進獨立 `lib` 套件（PCG32 與 Python 參考實作逐值一致）、Scaler 進 rstat、ml 改用 tensor、刪 solveLinearSystem、12 項測試全過 | 完成 |
| ✅ 第一階段 | rank（并列平均）、skewness/kurtosis（g1/g2）、IQR、mad、table、covMatrix/corMatrix | 完成 |
| ✅ 第二階段 | PCG32 `Rng`、seed 版 `r*With`、`sample`/`shuffledIndices`（已移至獨立 lib 套件） | 完成 |
| ✅ 第三階段 | 八種假設檢定（binom/prop/chisq 適合度+獨立性/var/cor Pearson+Spearman/wilcox 秩和+配對/ks 單雙樣本/anova 表），scipy 對照 175 項全過 | 完成 |
| ✅ 第四階段 | lm（SVD 求解）、summary.lm 版面、係數 SE/t/p、R²/adj R²/F、predict 信賴/預測區間；矩陣運算用 tensor；scipy 對照 197 項全過 | 完成 |
| ✅ 第五階段 | hyper/multinom、PCA、mahalanobis | 完成 |
