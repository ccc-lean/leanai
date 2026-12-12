# 第 3 章：RStat 與 RPlot — 統計與繪圖（對應 R / SciPy + matplotlib）

> **對應 Python 套件**：SciPy `stats`（命名則直接對齊 R）；繪圖對應 matplotlib
> **前置**：[01-tensor.md](01-tensor.md)、[02-dataframe.md](02-dataframe.md)
> **原始碼**：`sci/rstat/`（模組 `RStat`）、`sci/rplot/`（模組 `RPlot`）

## 學完能做什麼

- 算描述統計：平均、標準差、中位數、分位數、相關係數
- 用機率分佈回答「機率是多少」與「門檻在哪」
- 做假設檢定（t 檢定、二項檢定等），讀懂 p 值與信賴區間
- 跑線性迴歸 `lm`，拿到含標準誤、t 值、R² 的完整推論報告
- 把資料畫成 SVG 圖檔（散佈、直方、長條、箱形），用瀏覽器打開

## 核心概念

### 資料長相：就是 `Array Float`

RStat 不用 DataFrame，一組觀測值就是 `Array Float`（`#[5.1, 4.9, ...]`）。
從 DataFrame 取欄位時，用上一章的 `getFloatCol` 再濾掉缺值即可。

### 分佈的 d / p / q / r 四個字母（R 的命名法）

每個分佈都有一組函數，字首決定問題類型：

- **d**（density/pmf）：「恰好等於這個值的密度／機率」，
  如 `dbinom 3 10 0.3` = 丟 10 次、成功率 0.3、恰好成功 3 次的機率。
- **p**（probability/cdf）：「小於等於這個值的累積機率」，
  如 `pnorm 1.96 ≈ 0.975`——這就是「95% 信賴區間用 1.96」的由來。
- **q**（quantile）：p 的反函數，「累積機率到 97.5% 的位置在哪」，
  `qnorm 0.975 ≈ 1.96`。
- **r**（random）：抽一個隨機樣本，如 `rnorm`（IO，每次執行不同；
  要可重現請改用第 1 章的 `Lib.Rng` 狀態版）。

支援的分佈包括常態（norm）、t、指數（exp）、gamma、beta、
卡方（chisq）、F、weibull、logistic、cauchy、二項（binom）、
Poisson（pois）、幾何（geom）、負二項（nbinom）、超幾何（hyper）等。

### 假設檢定：先假設「沒差」，再看資料有多反常

t 檢定的直覺：假設兩組平均其實相同（虛無假設），
那麼看到現在這麼大的差距，機率（p 值）有多小？
p 值很小（慣例 < 0.05）表示「沒差」說不通，差距大概是真的。
`«t.test» x (some y)` 做雙樣本 Welch t 檢定（不假設變異數相等），
`(paired := true)` 做成對檢定（同一批人前後測），
只給 `x` 則是單樣本檢定（可加 `(mu := 5.5)` 指定比較值）。
函數名含點號，Lean 裡要用 `«t.test»` 這種寫法。
結果是 `HTest` 結構，可直接印（格式近 R），也可取 `.pValue`、
`.statistic`、`.confInt` 等欄位自己用。

### lm：迴歸不只給線，還給「這條線可不可信」

`lm X y`（X 每列一筆觀測、每欄一個預測變數；截距自動加）
回傳 `LmResult`：係數、截距、殘差、每個係數的標準誤與 p 值、
R²（解釋了多少變異）、F 檢定。印出來就是 R 的 `summary.lm` 版面。
和第 4 章 ML 的 `LinearRegression` 分工：那邊重預測，這邊重推論。

### RPlot：圖是值，存檔是 SVG

`RPlot.plot xs ys "p" ...` 造出一張圖（`"p"` 點、`"l"` 線、`"b"` 點加線），
`abline`、`lines`、`points` 等函數把圖層疊上去（回傳新圖，不改原圖），
最後 `RPlot.savePlot p "檔名.svg"` 存檔。SVG 是向量圖，
瀏覽器直接開，放大不糊。

## 完整可跑範例

情境：10 位學員訓練前（before）與訓練後（after）的測驗分數。
存成 `tut03.lean`，在 leanai 根目錄執行 `lake env lean --run tut03.lean`：

