# 第 17 章：Excel 與 PDF（`util/office/`）

> **對應 Python 套件**：openpyxl（.xlsx 讀寫）+ reportlab（PDF 產生）。
> `Office.Xlsx` 讀寫 Excel 活頁簿並與 `Data.DataFrame` 互轉；
> `Office.Pdf` 從零產生 PDF：文字、表格、長條圖/折線圖、JPEG 嵌入。
> 兩者都是純 Lean 實作（ZIP/DEFLATE、XML、PDF 物件都自己組），
> 零外部相依。
>
> **學完能做什麼**：把 DataFrame 寫成別人能用 Excel 開的 .xlsx、
> 讀回 openpyxl 寫的檔案、產生一份含表格與圖表的 PDF 報告。

> **建置**：`util/office/` 已接進 `lakefile.lean`（`lean_lib Office`），
> 在 leanai 根目錄 `lake build Office` 後即可 `import Office`。
> 注意 `import Leanai` 目前**不含** Office，要另外 `import Office`。
> 測試在 `util/office/tests/OfficeCheck.lean`（32 項），範例在
> `util/office/examples/OfficeDemo.lean`（產物 `iris.xlsx`、`report.pdf`
> 已附在範例目錄）：
>
> ```bash
> lake build Office
> lake env lean --run util/office/tests/OfficeCheck.lean
> lake env lean --run util/office/examples/OfficeDemo.lean
> ```

## 核心概念：兩種檔案、兩種心智模型

直覺：.xlsx 本質上是**一包 XML 的 ZIP**（OOXML），PDF 是
**一串物件 + 交叉參照表**。leanai 不依賴外部函式庫，
直接組裝這兩種格式：

- **Xlsx 寫入**：字串用 inlineStr（不需 sharedStrings 表），
  條目以 DEFLATE 壓縮（壓不小時退回 STORED）。
  **讀取**支援 openpyxl 的 sharedStrings（含 rich text 多段
  `<t>` 串接）、inlineStr、公式快取值、布林、錯誤值。
- **數字精確往返**：寫入用「最短可往返」十進位表示，
  `0.30000000000000004` 這種長小數讀回來逐位元相同。
- **Pdf 座標**：左上原點、y 向下（同螢幕座標），單位 point
  （1/72 英吋），文字的 y 是 baseline。繪圖是鏈式 API：
  每個 `Page.text/line/rect` 回傳新的一頁，用 `|>.` 串起來。
- **誠實限制先講**：**PDF 不支援中文**（內建 Helvetica /
  WinAnsi 編碼，中日韓字元會被替換成 `?`；嵌入字型子集化
  未實作）。Excel 則完整支援中文。報告要印中文，
  目前請用 xlsx，或 PDF 只放英文標籤。

## 17.1 手工建活頁簿

儲存格是 `Xlsx.Cell`：`.empty`、`.string s`、`.number x`
（`Float`）、`.bool b`。工作表 `Sheet` 有名稱、列優先的
儲存格陣列、欄寬、表頭是否粗體：

```lean
import Office
open Office

def main : IO Unit := do
  let wb : Xlsx.Workbook := { sheets := #[
    { name := "成績", headerBold := true, colWidths := #[12, 10, 10],
      rows := #[#[.string "姓名", .string "國文", .string "數學"],
                #[.string "小明", .number 90, .number 85.5],
                #[.string "小華", .number 78, .bool true]] } ] }
  Xlsx.writeFile "grades.xlsx" wb
  let back ← Xlsx.readFile "grades.xlsx"
  IO.println s!"sheets={back.sheets.size} name={back.sheets[0]!.name} rows={back.sheets[0]!.rows.size}"
  IO.println s!"A2={repr back.sheets[0]!.rows[1]![0]!} B2={repr back.sheets[0]!.rows[1]![1]!}"
```

預期輸出（實際執行結果）：

```
sheets=1 name=成績 rows=3
A2=Office.Xlsx.Cell.string "小明" B2=Office.Xlsx.Cell.number 90.000000
```

