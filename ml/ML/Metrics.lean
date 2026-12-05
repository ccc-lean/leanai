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

end ML
