# 第 2 章：DataFrame — 型別化表格（對應 pandas）

> **對應 Python 套件**：pandas
> **前置**：[01-tensor.md](01-tensor.md)（`Except` 與 `must` 的用法）
> **原始碼**：`util/data/Data/DataFrame.lean`，模組名 `Data.DataFrame`（`import Data` 一次全拿）

## 學完能做什麼

- 讀 CSV，自動推斷每欄型別，看前幾列與統計摘要
- 選欄、篩列、排序
- `groupBy` 分組聚合（例如各物種的平均），`join` 合併兩張表
- 處理缺值（找、刪、填），最後把數值欄位轉成上一章的 `NDArray`

## 核心概念

### 直覺：表格 = 一排有名字、有型別的欄位

pandas 的 DataFrame 是一排 Series；leanai 的 `Data.DataFrame`
是一排 `(欄位名, Column)`，而 `Column` 只有四種：
`.float`、`.int`、`.string`、`.bool`，每欄一個型別、不混裝。
這帶來兩個刻意的設計差異：

1. **缺值是 `Option` 的 `none`，不是 NaN**。所以整數欄位可以有缺值，
   不必像 pandas 那樣整欄升級成浮點。顯示為 `<NA>`，寫回 CSV 是空欄位。
2. **會失敗的操作回傳 `Except String`**（欄位不存在、型別不合），
   不丟例外。`readCSV` 是 IO 版本，失敗時拋 IO 例外。

讀 CSV 時型別自動推斷：整數→`int64`、小數→`float64`、
`true/false`→`bool`、其餘→`object`（字串）。引號欄位
（內含逗號、換行、`""` 跳脫）都支援。

### 篩選：給它一個「這一列要不要」的函數

`df.filter fun r => ...` 裡的 `r` 是列的檢視，
用 `r.getFloat "欄位名"`、`r.getInt`、`r.getString`、`r.getBool`
取值（回傳 `Option`，缺值或欄位不存在是 `none`，
常用 `.getD 預設值` 接住）。

### groupBy：先分組，再對每組算一個數

`df.groupBy "species"` 得到分組檢視，再 `.agg [("petal_length", .mean), ...]`
指定每欄要算什麼（`.sum`、`.mean`、`.count`、`.min`、`.max`、`.std`）。
結果第一欄是 key（保持首次出現順序，key 缺值的列被丟棄，同 pandas
預設），聚合跳過缺值；同一欄在規格裡只出現一次時結果欄名不變，
出現多次時加後綴（如 `x_mean`、`x_count`）。

### join：依 key 把兩張表拼起來

`left.join right "id"` 是 inner join（只留兩邊都有的 id），
`left.join right "id" .left` 是 left join（左邊全留，配不到的填 `<NA>`）。
同名非 key 欄位自動加 `_x`／`_y` 後綴。注意：缺值 key 永不配對
（同 SQL；pandas 的 merge 會配對 NaN，這裡不同）。

### toMatrix：表格通往模型的橋

模型（第 4 章）吃的是數字矩陣。先 `select` 出數值欄位，
再 `toMatrix` 轉成 `Tensor.NDArray Float`（shape = 列數 × 欄位數）。
有字串欄位或缺值時會報錯，提醒你先 `dropNA`／`fillNA`。

## 完整可跑範例

用 leanai 內附的鳶尾花資料 `util/data/examples/iris.csv`
（150 筆：4 個量測值 + 物種）。存成 `tut02.lean`，
在 leanai 根目錄執行 `lake env lean --run tut02.lean`
（路徑是相對於根目錄的）：