列可以不等長，缺的視為空。工作表名寫入時會清掉 Excel
禁用字元 `[]:*?/\` 並截斷至 31 字元。純函數版是
`Xlsx.writeBytes : Workbook → ByteArray` 與
`Xlsx.readBytes : ByteArray → Except String Workbook`，
適合不落地檔案的場景。

## 17.2 DataFrame 互轉

實務上最常用的是跟[第 2 章](02-dataframe.md)的 DataFrame 互轉：
`sheetOfDataFrame` 自動加粗體表頭與欄寬，`dataFrameOfSheet`
做型別推斷（bool → int → float → string，缺值為 `none`，
重複欄名自動加後綴）：

```lean
import Office
import Data.DataFrame
open Office

def main : IO Unit := do
  let df ← Data.DataFrame.readCSV "util/data/examples/iris.csv"
  Xlsx.writeDataFrame "iris.xlsx" df "iris"      -- 路徑、df、工作表名
  let df2 ← Xlsx.readDataFrame "iris.xlsx"       -- 預設讀第 0 張表
  IO.println s!"iris roundtrip: {df.nrows}x{df.ncols} -> {df2.nrows}x{df2.ncols} cols={df2.columns}"
```

預期輸出（實際執行結果）：

```
iris roundtrip: 150x5 -> 150x5 cols=#[sepal_length, sepal_width, petal_length, petal_width, species]
```

多張表就自己組 `Workbook`（每張表一個 `sheetOfDataFrame`），
範例 `OfficeDemo.lean` 就是把 iris 原始資料與 groupBy 物種
平均放成兩張表。注意 int 欄位經 `Float` 寫入，
超過 2^53 的整數會失去精度；Excel 日期讀回來是數字
（日期 = 數字 + 樣式，樣式不還原）。

## 17.3 產生 PDF 報告

`Pdf.Page.a4`（595.28 × 841.89 pt）或 `Page.letter` 起手，
鏈式加文字、線、表格、圖表。`table` 回傳 `(新頁, 表格底部 y)`，
方便接著往下排；`barChart`/`lineChart` 直接以 PDF 向量
運算子繪製，不經 SVG 轉換：

```lean
import Office
open Office

