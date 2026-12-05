# rstat

以 Lean 4 實作的機率與統計函式庫，函式名稱與參數盡量對齊 R 的 API。目前已完成描述統計、常用分佈函數、以及 `t.test`（單樣本、雙樣本、Welch、等變異、成對，三種對立假設）。

rstat 不依賴其他套件，資料直接使用 `Array Float`。

## 環境需求

- Lean **4.36.0**（由 `lean-toolchain` 指定，elan 會自動安裝）。

## 目錄結構

```
rstat/
├── lakefile.lean
├── lean-toolchain
├── RStat.lean                 # 根模組
├── RStat/
│   ├── Special.lean           # lgamma、pbeta、pgamma、pnorm/qnorm、pt/qt/dt、dnorm
│   ├── Descriptive.lean       # sum、mean、var、sd、median、quantile、min、max、cov、cor
│   ├── Format.lean            # 數字格式化（類似 R 的 format、format.pval）
│   └── Htest.lean             # htest 結構、R 風格輸出、t.test
├── Demo.lean                  # 使用範例
└── tests/
    ├── Check.lean             # 輸出 Lean 端的高精度數值
    ├── reference.py           # 以 SciPy 計算參考值並比對
    └── run_check.sh           # 一鍵執行上述檢查
```

## 執行方式

```bash
cd rstat
lake build
lake env lean Demo.lean        # 示範：描述統計、分佈函數、各種 t.test
```

## API 對照

### 描述統計

| R | rstat | 說明 |
|---|---|---|
| `length(x)` | `RStat.length x` | 長度 |
| `sum(x)` | `RStat.sum x` | 總和 |
| `mean(x)` | `RStat.mean x` | 平均值 |
| `var(x)` | `RStat.var x` | 樣本變異數（除以 n-1） |
| `sd(x)` | `RStat.sd x` | 樣本標準差 |
| `median(x)` | `RStat.median x` | 中位數 |
| `quantile(x, p)` | `RStat.quantile x p` | 分位數（type 7，與 R 預設相同） |
| `min(x)` / `max(x)` | `RStat.min x` / `RStat.max x` | 最小、最大值 |
| `cov(x, y)` | `RStat.cov x y` | 共變異數 |
| `cor(x, y)` | `RStat.cor x y` | Pearson 相關係數 |

### 分佈函數

| R | rstat | 說明 |
|---|---|---|
| `dnorm(x, mean, sd)` | `dnorm x (mean := 0) (sd := 1)` | 常態密度 |
| `pnorm(q, mean, sd)` | `pnorm q (mean := 0) (sd := 1)` | 常態累積分佈 |
| `qnorm(p, mean, sd)` | `qnorm p (mean := 0) (sd := 1)` | 常態分位數 |
| `dt(x, df)` | `dt x df` | t 分佈密度 |
| `pt(q, df)` | `pt q df` | t 分佈累積分佈 |
| `qt(p, df)` | `qt p df` | t 分佈分位數 |
| `pbeta(q, a, b)` | `pbeta q a b` | 正規化不完全 beta |
| `pgamma(q, shape)` | `pgamma q shape` | 正規化不完全 gamma（速率 1） |
| `lgamma(x)` / `gamma(x)` | `lgamma x` / `gamma x` | 對數 Gamma 與 Gamma（x > 0） |

### 假設檢定

`«t.test»` 是 R 的 `t.test` 在 Lean 中的名稱（Lean 允許用 `«»` 包住含點號的識別字）。參數名稱與預設值與 R 相同：

| R 參數 | rstat 參數 | 預設 |
|---|---|---|
| `x` | `x : Array Float` | 必填 |
| `y` | `y : Option (Array Float)` | `none`（單樣本） |
| `alternative` | `alternative : Alt` | `.twoSided`（另有 `.less`、`.greater`） |
| `mu` | `mu : Float` | `0` |
| `paired` | `paired : Bool` | `false` |
| `var.equal` | `varEqual : Bool` | `false` |
| `conf.level` | `confLevel : Float` | `0.95` |

回傳值是 `Except String HTest`：參數錯誤（例如樣本太少、成對樣本長度不同）時回傳錯誤訊息，否則回傳 `HTest`。`HTest` 的欄位對應 R 的 htest 物件：`statistic`、`parameter`（自由度）、`pValue`、`confInt`、`estimate`、`stdErr` 等，`toString` 會印出與 R 相近的版面。

## 使用範例

```lean
import RStat
open RStat

def before : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9]
def after  : Array Float := #[6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1]

-- 雙樣本 Welch t 檢定（R 的 t.test(before, after)）
#eval match «t.test» before (some after) with
  | .ok h => IO.println h
  | .error e => IO.println e

-- 單樣本，虛無假設 mu = 5.5，等同 R 的 t.test(before, mu = 5.5)
-- 成對檢定，等同 R 的 t.test(before, after, paired = TRUE)
-- 單尾檢定，等同 R 的 t.test(before, after, alternative = "less")
```

Demo 中的 `showTest` 就是上述 `match` 的包裝。

### 輸出範例

以下是 `«t.test» before (some after)` 的實際輸出（Lean 4.36.0）：

```
	Welch Two Sample t-test

data:  x and y
t = -4.78, df = 17.88, p-value = 0.0001523
alternative hypothesis: true difference in means is not equal to 0
95 percent confidence interval:
 -1.296 -0.5043
sample estimates:
mean of x mean of y
    5.650     6.550
```

成對檢定的輸出：

```
	Paired t-test

data:  x and y
t = -4.357, df = 9, p-value = 0.001831
alternative hypothesis: true mean difference is not equal to 0
95 percent confidence interval:
 -1.367 -0.4327
sample estimates:
mean difference
        -0.9000
```

## 驗證

為了確認數值正確，我把所有函數與 `t.test` 的結果和 SciPy 1.18.1 比對，共 77 項，包括：

- 描述統計與相關係數。
- `pnorm`、`qnorm`、`pt`、`qt`、`dt`、`dnorm`、`pbeta`、`pgamma`、`lgamma`。
- 單樣本（雙尾、單尾、不同 `mu`）、Welch（雙尾、單尾、不同 `mu`）、等變異、不同信賴水準、成對（雙尾、單尾）。

比對結果：77 項全部一致，相對誤差在 1e-7 以內。

執行方式：

```bash
sh tests/run_check.sh
```

需要先安裝 SciPy（`pip install scipy`）。

## 與 R 的差異

- 這裡的數值方法（Lanczos lgamma、不完全 beta 與 gamma 的連分式、二分法分位數）與 R 使用的演算法不同，結果在 1e-7 以內一致，但不是逐位元相同。
- 輸出格式與 R 相近，但不是完全相同。例如 R 會依向量統一小數位數，rstat 是逐個數值格式化。
- 目前不支援 `NA`（缺失值）。樣本中若含 `NaN`，結果可能是 `NaN`。
- 沒有公式介面（`y ~ g`），資料需要明確傳入。
- `alternative` 是列舉 `Alt`，不是字串。

## 目前尚未實作

- 其他檢定：`var.test`、`cor.test`、`chisq.test`、`wilcox.test`、`prop.test`。
- 隨機數產生：`rnorm`、`runif`、`set.seed`。
- 更多分佈：`pchisq`、`pf`、`pbinom` 等。
- 資料框架與公式介面。

以上是接下來可以擴充的方向。
