import RStat

namespace ML

/-- 回傳陣列中最大值的最小索引（平手取較小索引）。 -/
def argmax (v : Array Nat) : Nat := Id.run do
  if v.size == 0 then return 0
  let mut best := 0
  for i in [1:v.size] do
    if v[i]! > v[best]! then best := i
  return best

/-- 分類準確率，等同 sklearn 的 `accuracy_score`。 -/
def accuracyScore (yTrue yPred : Array Nat) : Except String Float := do
  unless yTrue.size == yPred.size do
    throw s!"accuracyScore: 長度不符（{yTrue.size} 與 {yPred.size}）"
  if yTrue.size == 0 then return 0
  let correct := (yTrue.zip yPred).foldl (fun acc p => if p.1 == p.2 then acc + 1 else acc) 0
  return correct.toFloat / yTrue.size.toFloat

/-- 均方誤差，等同 sklearn 的 `mean_squared_error`。 -/
def meanSquaredError (yTrue yPred : Array Float) : Except String Float := do
  unless yTrue.size == yPred.size do
    throw s!"meanSquaredError: 長度不符（{yTrue.size} 與 {yPred.size}）"
  if yTrue.size == 0 then return 0
  let ss := (yTrue.zip yPred).foldl
    (fun acc p => acc + (p.1 - p.2) * (p.1 - p.2)) 0
  return ss / yTrue.size.toFloat

/-- 平均絕對誤差，等同 sklearn 的 `mean_absolute_error`。 -/
def meanAbsoluteError (yTrue yPred : Array Float) : Except String Float := do
  unless yTrue.size == yPred.size do
    throw s!"meanAbsoluteError: 長度不符（{yTrue.size} 與 {yPred.size}）"
  if yTrue.size == 0 then return 0
  let sae := (yTrue.zip yPred).foldl
    (fun acc p => acc + Float.abs (p.1 - p.2)) 0
  return sae / yTrue.size.toFloat

/-- 決定係數，等同 sklearn 的 `r2_score`。 -/
def r2Score (yTrue yPred : Array Float) : Except String Float := do
  unless yTrue.size == yPred.size do
    throw s!"r2Score: 長度不符（{yTrue.size} 與 {yPred.size}）"
  if yTrue.size == 0 then return 0
  let mean := yTrue.foldl (· + ·) 0 / yTrue.size.toFloat
  let ssRes := (yTrue.zip yPred).foldl
    (fun acc p => acc + (p.1 - p.2) * (p.1 - p.2)) 0
  let ssTot := yTrue.foldl (fun acc v => acc + (v - mean) * (v - mean)) 0
  if ssTot == 0 then return 0
  return 1 - ssRes / ssTot

/-- 混淆矩陣：第 `i` 列第 `j` 行為真實類別 `i` 被預測成 `j` 的次數，等同 sklearn 的 `confusion_matrix`。 -/
def confusionMatrix (yTrue yPred : Array Nat) (nClasses : Nat) :
    Except String (Array (Array Nat)) := do
  unless yTrue.size == yPred.size do
    throw s!"confusionMatrix: 長度不符（{yTrue.size} 與 {yPred.size}）"
  let mut m : Array (Array Nat) := Array.replicate nClasses (Array.replicate nClasses 0)
  for (t, pr) in yTrue.zip yPred do
    unless t < nClasses && pr < nClasses do
      throw s!"confusionMatrix: 類別標籤超出範圍 0..{nClasses - 1}"
    m := m.set! t (m[t]!.set! pr (m[t]![pr]! + 1))
  return m

/-- 單一類別的精確率（precision）。 -/
def precisionAt (cm : Array (Array Nat)) (c : Nat) : Float :=
  let tp := cm[c]![c]!
  let fp := (cm.zip (Array.range cm.size)).foldl (fun acc q =>
    let (row, r) := q
    if r == c then acc else acc + row[c]!) 0
  if tp + fp == 0 then 0 else tp.toFloat / (tp + fp).toFloat

/-- 單一類別的召回率（recall）。 -/
def recallAt (cm : Array (Array Nat)) (c : Nat) : Float :=
  let tp := cm[c]![c]!
  let fn := (cm[c]!.zip (Array.range cm.size)).foldl (fun acc q =>
    let (v, j) := q
    if j == c then acc else acc + v) 0
  if tp + fn == 0 then 0 else tp.toFloat / (tp + fn).toFloat

/-- 單一類別的 F1 分數。 -/
def f1At (cm : Array (Array Nat)) (c : Nat) : Float :=
  let p := precisionAt cm c
  let r := recallAt cm c
  if p + r == 0 then 0 else 2 * p * r / (p + r)

/-- 所有類別的巨觀平均 F1，等同 sklearn 的 `f1_score(average="macro")`。 -/
def macroF1 (cm : Array (Array Nat)) : Float :=
  if cm.size == 0 then 0
  else (Array.range cm.size).foldl (fun acc c => acc + f1At cm c) 0 / cm.size.toFloat

/-- 每類 precision/recall/F1 的文字報表，等同 sklearn 的 `classification_report`
（報表只列出有出現的類別，末尾附上準確率與 macro 平均）。 -/
def classificationReport (yTrue yPred : Array Nat) : Except String String := do
  unless yTrue.size == yPred.size do
    throw s!"classificationReport: 長度不符（{yTrue.size} 與 {yPred.size}）"
  if yTrue.size == 0 then throw "classificationReport: 沒有資料"
  -- 類別 = 真實與預測中出現過的標籤（排序去重）
  let maxLab := (yTrue.foldl max 0).max (yPred.foldl max 0)
  let cm ← confusionMatrix yTrue yPred (maxLab + 1)
  let labels := (Array.range (maxLab + 1)).filter
    (fun c => yTrue.contains c || yPred.contains c)
  -- 欄寬：標籤 10、各指標 10（兩位小數）、support 8
  let col (s : String) (w : Nat) := RStat.padLeft s w
  let f2 (x : Float) := RStat.padLeft (RStat.fmtFixed x 2) 10
  let mut out := ""
  out := out ++ col "" 10 ++ col "precision" 10 ++ col "recall" 10 ++
    col "f1-score" 10 ++ col "support" 8 ++ "\n\n"
  for c in labels do
    let support := cm[c]!.foldl (· + ·) 0
    out := out ++ col (toString c) 10 ++ f2 (precisionAt cm c) ++ f2 (recallAt cm c) ++
      f2 (f1At cm c) ++ col (toString support) 8 ++ "\n"
  let acc := (yTrue.zip yPred).foldl
    (fun acc p => if p.1 == p.2 then acc + 1 else acc) 0
  let n := yTrue.size.toFloat
  let macroP := labels.foldl (fun acc c => acc + precisionAt cm c) 0 / labels.size.toFloat
  let macroR := labels.foldl (fun acc c => acc + recallAt cm c) 0 / labels.size.toFloat
  out := out ++ "\n" ++ col "accuracy" 10 ++ col "" 10 ++ col "" 10 ++ col "" 10 ++
    col (toString acc) 8 ++ "\n"
  out := out ++ col "macro avg" 10 ++ f2 macroP ++ f2 macroR ++
    f2 (macroF1On cm labels) ++ col (toString yTrue.size) 8 ++ "\n"
  return out
where
  /-- 指定類別集合的 macro F1（報表只對出現過的類別平均）。 -/
  macroF1On (cm : Array (Array Nat)) (labels : Array Nat) : Float :=
    if labels.size == 0 then 0
    else labels.foldl (fun acc c => acc + f1At cm c) 0 / labels.size.toFloat

end ML