def main : IO Unit := do
  let page := Pdf.Page.a4
    |>.text 56 70 20 "Weekly Report" (bold := true)
    |>.line 56 84 539 84 (width := 1.2)
  let (page, bottom) := page.table 56 110 #[180, 120, 120]
    #[#["item", "qty", "price"], #["apple", "3", "30"], #["banana", "5", "25"]]
  let page := page.barChart 56 (bottom + 30) 400 200
    #["Mon", "Tue", "Wed"] #[12.0, 19.0, 7.0] (title := "Sales by day")
  Pdf.writeFile "report.pdf" { title := "Weekly Report", pages := #[page] }
```

其他繪圖原語：`textCentered`、`textRight`（對齊用
`Pdf.textWidth` 的 Helvetica AFM 寬度估算，粗體共用同一表）、
`rect`（填色/描邊）、`image`（嵌入 JPEG：先
`doc.addJpeg bytes` 取得索引，DCTDecode 直通不重新編碼）。
顏色是 `(r, g, b)` 三元組（0..1），有 `Pdf.black/white/gray/rgb`。
純函數版 `Pdf.render : Doc → ByteArray`。

再次提醒：**PDF 文字限 WinAnsi**（拉丁字元與常用標點
‘’“”–—•€™ 有對映），中文會變 `?`。範例報告因此全英文。

## 17.4 完整範例

`util/office/examples/OfficeDemo.lean`：讀 iris CSV → groupBy
物種求平均 → 寫 `iris.xlsx`（原始資料 + 平均兩表）與
`report.pdf`（平均表格 + 花瓣長平均長條圖）：

```bash
lake env lean --run util/office/examples/OfficeDemo.lean
```

預期輸出（實際執行結果節錄；groupBy 數字與
[第 2 章](02-dataframe.md) pandas 對照值一致）：

```
iris: 150 rows x 5 columns
saved util/office/examples/iris.xlsx
saved util/office/examples/report.pdf
```

產物可以用 Excel/LibreOffice 開 `iris.xlsx`（兩張表），
用任何 PDF 閱讀器開 `report.pdf`。相容性驗證過：
openpyxl 3.1.2 能讀 leanai 寫的 xlsx、leanai 能讀
openpyxl 寫的（含 sharedStrings + DEFLATE）；PDF 經
pypdf 解析與 pdftoppm 渲染確認版面正確。

誠實限制：Xlsx 不支援公式求值（只讀快取值）、合併儲存格、
圖片、圖表、條件格式；樣式只寫表頭粗體、讀取不還原。
Pdf 不支援 CJK、無字型嵌入；JPEG 僅 SOF0/SOF1/SOF2
尺寸解析，CMYK Adobe 反轉標記未處理。

## 常用 API 表

| 用途 | API | 說明 |
|---|---|---|
| 儲存格 | `Xlsx.Cell.empty/.string/.number/.bool` | 數字為 `Float` |
| 工作表/活頁簿 | `Xlsx.Sheet { name, rows, colWidths, headerBold }`、`Xlsx.Workbook { sheets }` | 列可不等長 |
| 寫/讀檔案 | `Xlsx.writeFile path wb`、`Xlsx.readFile path` | IO 版 |
| 寫/讀位元組 | `Xlsx.writeBytes wb`、`Xlsx.readBytes bytes` | 純函數，`Except String` |
| DataFrame → 表 | `Xlsx.sheetOfDataFrame df name`、`Xlsx.writeDataFrame path df name` | 粗體表頭、自動欄寬 |
| 表 → DataFrame | `Xlsx.dataFrameOfSheet sheet`、`Xlsx.readDataFrame path (sheetIdx := 0)` | 型別推斷、缺值 `none` |
| PDF 頁面 | `Pdf.Page.a4`、`Pdf.Page.letter` | 左上原點、y 向下、單位 pt |
| 文字 | `page.text x y size s (bold) (color)`、`textCentered`、`textRight` | **不支援 CJK** |
| 圖形 | `page.line x1 y1 x2 y2`、`page.rect x y w h` | 寬度/顏色具名參數 |
| 表格 | `page.table x y colWidths rows : Page × Float` | 回傳底部 y 接續排版 |
| 圖表 | `page.barChart x y w h labels values (title)`、`page.lineChart ...` | 向量繪製 |
| 圖片 | `doc.addJpeg bytes`、`page.image idx x y w h` | JPEG 直通嵌入 |
| 文件 | `Pdf.Doc { title, pages, images }`、`Pdf.writeFile path doc`、`Pdf.render doc` | |
| 顏色 | `Pdf.black/white`、`Pdf.gray g`、`Pdf.rgb r g b` | 0..1 三元組 |

## 練習

1. **成績單**：用 DataFrame 建一張 5 人 3 科的表，
   `writeDataFrame` 寫出後用 Excel/LibreOffice（或 Python
   openpyxl）打開確認，再 `readDataFrame` 讀回比對。
   提示：缺考成績用 `none`，看 Excel 裡長什麼樣。
2. **兩頁報告**：做一份兩頁 PDF，第一頁表格、第二頁
   `lineChart` 畫一週溫度，頁尾加灰色小字。
   提示：`Doc { pages := #[page1, page2] }`；
   `textRight` 對齊右邊界 539。
3. **中文邊界**：在 PDF 放一行中文、在 xlsx 放同樣中文，
   分別打開看結果，理解為什麼一個變 `?` 一個正常。
   提示：答案在 17.3 的 WinAnsi 說明。

## 下一步

- 上一章：[16-cli.md](16-cli.md)
- 下一章：[18-notebook.md](18-notebook.md)——Streamlit 式資料應用
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
