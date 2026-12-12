import RStat

open RStat

/-- 顯示 t.test 的結果（錯誤時顯示錯誤訊息）。 -/
def showTest (r : Except String HTest) : IO Unit :=
  match r with
  | .ok h => IO.println h
  | .error msg => IO.println s!"錯誤：{msg}"

def before : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9]
def after  : Array Float := #[6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1]

/-- 印出「標籤 值（R 寫法）」。 -/
def showF (label : String) (r : String) (v : Float) : IO Unit :=
  IO.println s!"{padLeft label 24} = {fmtFixed v 6}    -- R: {r}"

def showNF (label : String) (r : String) (v : Nat) : IO Unit :=
  IO.println s!"{padLeft label 24} = {v}    -- R: {r}"

def main : IO Unit := do
  IO.println "=== 描述統計（資料：before 10 筆）==="
  showF "mean" "mean(before)" (mean before)
  showF "sd" "sd(before)" (sd before)
  showF "median" "median(before)" (median before)
  showF "quantile 0.25" "quantile(before, .25)" (quantile before 0.25)
  showF "cor(before, after)" "cor(before, after)" (cor before after)
  IO.println ""

  IO.println "=== 連續分佈（d 密度 / p 累積 / q 分位數）==="
  showF "pnorm 1.96" "pnorm(1.96)" (pnorm 1.96)
  showF "qnorm 0.975" "qnorm(0.975)" (qnorm 0.975)
  showF "pt 1.5, df 7" "pt(1.5, 7)" (pt 1.5 7)
  showF "qt 0.975, df 9" "qt(0.975, 9)" (qt 0.975 9)
  showF "dexp 0.5, rate 2" "dexp(0.5, 2)" (dexp 0.5 2)
  showF "pexp 0.8, rate 2" "pexp(0.8, 2)" (pexp 0.8 2)
  showF "qexp 0.9, rate 0.5" "qexp(0.9, 0.5)" (qexp 0.9 0.5)
  showF "dgamma 2.5, 3, 2" "dgamma(2.5, shape=3, scale=2)" (dgamma 2.5 3 2)
  showF "qgamma 0.7, 3, 2" "qgamma(0.7, shape=3, scale=2)" (qgamma 0.7 3 2)
  showF "dbeta 0.4, 2, 3" "dbeta(0.4, 2, 3)" (dbeta 0.4 2 3)
  showF "qbeta 0.3, 2, 5" "qbeta(0.3, 2, 5)" (qbeta 0.3 2 5)
  showF "dchisq 2.5, df 4" "dchisq(2.5, 4)" (dchisq 2.5 4)
  showF "pchisq 3.5, df 6" "pchisq(3.5, 6)" (pchisq 3.5 6)
  showF "qchisq 0.95, df 5" "qchisq(0.95, 5)" (qchisq 0.95 5)
  showF "dF 1.2, 5, 8" "df(1.2, df1=5, df2=8)" (dF 1.2 5 8)
  showF "pF 1.5, 4, 7" "pf(1.5, 4, 7)" (pF 1.5 4 7)
  showF "qF 0.9, 3, 10" "qf(0.9, 3, 10)" (qF 0.9 3 10)
  showF "dweibull 1.5, 2" "dweibull(1.5, 2)" (dweibull 1.5 2)
  showF "qweibull 0.6, 2, 3" "qweibull(0.6, 2, 3)" (qweibull 0.6 2 3)
  showF "dlogis 1.2" "dlogis(1.2)" (dlogis 1.2)
  showF "plogis 0.7" "plogis(0.7)" (plogis 0.7)
  showF "dcauchy 0.5" "dcauchy(0.5)" (dcauchy 0.5)
  showF "qcauchy 0.75" "qcauchy(0.75)" (qcauchy 0.75)
  IO.println ""

  IO.println "=== 離散分佈（k 以 Nat 表示）==="
  showF "dbinom 3, 10, 0.3" "dbinom(3, 10, 0.3)" (dbinom 3 10 0.3)
  showF "pbinom 4, 10, 0.3" "pbinom(4, 10, 0.3)" (pbinom 4 10 0.3)
  showNF "qbinom 0.7, 10, 0.3" "qbinom(0.7, 10, 0.3)" (qbinom 0.7 10 0.3)
  showF "dpois 2, 3.5" "dpois(2, 3.5)" (dpois 2 3.5)
  showF "ppois 3, 2.5" "ppois(3, 2.5)" (ppois 3 2.5)
  showNF "qpois 0.8, 4.2" "qpois(0.8, 4.2)" (qpois 0.8 4.2)
  showF "dgeom 3, 0.25" "dgeom(3, 0.25)" (dgeom 3 0.25)
  showF "pgeom 2, 0.4" "pgeom(2, 0.4)" (pgeom 2 0.4)
  showF "dnbinom 4, 5, 0.3" "dnbinom(4, 5, 0.3)" (dnbinom 4 5 0.3)
  showF "pnbinom 6, 5, 0.3" "pnbinom(6, 5, 0.3)" (pnbinom 6 5 0.3)
  IO.println ""

  IO.println "=== 亂數產生（r* 函數，每次執行結果不同）==="
  let xs ← (Array.range 10000).mapM (fun _ => rnorm)
  IO.println s!"rnorm 10000 樣本          均值 {fmtFixed (mean xs) 6} 標準差 {fmtFixed (sd xs) 6}    -- 理論 (0, 1)"
  let xs ← (Array.range 10000).mapM (fun _ => rgamma 3 2)
  IO.println s!"rgamma(3, 2) 10000 樣本   均值 {fmtFixed (mean xs) 6} 標準差 {fmtFixed (sd xs) 6}    -- 理論 (6, 3.464)"
  let xs ← (Array.range 10000).mapM (fun _ => rexp 0.5)
  IO.println s!"rexp(0.5) 10000 樣本      均值 {fmtFixed (mean xs) 6} 標準差 {fmtFixed (sd xs) 6}    -- 理論 (2, 2)"
  let ks ← (Array.range 10000).mapM (fun _ => rpois 4.2)
  IO.println s!"rpois(4.2) 10000 樣本     均值 {fmtFixed (mean (ks.map (fun (k : Nat) => k.toFloat))) 6}               -- 理論 4.2"
  let ks ← (Array.range 10000).mapM (fun _ => rbinom 10 0.3)
  IO.println s!"rbinom(10, 0.3) 10000 樣本 均值 {fmtFixed (mean (ks.map (fun (k : Nat) => k.toFloat))) 6}               -- 理論 3"
  IO.println ""

  IO.println "=== 假設檢定（第三階段；輸出格式與 R 相近）==="
  showTest («binom.test» 65 100 0.5)
  showTest («prop.test» 80 100 0.5)
  showTest («chisq.test» #[10.0, 20.0, 30.0])
  showTest («chisq.testInd» #[#[10.0, 20.0], #[20.0, 30.0]])
  showTest («var.test» #[1.0, 2.0, 3.0, 4.0, 5.0] #[2.0, 4.0, 6.0, 8.0, 10.0, 12.0])
  showTest («cor.test» #[1.0, 2.0, 3.0, 4.0, 5.0] #[2.0, 1.0, 4.0, 3.0, 5.0])
  showTest (corTestSpearman #[1.0, 2.0, 3.0, 4.0, 5.0] #[2.0, 1.0, 4.0, 3.0, 5.0])
  showTest («wilcox.test» #[1.0, 2.0, 3.0, 4.0, 5.0] #[2.0, 3.0, 4.0, 5.0, 6.0])
  showTest (wilcoxPaired #[1.0, 2.0, 3.0, 4.0, 5.0] #[2.0, 1.0, 4.0, 3.0, 5.0])
  showTest («ks.test» #[1.0, 2.0, 3.0, 4.0, 5.0] (fun v => pnorm v))
  match aov #[#[1.0, 2.0, 3.0], #[2.0, 3.0, 4.0], #[5.0, 6.0, 7.0]] with
  | .ok a => IO.println a
  | .error e => IO.println s!"錯誤：{e}"

  IO.println "=== 多元統計（第五階段）==="
  IO.println s!"dhyper(2, 8, 4, 5) = {dhyper 2 8 4 5}、phyper = {phyper 2 8 4 5}、qhyper(0.9) = {qhyper 0.9 8 4 5}"
  match dmultinom #[2, 1, 1] #[0.5, 0.3, 0.2] with
  | .ok v => IO.println s!"dmultinom [2,1,1] = {v}"
  | .error e => IO.println s!"dmultinom 錯誤：{e}"
  let counts ← rmultinom 1000 #[0.5, 0.3, 0.2]
  IO.println s!"rmultinom 1000 = {counts}（理論 [500, 300, 200]）"
  let pcaX : Array (Array Float) := #[#[1.0, 1.0], #[2.0, 2.0], #[3.0, 3.0], #[4.0, 4.0],
    #[1.2, 1.4], #[2.8, 2.6], #[3.5, 3.9], #[4.2, 4.1]]
  match prcomp pcaX with
  | .ok pca => do
    IO.println s!"prcomp：sdev = {pca.sdev}、解釋變異比例 = {pca.proportionVar}"
    IO.println s!"loadings = {pca.loadings}"
  | .error e => IO.println s!"prcomp 錯誤：{e}"
  match mahalanobis #[2.0, 2.0] #[0.0, 0.0] #[#[1.0, 0.5], #[0.5, 1.0]] with
  | .ok d => IO.println s!"mahalanobis = {d}"
  | .error e => IO.println s!"mahalanobis 錯誤：{e}"

  IO.println "=== 線性模型 lm（第四階段；summary 版面與 R 相近）==="
  match lm (before.map (fun v => #[v])) after with
  | .ok m => IO.println m
  | .error e => IO.println s!"錯誤：{e}"

  IO.println "=== t 檢定（輸出格式與 R 相近）==="
  showTest («t.test» before (some after))
  showTest («t.test» before (some after) (varEqual := true))
  showTest («t.test» before (mu := 5.5))
  showTest («t.test» before (some after) (paired := true))
  showTest («t.test» before (some after) (alternative := .less))
