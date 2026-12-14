import Data.DataFrame
import RPlot

/-! DataFrame 驗收 demo（對齊 roadmap7_muse.md 項目 1）：
讀 iris CSV → groupBy 物種求四個特徵平均 → 印表 → rplot 長條圖。

在 leanai 根目錄執行：
`lake env lean --run util/data/examples/DataFrameDemo.lean`
（需 data/ 在 LEAN_PATH 上；重構後由 Data lib 正式接線。） -/

open Data

def mustOk {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok v => return v
  | .error msg => throw (IO.userError msg)

def main : IO Unit := do
  let iris ← DataFrame.readCSV "util/data/examples/iris.csv"
  IO.println s!"iris: {iris.nrows} rows x {iris.ncols} columns"
  IO.println (iris.head 5).pretty
  IO.println ""
  let gb ← mustOk (iris.groupBy "species")
  let means ← mustOk (gb.agg [
    ("sepal_length", .mean), ("sepal_width", .mean),
    ("petal_length", .mean), ("petal_width", .mean)])
  IO.println "groupBy species, mean:"
  IO.println means.pretty
  IO.println ""
  IO.println "describe:"
  IO.println iris.describe.pretty
  -- rplot 長條圖：各物種花瓣長平均
  let heights := ((means.getFloatCol "petal_length").getD #[]).filterMap id
  let names := ((means.getStringCol "species").getD #[]).filterMap id
  let p := RPlot.barplot heights names "Iris petal length by species"
    "species" "petal_length (cm)"
  RPlot.savePlot p "util/data/examples/iris_means.svg"
  IO.println ""
  IO.println "saved util/data/examples/iris_means.svg"
