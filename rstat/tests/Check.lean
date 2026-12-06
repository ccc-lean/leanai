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
  -- 敘述統計補完（rank/skewness/kurtosis/IQR/mad/covMatrix/corMatrix）
  let xr : Array Float := #[1.0, 2.0, 2.0, 4.0, 5.0, 5.0, 5.0, 8.0]
  let rk := rank xr
  results := results.push (← check "rank（并列平均）"
    (rk.size == 8 && closeTo rk[0]! 1 && closeTo rk[1]! 2.5 && closeTo rk[4]! 6 && closeTo rk[7]! 8))
  line "skewness_x" (skewness xr)
  line "kurtosis_x" (kurtosis xr)
  line "iqr_x" (IQR xr)
  line "mad_x" (mad xr)
  let tbl := table xr
  results := results.push (← check "table 次數表"
    (tbl.size == 5 && tbl[0]!.1 == 1.0 && tbl[0]!.2 == 1 && tbl[3]!.1 == 5.0 && tbl[3]!.2 == 3))
  let Xm : Array (Array Float) := (Array.range before.size).map fun i => #[before[i]!, after[i]!]
  let cm2 ← run (covMatrix Xm)
  results := results.push (← check "covMatrix 對角 = var、非對角 = cov"
    (closeTo cm2[0]![0]! (var before) && closeTo cm2[1]![1]! (var after) &&
     closeTo cm2[0]![1]! (cov before after)))
  line "covmat_00" cm2[0]![0]!
  line "covmat_01" cm2[0]![1]!
  line "covmat_11" cm2[1]![1]!
  let rm2 ← run (corMatrix Xm)
  line "cormat_01" rm2[0]![1]!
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