```lean
import RStat
import RPlot

open RStat

def must {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok v => pure v
  | .error msg => throw (IO.userError msg)

def before : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9]
def after  : Array Float := #[6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1]

def main : IO Unit := do
  -- 描述統計
  IO.println s!"mean before = {mean before}"
  IO.println s!"sd before = {sd before}"
  IO.println s!"median before = {median before}"
  IO.println s!"quantile before 0.25 = {quantile before 0.25}"
  IO.println s!"cor before after = {cor before after}"

  -- 分佈：d 密度 / p 累積機率 / q 分位數（命名同 R）
  IO.println s!"pnorm 1.96 = {pnorm 1.96}        -- P(Z <= 1.96)"
  IO.println s!"qnorm 0.975 = {qnorm 0.975}      -- 反過來：累積 97.5% 的位置"
  IO.println s!"dbinom 3 10 0.3 = {dbinom 3 10 0.3}  -- 10 次成功 3 次的機率"
  IO.println s!"pbinom 4 10 0.3 = {pbinom 4 10 0.3}  -- 成功 <= 4 次的機率"
  IO.println s!"dpois 2 3.5 = {dpois 2 3.5}"

  -- 假設檢定：t 檢定（輸出格式近 R）
  let tt ← must («t.test» before (some after))
  IO.println tt
  let paired ← must («t.test» before (some after) (paired := true))
  IO.println s!"paired t-test p-value = {paired.pValue}"
  let bt ← must («binom.test» 65 100 0.5)
  IO.println s!"binom.test 65/100 p-value = {bt.pValue}"

  -- 線性迴歸 lm：after ~ before，含統計推論
  let model ← must (lm (before.map (fun v => #[v])) after)
  IO.println model
  IO.println s!"coef = {model.coef}, intercept = {model.intercept}, R2 = {model.r2}"

  -- 繪圖：輸出 SVG 檔（用瀏覽器打開）
  let p1 := RPlot.plot before after "p" "before vs after" "before" "after"
  let p1 := RPlot.abline p1 model.intercept model.coef[0]! "red"
  RPlot.savePlot p1 "/tmp/scatter.svg"
  RPlot.savePlot (RPlot.hist before "before 直方圖" "值" "次數") "/tmp/hist.svg"
  RPlot.savePlot
    (RPlot.barplot #[12, 7, 15, 9] #["蘋果", "香蕉", "芭樂", "柳丁"]
      "水果產量" "種類" "公斤") "/tmp/barplot.svg"
  RPlot.savePlot
    (RPlot.boxplot #[before, after] #["before", "after"] "箱形圖" "組別" "值")
    "/tmp/boxplot.svg"
  IO.println "已寫出 /tmp/scatter.svg /tmp/hist.svg /tmp/barplot.svg /tmp/boxplot.svg"
```

預期輸出：

```text
mean before = 5.650000
sd before = 0.437798
median before = 5.750000
quantile before 0.25 = 5.350000
cor before after = -0.204442
pnorm 1.96 = 0.975002        -- P(Z <= 1.96)
qnorm 0.975 = 1.959964      -- 反過來：累積 97.5% 的位置
dbinom 3 10 0.3 = 0.266828  -- 10 次成功 3 次的機率
pbinom 4 10 0.3 = 0.849732  -- 成功 <= 4 次的機率
dpois 2 3.5 = 0.184959

	Welch Two Sample t-test

data:  x and y
t = -4.78, df = 17.88, p-value = 0.0001523
alternative hypothesis: true difference in means is not equal to 0
95 percent confidence interval:
 -1.296 -0.5043
sample estimates:
mean of x mean of y
    5.650     6.550

paired t-test p-value = 0.001831
binom.test 65/100 p-value = 0.003518

Residuals:
       Min        1Q    Median        3Q       Max
   -0.5464   -0.3406  -0.01232    0.2685    0.5783

Coefficients:
                Estimate  Std. Error   t value    Pr(>|t|)
 (Intercept)     7.61449      1.8069     4.214    0.002939
          x1   -0.188406     0.31894   -0.5907      0.5710

Residual standard error: 0.4189 on 8 degrees of freedom
Multiple R-squared: 0.04180, Adjusted R-squared: -0.07798
F-statistic: 0.349 on 1 and 8 DF, p-value: 0.5710

coef = #[-0.188406], intercept = 7.614493, R2 = 0.041797
已寫出 /tmp/scatter.svg /tmp/hist.svg /tmp/barplot.svg /tmp/boxplot.svg
```

