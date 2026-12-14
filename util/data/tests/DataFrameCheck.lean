import Data.DataFrame

/-! DataFrame 測試：`lake env lean --run util/data/tests/DataFrameCheck.lean`
（需先編譯 Data.DataFrame 至 util/data/Data/DataFrame.olean 並把 util/data/
加入 LEAN_PATH；重構後由 Data lib 正式接線。） -/

open Data

def check (name : String) (cond : Bool) : IO Bool := do
  IO.println s!"{if cond then "PASS" else "FAIL"} {name}"
  return cond

def approx (a b : Float) : Bool := if (a - b).abs < 1e-9 then true else false

def mustOk {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok v => return v
  | .error msg => throw (IO.userError msg)

def isError {α : Type} (e : Except String α) : Bool :=
  match e with
  | .error _ => true
  | .ok _ => false

def main : IO UInt32 := do
  let mut rs : Array Bool := #[]

  -- 1. CSV 解析與型別推斷（含缺值）
  let df1 ← mustOk (DataFrame.parseCSV
    "a,b,c,d\n1,2.5,true,hello\n2,,false,world\n")
  rs := rs.push (← check "csv shape" (df1.shape == (2, 4)))
  rs := rs.push (← check "csv dtypes" (df1.dtypes ==
    #[("a", "int64"), ("b", "float64"), ("c", "bool"), ("d", "object")]))
  rs := rs.push (← check "csv missing is none"
    ((df1.getFloatCol "b").map (·[1]!) == some none))
  rs := rs.push (← check "csv values"
    ((df1.getIntCol "a") == some #[some 1, some 2] &&
     (df1.getStringCol "d") == some #[some "hello", some "world"] &&
     (df1.getBoolCol "c") == some #[some true, some false]))

  -- 2. 引號欄位：逗號、跳脫引號、內嵌換行
  let df2 ← mustOk (DataFrame.parseCSV
    "name,note\n\"Smith, John\",\"said \"\"hi\"\"\nthere\"\n")
  rs := rs.push (← check "csv quoted comma"
    ((df2.getStringCol "name") == some #[some "Smith, John"]))
  rs := rs.push (← check "csv quoted quote+newline"
    ((df2.getStringCol "note") == some #[some "said \"hi\"\nthere"]))

  -- 3. CSV 往返（含缺值、需引號字串、float）
  let df3 ← mustOk (DataFrame.ofColumns #[
    ("x", .float #[some 5.1, none, some 3.14]),
    ("n", .int #[some 1, some (-2), none]),
    ("s", .string #[some "a,b", some "plain", none]),
    ("f", .bool #[some true, none, some false])])
  let df3' ← mustOk (DataFrame.parseCSV df3.toCSV)
  rs := rs.push (← check "csv round-trip" (df3' == df3))

  -- 4. ofColumns 驗證
  rs := rs.push (← check "ofColumns length mismatch errors" (isError
    (DataFrame.ofColumns #[("a", .int #[some 1]), ("b", .int #[some 1, some 2])])))
  rs := rs.push (← check "ofColumns duplicate name errors" (isError
    (DataFrame.ofColumns #[("a", .int #[some 1]), ("a", .int #[some 2])])))

  -- 5. select / drop / head / tail
  let df5 ← mustOk (DataFrame.parseCSV "a,b,c\n1,2,3\n4,5,6\n7,8,9\n")
  let sel ← mustOk (df5.select ["c", "a"])
  rs := rs.push (← check "select order" (sel.columns == #["c", "a"] && sel.nrows == 3))
  rs := rs.push (← check "select missing errors" (isError (df5.select ["zzz"])))
  let drp ← mustOk (df5.drop ["b"])
  rs := rs.push (← check "drop" (drp.columns == #["a", "c"]))
  rs := rs.push (← check "head/tail"
    ((df5.head 2).nrows == 2 && (df5.tail 1).nrows == 1 &&
     ((df5.tail 1).getIntCol "a") == some #[some 7]))

  -- 6. filter
  let fil := df5.filter fun r => (r.getInt "a").getD 0 > 3
  rs := rs.push (← check "filter" (fil.nrows == 2 &&
    (fil.getIntCol "a") == some #[some 4, some 7]))

  -- 7. sortBy：缺值最後、穩定排序
  let df7 ← mustOk (DataFrame.ofColumns #[
    ("k", .int #[some 2, some 1, some 2, some 1, none]),
    ("id", .int #[some 0, some 1, some 2, some 3, some 4])])
  let asc ← mustOk (df7.sortBy "k")
  rs := rs.push (← check "sortBy asc stable, none last"
    ((asc.getIntCol "id") == some #[some 1, some 3, some 0, some 2, some 4]))
  let desc ← mustOk (df7.sortBy "k" false)
  rs := rs.push (← check "sortBy desc, none last"
    ((desc.getIntCol "id") == some #[some 0, some 2, some 1, some 3, some 4]))
  rs := rs.push (← check "sortBy missing errors" (isError (df7.sortBy "zzz")))

  -- 8. groupBy 聚合（手算值）
  let df8 ← mustOk (DataFrame.ofColumns #[
    ("g", .string #[some "a", some "a", some "b", some "b", some "b", none]),
    ("x", .float #[some 1, some 3, some 10, some 20, none, some 99]),
    ("y", .int #[some 1, some 2, some 3, some 4, some 5, some 6])])
  let gb ← mustOk (df8.groupBy "g")
  let agg ← mustOk (gb.agg [("x", .mean), ("x", .count), ("y", .sum)])
  rs := rs.push (← check "groupBy columns"
    (agg.columns == #["g", "x_mean", "x_count", "y"]))
  rs := rs.push (← check "groupBy key order, none key dropped"
    ((agg.getStringCol "g") == some #[some "a", some "b"]))
  let means := (agg.getFloatCol "x_mean").getD #[]
  rs := rs.push (← check "groupBy mean skips none"
    (means.size == 2 && approx (means[0]!.getD 0) 2.0 &&
     approx (means[1]!.getD 0) 15.0))
  rs := rs.push (← check "groupBy count/sum"
    ((agg.getIntCol "x_count") == some #[some 2, some 2] &&
     (agg.getIntCol "y") == some #[some 3, some 12]))
  let gb2 ← mustOk (df8.groupBy "g")
  let agg2 ← mustOk (gb2.agg [("x", .std), ("x", .min), ("x", .max)])
  let stds := (agg2.getFloatCol "x_std").getD #[]
  rs := rs.push (← check "groupBy std ddof=1"
    (approx (stds[0]!.getD 0) (Float.sqrt 2) &&
     approx (stds[1]!.getD 0) (Float.sqrt 50)))
  rs := rs.push (← check "groupBy min/max"
    ((agg2.getFloatCol "x_min") == some #[some 1, some 10] &&
     (agg2.getFloatCol "x_max") == some #[some 3, some 20]))

  -- 9. join inner/left 與同名後綴
  let left ← mustOk (DataFrame.ofColumns #[
    ("id", .int #[some 1, some 2, some 3]),
    ("v", .string #[some "a", some "b", some "c"]),
    ("w", .int #[some 10, some 20, some 30])])
  let right ← mustOk (DataFrame.ofColumns #[
    ("id", .int #[some 2, some 3, some 4]),
    ("v", .string #[some "x", some "y", some "z"]),
    ("u", .int #[some 200, some 300, some 400])])
  let inner ← mustOk (left.join right "id")
  rs := rs.push (← check "join inner shape/columns"
    (inner.shape == (2, 5) &&
     inner.columns == #["id", "v_x", "w", "v_y", "u"]))
  rs := rs.push (← check "join inner values"
    ((inner.getStringCol "v_y") == some #[some "x", some "y"] &&
     (inner.getIntCol "u") == some #[some 200, some 300]))
  let leftJ ← mustOk (left.join right "id" .left)
  rs := rs.push (← check "join left unmatched none"
    (leftJ.nrows == 3 &&
     (leftJ.getStringCol "v_y") == some #[none, some "x", some "y"] &&
     (leftJ.getIntCol "u") == some #[none, some 200, some 300]))
  rs := rs.push (← check "join missing key errors" (isError (left.join right "zzz")))

  -- 10. describe 已知值：x = [1,2,3,4]
  let df10 ← mustOk (DataFrame.ofColumns #[
    ("x", .float #[some 1, some 2, some 3, some 4]),
    ("s", .string #[some "a", some "b", some "c", some "d"])])
  let desc10 := df10.describe
  rs := rs.push (← check "describe columns" (desc10.columns == #["stat", "x"]))
  let dx := (desc10.getFloatCol "x").getD #[]
  rs := rs.push (← check "describe values"
    (dx.size == 8 &&
     approx (dx[0]!.getD 0) 4 && approx (dx[1]!.getD 0) 2.5 &&
     approx (dx[2]!.getD 0) 1.2909944487358056 &&
     approx (dx[3]!.getD 0) 1 && approx (dx[4]!.getD 0) 1.75 &&
     approx (dx[5]!.getD 0) 2.5 && approx (dx[6]!.getD 0) 3.25 &&
     approx (dx[7]!.getD 0) 4))

  -- 11. dropNA / fillNA / fillNACol / naCounts
  let df11 ← mustOk (DataFrame.ofColumns #[
    ("x", .float #[some 1, none, some 3]),
    ("n", .int #[some 1, some 2, none]),
    ("s", .string #[some "a", none, some "c"])])
  rs := rs.push (← check "naCounts"
    (df11.naCounts == #[("x", 1), ("n", 1), ("s", 1)]))
  rs := rs.push (← check "dropNA" (df11.dropNA.nrows == 1))
  let filled := df11.fillNA 0
  rs := rs.push (← check "fillNA numeric, int promoted"
    ((filled.getFloatCol "x") == some #[some 1, some 0, some 3] &&
     (filled.getFloatCol "n") == some #[some 1, some 2, some 0] &&
     (filled.column "n").map Column.dtype == some "float64"))
  let filledS ← mustOk (df11.fillNACol "s" (.string (some "?")))
  rs := rs.push (← check "fillNACol"
    ((filledS.getStringCol "s") == some #[some "a", some "?", some "c"]))
  rs := rs.push (← check "fillNACol type mismatch errors"
    (isError (df11.fillNACol "s" (.int (some 0)))))

  -- 12. toMatrix / toFloatRows
  let df12 ← mustOk (DataFrame.ofColumns #[
    ("a", .float #[some 1, some 3]),
    ("b", .int #[some 2, some 4])])
  let mat ← mustOk df12.toMatrix
  rs := rs.push (← check "toMatrix"
    (mat.shape == #[2, 2] && mat.data == #[1, 2, 3, 4]))
  rs := rs.push (← check "toMatrix string errors" (isError df10.toMatrix))
  rs := rs.push (← check "toMatrix none errors" (isError df11.toMatrix))

  -- 13. 數字格式化/解析
  rs := rs.push (← check "fmtFloat"
    (fmtFloat 5.1 == "5.1" && fmtFloat 5.0 == "5" &&
     fmtFloat (-2.5) == "-2.5" && fmtFloat 0.0001 == "0.0001"))
  rs := rs.push (← check "fmtFloat scientific"
    (fmtFloat 0.0000123 == "1.23e-5"))
  rs := rs.push (← check "parseFloat?"
    (((parseFloat? "3.14").map fun v => approx v 3.14) == some true &&
     (parseFloat? "-2.5e3") == some (-2500) &&
     (parseFloat? ".5") == some 0.5 &&
     (parseFloat? "abc").isNone))
  rs := rs.push (← check "fmt/parse round-trip"
    (match parseFloat? (fmtFloat 3.4285714285714284) with
     | some v => approx v 3.4285714285714284
     | none => false))

  -- 14. pretty 顯示
  let pretty := df11.pretty
  rs := rs.push (← check "pretty shows <NA> and header"
    ((pretty.splitOn "<NA>").length > 1 && (pretty.splitOn "x").length > 1))

  -- 15. TSV
  let df15 ← mustOk (DataFrame.parseTSV "a\tb\n1\tx\n2\ty\n")
  rs := rs.push (← check "tsv" (df15.shape == (2, 2) &&
    (df15.getStringCol "b") == some #[some "x", some "y"]))

  -- 16. CSV 欄位數不一致報錯、空行跳過
  rs := rs.push (← check "csv ragged errors"
    (isError (DataFrame.parseCSV "a,b\n1\n")))
  let df16 ← mustOk (DataFrame.parseCSV "a,b\n1,2\n\n3,4\n")
  rs := rs.push (← check "csv blank line skipped" (df16.nrows == 2))

  let passed := (rs.filter id).size
  IO.println s!"{passed}/{rs.size} checks passed"
  return if passed == rs.size then 0 else 1
