import RStat.Special
import RStat.Descriptive
import RStat.Format

namespace RStat

/-- 對立假設方向，對應 R 的 `alternative = "two.sided" / "less" / "greater"`。 -/
inductive Alt where
  | twoSided
  | less
  | greater
  deriving Repr, BEq, Inhabited

/-- 假設檢定結果，對應 R 的 `htest` 物件。 -/
structure HTest where
  method : String
  dataName : String
  statName : String      -- 統計量的名稱（t、X-squared、F、D…）
  statistic : Float
  parameter : Float
  pValue : Float
  confInt : Float × Float
  confLevel : Float
  estimate : List (String × Float)
  nullName : String      -- 空字串時不印 alternative 行（卡方／KS 等檢定）
  nullValue : Float
  alternative : Alt
  stdErr : Float
  deriving Repr

/-- 以 t 統計量計算 p 值與信賴區間（與 R 的 `t.test.default` 相同的公式）。 -/
def tPvalCI (t df se mu conf : Float) (alt : Alt) : Float × (Float × Float) :=
  match alt with
  | .twoSided =>
    let p := 2 * pt (-Float.abs t) df
    let q := qt (1 - (1 - conf) / 2) df
    (p, (mu + (t - q) * se, mu + (t + q) * se))
  | .less =>
    let q := qt conf df
    (pt t df, (-inf, mu + (t + q) * se))
  | .greater =>
    let q := qt conf df
    (pt (-t) df, (mu + (t - q) * se, inf))

/-- 對立假設的文字描述，例如 "true mean is not equal to 0"。 -/
def altLine (h : HTest) : String :=
  let rel := match h.alternative with
    | .twoSided => "is not equal to"
    | .less => "is less than"
    | .greater => "is greater than"
  "true " ++ h.nullName ++ " " ++ rel ++ " " ++ fmtNum h.nullValue 6

def padLeft (s : String) (w : Nat) : String :=
  String.join (List.replicate (w - s.length) " ") ++ s

/-- 以與 R 相近的版面輸出 htest 結果。卡方／KS 等檢定以空的 `nullName`
    略過 alternative 行、空的 `estimate` 略過估計值區塊。 -/
def HTest.format (h : HTest) : String :=
  let (lo, hi) := h.confInt
  let cols := h.estimate.map fun (nm, v) =>
    let vs := fmtSig v 4
    let w := if nm.length > vs.length then nm.length else vs.length
    (padLeft nm w, padLeft vs w)
  let head : Array String := #[
    "",
    "\t" ++ h.method,
    "",
    "data:  " ++ h.dataName,
    h.statName ++ " = " ++ fmtNum h.statistic 4 ++ ", df = " ++ fmtNum h.parameter 4
      ++ ", p-value = " ++ fmtPval h.pValue]
  let altPart : Array String :=
    if h.nullName == "" then #[] else #["alternative hypothesis: " ++ altLine h]
  let ciPart : Array String :=
    if h.confInt.1 == 0 && h.confInt.2 == 0 then #[]
    else #[fmtNum (h.confLevel * 100) 4 ++ " percent confidence interval:",
      " " ++ fmtSig lo 4 ++ " " ++ fmtSig hi 4]
  let estPart : Array String :=
    if h.estimate.isEmpty then #[]
    else #["sample estimates:",
      String.intercalate " " (cols.map (·.1)),
      String.intercalate " " (cols.map (·.2))]
  String.intercalate "\n" ((head ++ altPart ++ ciPart ++ estPart ++ #[""]).toList)

instance : ToString HTest := ⟨HTest.format⟩

/-- 單樣本（或成對差值）的 t 檢定核心。 -/
def oneSampleTest (x : Array Float) (mu conf : Float) (alt : Alt)
    (method dataName estName nullName : String) : Except String HTest := do
  let n := x.size
  if n < 2 then throw "not enough 'x' observations"
  let m := mean x
  let se := Float.sqrt (var x / n.toFloat)
  let df := n.toFloat - 1
  let t := (m - mu) / se
  let (p, ci) := tPvalCI t df se mu conf alt
  pure { method := method, dataName := dataName, statistic := t, parameter := df,
         pValue := p, confInt := ci, confLevel := conf, estimate := [(estName, m)],
         statName := "t", nullName := nullName, nullValue := mu, alternative := alt, stdErr := se }

/-- 雙樣本 t 檢定：`varEqual = false` 時為 Welch 檢定。 -/
def twoSampleTest (x y : Array Float) (mu conf : Float) (alt : Alt) (varEqual : Bool) :
    Except String HTest := do
  if x.size < 2 then throw "not enough 'x' observations"
  if y.size < 2 then throw "not enough 'y' observations"
  let nx := x.size.toFloat
  let ny := y.size.toFloat
  let mx := mean x
  let my := mean y
  let vx := var x
  let vy := var y
  let (df, se, method) :=
    if varEqual then
      let df := nx + ny - 2
      let v := ((nx - 1) * vx + (ny - 1) * vy) / df
      (df, Float.sqrt (v * (1 / nx + 1 / ny)), "Two Sample t-test")
    else
      let sx := vx / nx
      let sy := vy / ny
      let se := Float.sqrt (sx + sy)
      let df := Float.pow se 4 / (sx * sx / (nx - 1) + sy * sy / (ny - 1))
      (df, se, "Welch Two Sample t-test")
  let t := (mx - my - mu) / se
  let (p, ci) := tPvalCI t df se mu conf alt
  pure { method := method, dataName := "x and y", statistic := t, parameter := df,
         pValue := p, confInt := ci, confLevel := conf,
         estimate := [("mean of x", mx), ("mean of y", my)],
         statName := "t", nullName := "difference in means", nullValue := mu, alternative := alt, stdErr := se }

/-- 成對 t 檢定：對差值 x - y 做單樣本檢定。 -/
def pairedTest (x y : Array Float) (mu conf : Float) (alt : Alt) : Except String HTest := do
  if x.size != y.size then throw "'x' and 'y' must have the same length"
  let d := (Array.range x.size).map fun i => x[i]! - y[i]!
  oneSampleTest d mu conf alt "Paired t-test" "x and y" "mean difference" "mean difference"

/-- R 的 `t.test`。`y` 為 `none` 時做單樣本檢定，否則做雙樣本或成對檢定。
    用法範例：`«t.test» x`、`«t.test» x (y := some y)`、`«t.test» x (some y) (paired := true)`。 -/
def «t.test» (x : Array Float) (y : Option (Array Float) := none)
    (alternative : Alt := .twoSided) (mu : Float := 0) (paired : Bool := false)
    (varEqual : Bool := false) (confLevel : Float := 0.95) : Except String HTest :=
  match y with
  | none =>
    oneSampleTest x mu confLevel alternative "One Sample t-test" "x" "mean of x" "mean"
  | some yv =>
    if paired then pairedTest x yv mu confLevel alternative
    else twoSampleTest x yv mu confLevel alternative varEqual

end RStat