### 解說

- 訓練後平均 6.55、訓練前 5.65，t 檢定 p ≈ 0.00015：
  若真沒進步，看到這種差距的機率約萬分之 1.5，進步是真的。
  成對檢定（同一批人）p ≈ 0.0018，結論相同。
- 但 `lm` 用 before 預測 after 的 R² 只有 0.04、係數 p = 0.57：
  「訓練前分數高的人，訓練後不見得高」——平均進步和個人預測是兩回事。
  相關係數 -0.20 也說了同樣的事。
- `abline p intercept coef` 把迴歸線疊上散佈圖，
  線幾乎水平，正是 R² 很低的樣子。打開 `/tmp/scatter.svg` 看看。
- `binom.test 65 100 0.5`：100 次成功 65 次，若成功率真的是 0.5，
  p ≈ 0.0035，證據顯示成功率比 0.5 高。

## 常用 API 表

| 用途 | leanai | R / SciPy 對照 |
|---|---|---|
| 平均／標準差／變異數 | `mean x`、`sd x`、`var x` | `mean`、`sd`、`var` |
| 中位數／分位數 | `median x`、`quantile x 0.25`、`IQR x` | `median`、`quantile`、`IQR` |
| 相關／共變異 | `cor x y`、`cov x y` | `cor`、`cov` |
| 常態分佈 | `dnorm`、`pnorm`、`qnorm`、`rnorm`（IO） | 同名（R） |
| t 分佈 | `pt t df`、`qt p df`、`rt df`（IO） | 同名 |
| 二項／Poisson | `dbinom k n p`、`pbinom`、`qbinom`；`dpois k λ`、`ppois`、`qpois` | 同名 |
| 其他分佈 | `dexp/pexp/qexp`、`dgamma/qgamma`、`dbeta/qbeta`、`dchisq/pchisq/qchisq`、`dF/pF/qF` 等 | 同名 |
| t 檢定 | `«t.test» x (some y)`、`(paired := true)`、`(mu := ...)`、`«t.test» x` | `t.test` |
| 其他檢定 | `«binom.test»`、`«prop.test»`、`«chisq.test»`、`«var.test»`、`«cor.test»`、`«wilcox.test»`、`«ks.test»`、`aov` | 同名 |
| 線性迴歸 | `lm X y`（Except，結果印出近 `summary.lm`） | `lm(y ~ X)` |
| 主成分 | `prcomp X`（Except） | `prcomp` |
| 散佈／折線圖 | `RPlot.plot xs ys "p"/"l"/"b" 標題 xlab ylab` | `plot` / `plt.scatter` |
| 疊圖層 | `RPlot.abline p a b "red"`、`RPlot.lines`、`RPlot.points`、`RPlot.curveAdd` | `abline`、`lines`、`points` |
| 直方／長條／箱形 | `RPlot.hist x`、`RPlot.barplot heights names`、`RPlot.boxplot groups names` | `hist`、`barplot`、`boxplot` |
| 函數曲線 | `RPlot.curve f x0 x1` | `curve` |
| 存圖 | `RPlot.savePlot p "x.svg"`（IO） | `ggsave` / `plt.savefig` |

## 練習題

1. **信賴區間的 1.96**：算 `qnorm 0.995` 與 `pnorm 2.576`，
   說明 99% 信賴區間為什麼用約 2.576。
   *提示*：雙尾各留 0.5%，所以查累積 99.5% 的位置。
2. **單樣本檢定**：檢定 before 的平均是否等於 6.0，
   印出 p 值並下結論。
   *提示*：`«t.test» before (mu := 6.0)`，不給第二組。
3. **畫密度曲線**：用 `RPlot.curve (fun x => dnorm x) (-3) 3`
   畫標準常態密度，存成 SVG 打開看形狀。
   *提示*：`curve` 的參數順序是函數、起點、終點；標題等可再用 `RPlot.title` 補。

## 下一步

統計回答「差異真不真」，機器學習回答「新資料怎麼預測」：
[04-ml.md](04-ml.md)。上一章：[02-dataframe.md](02-dataframe.md)。
