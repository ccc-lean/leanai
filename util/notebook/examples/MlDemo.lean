import Notebook
import Cli
import ML
import Data.Datasets
import Data.Preprocess
import Data.Scaler

/-! # MlDemo：Notebook 驗收範例（roadmap7 #7）

互動式 ML 資料頁面：選資料集（iris / wine / blobs）、選模型
（kNN / 決策樹 / GaussianNB）、拉滑桿調 k、樹深、測試比例，
即時重算準確率、混淆矩陣、各類別 recall 與散佈圖。
不懂 Lean 的人打開瀏覽器就能玩。

執行（在 leanai 根目錄，Notebook lib 接線後）：
`lake exe notebookdemo --port 8501`，瀏覽器開 http://127.0.0.1:8501/
-/

open Notebook

/-- 依名稱載入資料集。 -/
def loadDataset (name : String) : Data.Datasets.Dataset :=
  match name with
  | "wine" => Data.Datasets.loadWine
  | "blobs" => Data.Datasets.makeBlobs 300 2 3 1.5 42
  | _ => Data.Datasets.loadIris

/-- 百分比格式（一位小數）。 -/
def pct (x : Float) : String :=
  let v := (x * 1000).round / 10
  s!"{Data.fmtSig v}%"

def app : Notebook.App := do
  title "leanai ML 遊樂場"
  markdown "選資料集與模型、拉滑桿調參數，右邊即時重算。全部用 Lean 寫成，零 JavaScript 框架。"
  -- 控制項放側欄
  let (dsName, modelName, k, depth, testRatio, standardize, seed) ← sidebar do
    header "設定"
    let ds ← selectbox "dataset" "資料集" #["iris", "wine", "blobs"]
    let mdl ← selectbox "model" "模型" #["kNN", "決策樹", "GaussianNB"]
    let kk ← sliderInt "k" "kNN 的 k" 1 25 5
    let dp ← sliderInt "depth" "決策樹最大深度" 1 10 5
    let tr ← slider "testRatio" "測試集比例" 0.1 0.5 0.25 0.05
    let std ← checkbox "standardize" "特徵標準化" true
    let sd ← numberInput "seed" "隨機種子" 42 1
    pure (ds, mdl, kk, dp, tr, std, sd)
  let ds := loadDataset dsName
  text ds.description
  -- 切分 + （可選）標準化 + 訓練 + 評估；錯誤就顯示在頁面上
  let result : Except String (Float × Array (Array Nat) × Array Nat × Array Nat ×
      Array (Array Float)) := do
    let (xTrain0, xTest0, yTrain, yTest) ←
      Data.trainTestSplit ds.X ds.y testRatio seed.round.toUInt64
    let (xTrain, xTest) ←
      if standardize then do
        let sc ← Data.StandardScaler.fit xTrain0
        let a ← sc.transform xTrain0
        let b ← sc.transform xTest0
        pure (a, b)
      else
        pure (xTrain0, xTest0)
    let yPred ← match modelName with
      | "決策樹" => do
        let m ← ML.DecisionTreeClassifier.fit
          { maxDepth := depth.toNat } xTrain yTrain
        m.predictAll xTest
      | "GaussianNB" => do
        let m ← ML.GaussianNB.fit {} xTrain yTrain
        m.predictAll xTest
      | _ => do
        let m ← ML.KNeighborsClassifier.fit { k := k.toNat } xTrain yTrain
        m.predictAll xTest
    let acc ← ML.accuracyScore yTest yPred
    let nClasses := ds.targetNames.size
    let cm ← ML.confusionMatrix yTest yPred (max nClasses 1)
    pure (acc, cm, yTest, yPred, xTest)
  match result with
  | .error e =>
    header "出錯了"
    code e
  | .ok (acc, cm, yTest, _yPred, xTest) =>
    let nClasses := cm.size
    let className : Nat → String := fun c =>
      if c < ds.targetNames.size then ds.targetNames[c]! else s!"class_{c}"
    columns #[
      metric "測試準確率" (pct acc),
      metric "測試樣本數" (toString yTest.size),
      metric "特徵數" (toString ds.featureNames.size)
    ]
    header "混淆矩陣（列 = 真實、欄 = 預測）"
    table (#[""] ++ (Array.range nClasses).map className)
      ((Array.range nClasses).map fun i =>
        #[className i] ++ cm[i]!.map toString)
    header "各類別表現"
    table #["類別", "precision", "recall", "F1"]
      ((Array.range nClasses).map fun c =>
        #[className c, pct (ML.precisionAt cm c),
          pct (ML.recallAt cm c), pct (ML.f1At cm c)])
    -- 散佈圖：測試集前兩個特徵，依真實類別上色
    if ds.featureNames.size ≥ 2 && xTest.size > 0 then
      header "測試集散佈圖（前兩個特徵）"
      let colors := #["#4C72B0", "#DD8452", "#55A868", "#C44E52", "#8172B3"]
      let xs0 := xTest.map (·[0]!)
      let ys0 := xTest.map (·[1]!)
      let mut p := RPlot.plot #[] #[] "p"
        (main := s!"{dsName} 測試集") (xlab := ds.featureNames[0]!)
        (ylab := ds.featureNames[1]!)
        (xlim := some (xs0.foldl min xs0[0]!, xs0.foldl max xs0[0]!))
        (ylim := some (ys0.foldl min ys0[0]!, ys0.foldl max ys0[0]!))
      for c in [0:nClasses] do
        let idx := (Array.range xTest.size).filter fun i => yTest[i]! == c
        p := RPlot.points p (idx.map fun i => xTest[i]![0]!)
          (idx.map fun i => xTest[i]![1]!) colors[c % colors.size]!
      chart p "顏色 = 真實類別（標準化開啟時為標準化後座標）"
    divider
    markdown "試試看：把 **k** 拉到 25、關掉標準化換到 `wine`、或把測試比例拉高，看準確率怎麼變。"

def spec : Cli.Command where
  name := "notebookdemo"
  help := "leanai ML 遊樂場（Streamlit 式資料應用）"
  version := some "1.9.0"
  options := [
    { name := "port", type := .int, default := some "8501",
      help := "伺服器埠號" }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let port := p.getInt "port" 8501
    if port < 0 then
      IO.eprintln "錯誤：--port 需為非負整數"
      return 2
    Notebook.serve port.toNat app
    return 0