```lean
import Data

open Data

def must {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok v => pure v
  | .error msg => throw (IO.userError msg)

def main : IO Unit := do
  -- 讀 CSV（路徑相對於 leanai 根目錄；型別自動推斷）
  let iris ← DataFrame.readCSV "util/data/examples/iris.csv"
  IO.println s!"iris: {iris.nrows} rows x {iris.ncols} columns"
  IO.println s!"columns = {iris.columns}"
  IO.println s!"dtypes = {iris.dtypes}"
  IO.println (iris.head 3).pretty

  -- select / filter / sort
  let petal ← must (iris.select ["petal_length", "species"])
  IO.println s!"select 後 shape = {petal.shape}"
  let big := iris.filter fun r => (r.getFloat "petal_length").getD 0 > 5.0
  IO.println s!"petal_length > 5 的列數 = {big.nrows}"
  let sorted ← must (iris.sortBy "petal_length" false)
  IO.println "petal_length 由大到小，前 2 列："
  IO.println (sorted.head 2).pretty

  -- groupBy + agg：各物種四個特徵的平均
  let gb ← must (iris.groupBy "species")
  let means ← must (gb.agg [
    ("sepal_length", .mean), ("sepal_width", .mean),
    ("petal_length", .mean), ("petal_width", .mean)])
  IO.println "groupBy species, mean:"
  IO.println means.pretty

  -- describe：數值欄位的統計摘要
  IO.println "describe:"
  IO.println iris.describe.pretty

  -- join：兩張小表依 id 合併
  let left ← must (DataFrame.ofColumns #[
    ("id", .int #[some 1, some 2, some 3]),
    ("name", .string #[some "甲", some "乙", some "丙"])])
  let right ← must (DataFrame.ofColumns #[
    ("id", .int #[some 2, some 3, some 4]),
    ("score", .int #[some 90, some 80, some 70])])
  let inner ← must (left.join right "id")
  IO.println "inner join:"
  IO.println inner.pretty
  let leftJ ← must (left.join right "id" .left)
  IO.println "left join（未配對填 <NA>）:"
  IO.println leftJ.pretty

  -- 缺值：none 是缺值，顯示 <NA>
  let df ← must (DataFrame.parseCSV "x,y\n1,10\n,20\n3,\n")
  IO.println "含缺值的表："
  IO.println df.pretty
  IO.println s!"naCounts = {df.naCounts}"
  IO.println s!"dropNA 後列數 = {df.dropNA.nrows}"
  IO.println "fillNA 0 後："
  IO.println (df.fillNA 0).pretty

  -- toMatrix：數值欄位轉 NDArray（餵給 ML 前的橋樑）
  let feats ← must (iris.select
    ["sepal_length", "sepal_width", "petal_length", "petal_width"])
  let mat ← must feats.toMatrix
  IO.println s!"toMatrix shape = {mat.shape}"
```

預期輸出：

```text
iris: 150 rows x 5 columns
columns = #[sepal_length, sepal_width, petal_length, petal_width, species]
dtypes = #[(sepal_length, float64), (sepal_width, float64), (petal_length, float64), (petal_width, float64), (species, object)]
   sepal_length  sepal_width  petal_length  petal_width  species
0           5.1          3.5           1.4          0.2  setosa 
1           4.9            3           1.4          0.2  setosa 
2           4.7          3.2           1.3          0.2  setosa 
select 後 shape = (150, 2)
petal_length > 5 的列數 = 42
petal_length 由大到小，前 2 列：
   sepal_length  sepal_width  petal_length  petal_width  species  
0           7.7          2.6           6.9          2.3  virginica
1           7.7          3.8           6.7          2.2  virginica
groupBy species, mean:
   species     sepal_length  sepal_width  petal_length  petal_width
0  setosa             5.006        3.428         1.462        0.246
1  versicolor         5.936         2.77          4.26        1.326
2  virginica          6.588         2.974         5.552        2.026
describe:
   stat   sepal_length  sepal_width  petal_length  petal_width
0  count           150          150          150          150
1  mean        5.84333      3.05733         3.758      1.19933
2  std        0.828066     0.435866        1.7653     0.762238
3  min             4.3            2             1          0.1
4  25%             5.1          2.8           1.6          0.3
5  50%             5.8            3          4.35          1.3
6  75%             6.4            3.3           5.1          1.8
7  max             7.9          4.4          6.9          2.5
inner join:
   id  name  score
0   2  乙        90
1   3  丙        80
left join（未配對填 <NA>）:
   id  name  score
0   1  甲      <NA>
1   2  乙        90
2   3  丙        80
含缺值的表：
      x     y
0     1    10
1  <NA>    20
2     3  <NA>
naCounts = #[(x, 1), (y, 1)]
dropNA 後列數 = 1
fillNA 0 後：
   x   y
0  1  10
1  0  20
2  3   0
toMatrix shape = #[150, 4]
```

