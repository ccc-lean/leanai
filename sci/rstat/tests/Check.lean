import RStat
open RStat

def before : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9]
def after  : Array Float := #[6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1]

def line (name : String) (x : Float) : IO Unit := IO.println s!"{name} {fmtFixed x 12}"

def tline (name : String) (r : Except String HTest) : IO Unit :=
  match r with
  | .ok h => do
    line (name ++ " stat") h.statistic
    line (name ++ " df") h.parameter
    line (name ++ " p") h.pValue
    line (name ++ " lo") h.confInt.1
    line (name ++ " hi") h.confInt.2
  | .error e => IO.println s!"{name} ERR {e}"

def main : IO Unit := do
  line "mean_before" (mean before)
  line "sd_before" (sd before)
  line "median_before" (median before)
  line "q25_before" (quantile before 0.25)
  line "cor" (cor before after)
  line "pnorm_1.96" (pnorm 1.96)
  line "pnorm_-2.5" (pnorm (-2.5))
  line "qnorm_0.975" (qnorm 0.975)
  line "qnorm_0.001" (qnorm 0.001)
  line "pt_1.5_7" (pt 1.5 7)
  line "pt_-3_4" (pt (-3) 4)
  line "pt_30_3" (pt 30 3)
  line "qt_0.975_9" (qt 0.975 9)
  line "qt_0.995_2" (qt 0.995 2)
  line "qt_0.025_30" (qt 0.025 30)
  line "dt_0.5_5" (dt 0.5 5)
  line "dnorm_0.7" (dnorm 0.7)
  line "pbeta_0.3_2_5" (pbeta 0.3 2 5)
  line "pgamma_3_2" (pgamma 3 2)
  line "pgamma_0.5_10" (pgamma 0.5 10)
  line "lgamma_0.3" (lgamma 0.3)
  line "lgamma_7.5" (lgamma 7.5)
  -- 連續分佈：d / p / q
  line "dunif_0.3_2_5" (dunif 0.3 2 5)
  line "punif_3.5_2_5" (punif 3.5 2 5)
  line "qunif_0.4_2_5" (qunif 0.4 2 5)
  line "dexp_0.5_2" (dexp 0.5 2)
  line "pexp_0.8_2" (pexp 0.8 2)
  line "qexp_0.9_0.5" (qexp 0.9 0.5)
  line "dlogis_1.2" (dlogis 1.2)
  line "dlogis_2_3_0.5" (dlogis 2 3 0.5)
  line "plogis_0.7" (plogis 0.7)
  line "qlogis_0.8" (qlogis 0.8)
  line "dcauchy_0.5" (dcauchy 0.5)
  line "pcauchy_1.5_2_0.5" (pcauchy 1.5 2 0.5)
  line "qcauchy_0.75" (qcauchy 0.75)
  line "dweibull_1.5_2" (dweibull 1.5 2)
  line "dweibull_2_3_2" (dweibull 2 3 2)
  line "pweibull_1.2_1.5" (pweibull 1.2 1.5)
  line "qweibull_0.6_2_3" (qweibull 0.6 2 3)
  line "dgamma_2.5_3_2" (dgamma 2.5 3 2)
  line "pgamma_5_3_2" (pgamma 5 3 2)
  line "qgamma_0.7_3_2" (qgamma 0.7 3 2)
  line "dbeta_0.4_2_3" (dbeta 0.4 2 3)
  line "qbeta_0.3_2_5" (qbeta 0.3 2 5)
  line "dchisq_2.5_4" (dchisq 2.5 4)
  line "pchisq_3.5_6" (pchisq 3.5 6)
  line "qchisq_0.95_5" (qchisq 0.95 5)
  line "dF_1.2_5_8" (dF 1.2 5 8)
  line "pF_1.5_4_7" (pF 1.5 4 7)
  line "qF_0.9_3_10" (qF 0.9 3 10)
  -- 離散分佈：d / p / q
  line "dbinom_3_10_0.3" (dbinom 3 10 0.3)
  line "pbinom_4_10_0.3" (pbinom 4 10 0.3)
  line "qbinom_0.7_10_0.3" (qbinom 0.7 10 0.3).toFloat
  line "dpois_2_3.5" (dpois 2 3.5)
  line "ppois_3_2.5" (ppois 3 2.5)
  line "qpois_0.8_4.2" (qpois 0.8 4.2).toFloat
  line "dgeom_3_0.25" (dgeom 3 0.25)
  line "pgeom_2_0.4" (pgeom 2 0.4)
  line "qgeom_0.9_0.3" (qgeom 0.9 0.3).toFloat
  line "dnbinom_4_5_0.3" (dnbinom 4 5 0.3)
  line "pnbinom_6_5_0.3" (pnbinom 6 5 0.3)
  line "qnbinom_0.5_5_0.3" (qnbinom 0.5 5 0.3).toFloat
  -- 敘述統計補完（rank/skewness/kurtosis/IQR/mad/table/covMatrix/corMatrix）
  let xr : Array Float := #[1.0, 2.0, 2.0, 4.0, 5.0, 5.0, 5.0, 8.0]
  let rk := rank xr
  for i in [0:rk.size] do
    line s!"rank_{i}" rk[i]!
  line "skewness_x" (skewness xr)
  line "kurtosis_x" (kurtosis xr)
  line "iqr_x" (IQR xr)
  line "mad_x" (mad xr)
  let tbl := table xr
  for p in tbl do
    line s!"tbl_c_{fmtFixed p.1 0}" p.2.toFloat
  let Xm : Array (Array Float) := (Array.range before.size).map fun i => #[before[i]!, after[i]!]
  match covMatrix Xm with
  | .ok cm2 => do
    line "covmat_00" cm2[0]![0]!
    line "covmat_01" cm2[0]![1]!
    line "covmat_11" cm2[1]![1]!
  | .error e => IO.println s!"covMatrix ERR {e}"
  match corMatrix Xm with
  | .ok rm2 => line "cormat_01" rm2[0]![1]!
  | .error e => IO.println s!"corMatrix ERR {e}"
  let xp5 : Array Float := #[1.0, 2.0, 3.0, 4.0, 5.0]
  let yp5 : Array Float := #[2.0, 1.0, 4.0, 3.0, 5.0]
  -- 假設檢定（第三階段）
  tline "binom" («binom.test» 65 100 0.5)
  tline "prop" («prop.test» 80 100 0.5 false)
  tline "chisqgof" («chisq.test» #[10.0, 20.0, 30.0])
  tline "chisqind" («chisq.testInd» #[#[10.0, 20.0], #[20.0, 30.0]])
  tline "vartest" («var.test» before after)
  tline "cortest" («cor.test» xp5 yp5)
  match corTestSpearman xp5 yp5 with
  | .ok sp2 => line "spearman_p" sp2.pValue
  | .error e => IO.println s!"spearman ERR {e}"
  match «wilcox.test» xp5 #[2.0, 3.0, 4.0, 5.0, 6.0] with
  | .ok wt2 => line "wilcox_p" wt2.pValue
  | .error e => IO.println s!"wilcox ERR {e}"
  match wilcoxPaired xp5 yp5 with
  | .ok wp2 => line "wilcoxp_p" wp2.pValue
  | .error e => IO.println s!"wilcoxPaired ERR {e}"
  match «ks.test» xp5 (fun v => pnorm v) with
  | .ok ks1 => do
    line "ks_stat" ks1.statistic
    line "ks_p" ks1.pValue
  | .error e => IO.println s!"ks ERR {e}"
  match aov #[#[1.0, 2.0, 3.0], #[2.0, 3.0, 4.0], #[5.0, 6.0, 7.0]] with
  | .ok a1 => do
    line "anova_f" a1.fStat
    line "anova_p" a1.pValue
  | .error e => IO.println s!"aov ERR {e}"
  -- 超幾何、多項分佈、PCA、馬氏距離（第五階段）
  line "dhyper_2_8_4_5" (dhyper 2 8 4 5)
  line "phyper_2_8_4_5" (phyper 2 8 4 5)
  line "qhyper_09_8_4_5" (qhyper 0.9 8 4 5).toFloat
  match dmultinom #[2, 1, 1] #[0.5, 0.3, 0.2] with
  | .ok v => line "dmultinom_211" v
  | .error e => IO.println s!"dmultinom ERR {e}"
  let pcaX : Array (Array Float) := #[#[1.0, 1.0], #[2.0, 2.0], #[3.0, 3.0], #[4.0, 4.0],
    #[1.2, 1.4], #[2.8, 2.6], #[3.5, 3.9], #[4.2, 4.1]]
  match prcomp pcaX with
  | .ok pca => do
    line "pca_sdev0" pca.sdev[0]!
    line "pca_sdev1" pca.sdev[1]!
    line "pca_abs0" (if pca.loadings[0]![0]! < 0 then -pca.loadings[0]![0]! else pca.loadings[0]![0]!)
    line "pca_abs1" (if pca.loadings[1]![0]! < 0 then -pca.loadings[1]![0]! else pca.loadings[1]![0]!)
    line "pca_prop0" pca.proportionVar[0]!
  | .error e => IO.println s!"prcomp ERR {e}"
  match mahalanobis #[2.0, 2.0] #[0.0, 0.0] #[#[1.0, 0.5], #[0.5, 1.0]] with
  | .ok d => line "mahal_2_2" d
  | .error e => IO.println s!"mahalanobis ERR {e}"
  -- 線性模型 lm（第四階段）
  let lmx : Array (Array Float) := #[#[0.0], #[1.0], #[2.0], #[3.0], #[4.0]]
  let lmy : Array Float := #[1.1, 2.9, 5.3, 6.7, 9.1]
  match lm lmx lmy with
  | .ok m => do
    line "lm_intercept" m.intercept
    line "lm_coef1" m.coef[0]!
    line "lm_se0" m.seIntercept
    line "lm_se1" m.seCoef[0]!
    line "lm_t0" m.tIntercept
    line "lm_t1" m.tCoef[0]!
    line "lm_p0" m.pIntercept
    line "lm_p1" m.pCoef[0]!
    line "lm_r2" m.r2
    line "lm_adjr2" m.adjR2
    line "lm_f" m.fStat
    line "lm_fp" m.fPValue
    line "lm_sigma" (Float.sqrt m.sigma2)
    let pvC ← IO.ofExcept (predictLm m #[#[2.5]] .confidence)
    line "lm_pred_fit" pvC[0]!.1
    line "lm_pred_conf_lo" pvC[0]!.2.1
    line "lm_pred_conf_hi" pvC[0]!.2.2
    let pvP ← IO.ofExcept (predictLm m #[#[2.5]] .prediction)
    line "lm_pred_pred_lo" pvP[0]!.2.1
    line "lm_pred_pred_hi" pvP[0]!.2.2
  | .error e => IO.println s!"lm ERR {e}"
  let lmx2 : Array (Array Float) := #[#[1.0, 1.0], #[2.0, 1.0], #[3.0, 2.0], #[4.0, 2.0]]
  match lm lmx2 #[6.0, 8.0, 13.0, 15.0] with
  | .ok m => do
    line "lm2_intercept" m.intercept
    line "lm2_coef1" m.coef[0]!
    line "lm2_coef2" m.coef[1]!
    line "lm2_r2" m.r2
  | .error e => IO.println s!"lm2 ERR {e}"
  tline "t1" («t.test» before)
  tline "t1mu" («t.test» before (mu := 5.5))
  tline "t1less" («t.test» before (alternative := .less))
  tline "t1greater" («t.test» before (alternative := .greater) (mu := 5.2))
  tline "welch" («t.test» before (some after))
  tline "welch_less" («t.test» before (some after) (alternative := .less))
  tline "welch_greater" («t.test» before (some after) (alternative := .greater) (mu := 0.5))
  tline "eqvar" («t.test» before (some after) (varEqual := true))
  tline "eqvar_conf90" («t.test» before (some after) (varEqual := true) (confLevel := 0.9))
  tline "paired" («t.test» before (some after) (paired := true))
  tline "paired_greater" («t.test» before (some after) (paired := true) (alternative := .greater))
