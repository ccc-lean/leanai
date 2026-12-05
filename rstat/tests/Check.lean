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