### 解說

- groupBy 的結果一眼看出物種差異：setosa 花瓣明顯較小
  （petal_length 平均 1.462），virginica 最大（5.552）——
  這正是第 4 章分類器好學的原因。
- `describe` 只摘要數值欄位，列是 count/mean/std/min/25%/50%/75%/max，
  std 用樣本標準差（ddof=1），同 pandas 預設。
- `sortBy "petal_length" false` 的 `false` 是降冪（預設升冪）；
  缺值永遠排最後，排序是穩定的。
- `parseCSV` 從字串解析（`readCSV` 從檔案），練習時很好用；
  `parseTSV`／`readTSV` 是 Tab 分隔版。
- `fillNA 0` 填所有數值欄位；只填一欄用
  `fillNACol "欄位" (.string (some "未知"))` 這類帶型別的 `Cell` 值。

## 常用 API 表

| 用途 | leanai | pandas 對照 |
|---|---|---|
| 讀 CSV／TSV | `DataFrame.readCSV "path"`（IO）、`DataFrame.parseCSV s`（Except） | `pd.read_csv` |
| 自己建表 | `DataFrame.ofColumns #[("x", .float #[some 1.0, none])]`（Except） | `pd.DataFrame({...})` |
| 大小／欄名／型別 | `df.shape`、`df.nrows`、`df.ncols`、`df.columns`、`df.dtypes` | 同名屬性 |
| 看頭尾 | `df.head 5`、`df.tail 5`，印表用 `.pretty` | `df.head()` |
| 選欄／刪欄 | `df.select ["a","b"]`、`df.drop ["b"]`（Except） | `df[["a","b"]]`、`df.drop` |
| 篩列 | `df.filter fun r => (r.getFloat "x").getD 0 > 5` | `df[df.x > 5]` |
| 排序 | `df.sortBy "x"`、`df.sortBy "x" false`（降冪，Except） | `df.sort_values` |
| 取整欄 | `df.getFloatCol "x"`（`Option (Array (Option Float))`；另有 Int/String/Bool 版） | `df["x"]` |
| 分組聚合 | `(← must (df.groupBy "g")).agg [("x", .mean), ("x", .count)]` | `df.groupby("g").agg(...)` |
| 合併 | `df.join other "id"`、`df.join other "id" .left`（Except） | `pd.merge` |
| 統計摘要 | `df.describe` | `df.describe()` |
| 缺值 | `df.naCounts`、`df.dropNA`、`df.fillNA 0`、`df.fillNACol name cell` | `df.isna().sum()`、`dropna`、`fillna` |
| 轉矩陣 | `df.toMatrix`（Except）、`df.toFloatRows` | `df.to_numpy()` |
| 寫 CSV | `df.toCSV`、`df.writeCSV "path"`（IO） | `df.to_csv` |

## 練習題

1. **只看 setosa**：篩出 `species` 為 `"setosa"` 的列，印 `describe`，
   和全體 describe 比較 petal_length 的 mean。
   *提示*：`r.getString "species"` 回傳 `Option String`，和 `some "setosa"` 比較。
2. **每組筆數與最大值**：對 iris 做 `groupBy "species"`，
   聚合 `[("petal_length", .count), ("petal_length", .max)]`，
   觀察結果欄位名變成什麼。
   *提示*：同一欄出現兩次，欄名會加 `_count`／`_max` 後綴。
3. **缺值與 toMatrix**：把範例含缺值的表直接 `toMatrix`，
   看錯誤訊息；再 `fillNA` 後重試。
   *提示*：`must` 會把 `.error` 訊息拋出來，先用 `match` 印訊息而不中止。

## 下一步

表格整理好之後，常要問「差異是真的嗎？」——統計檢定與繪圖：
[03-rstat-rplot.md](03-rstat-rplot.md)。上一章：[01-tensor.md](01-tensor.md)。
