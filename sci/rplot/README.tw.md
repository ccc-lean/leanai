# rplot

[English](README.md) | [繁體中文](README.tw.md)

以 Lean 4 實作的繪圖函式庫，輸出 SVG 圖檔（可直接用瀏覽器開啟）。函式名稱與參數盡量對齊 R 的基本繪圖 API：`plot`、`lines`、`points`、`abline`、`hist`、`barplot`、`boxplot`。

rplot 不需要外部繪圖程式，SVG 完全由 Lean 產生。它依賴 `../rstat`，箱形圖使用 rstat 的 `quantile` 與 `median` 計算統計量。

## GUI：用瀏覽器顯示

`RPlot.Server` 提供等同 matplotlib `plt.show()` 的功能：`showPlots` 會在本機（127.0.0.1）啟動一個以 Lean 內建 `Std.Http` 實作的 HTTP 伺服器，把圖組成單頁 HTML，並自動開啟預設瀏覽器（macOS 用 `open`、Linux 用 `xdg-open`、Windows 用 `start`）；之後持續服務直到 Ctrl-C 結束。

```lean
import RPlot

open RPlot

def main : IO Unit := do
  let p := plot #[1, 2, 3] #[2, 4, 6] "p" "範例"
  showPlots #[p] 8080 "我的圖形"
```

```bash
lake env lean --run examples/GuiDemo.lean   # 五張範例圖顯示在瀏覽器
```

## 環境需求

- Lean **4.36.0**（由 `lean-toolchain` 指定，elan 會自動安裝）。

## 目錄結構

```
sci/rplot/
├── lakefile.lean             # require rstat from "../rstat"
├── lean-toolchain
├── Plot.lean             # 根模組
├── Plot/
│   ├── Core.lean             # Prim、Plot 結構、刻度與資料範圍
│   ├── Render.lean           # SVG 渲染、座標軸、寫檔
│   ├── Api.lean              # plot、lines、points、abline、hist、barplot、boxplot
│   └── Server.lean           # showPlots：HTTP 伺服器 + 開瀏覽器（GUI）
├── examples/
│   ├── Demo.lean             # 範例程式（寫出 SVG 檔）
│   ├── GuiDemo.lean          # 範例程式（瀏覽器 GUI）
│   └── *.svg                 # 範例輸出：scatter、line、hist、barplot、boxplot
└── tests/
    ├── Check.lean            # 結構性測試
    └── run_check.sh
```

## 執行方式

資料夾結構必須是 `sci/rstat/` 與 `sci/rplot/` 在同一層（rplot 依賴 rstat）。

```bash
cd rplot
lake build
lake env lean --run examples/Demo.lean    # 在 examples/ 寫出 5 張 SVG
lake env lean --run examples/GuiDemo.lean # 在瀏覽器顯示 5 張範例圖（Ctrl-C 結束）
sh tests/run_check.sh                     # 執行結構性測試
```

## API 對照

| R | rplot | 說明 |
|---|---|---|
| `plot(x, y)` | `plot x y (kind := "p") (main := "") (xlab := "") (ylab := "") (col := "black")` | 散佈圖。R 的 `type` 在 Lean 中名為 `kind`，`"p"` 點、`"l"` 線、`"b"` 點加線 |
| `lines(x, y)` | `lines p x y (col := "black")` | 在既有的圖上加折線 |
| `points(x, y)` | `points p x y (col := "black")` | 在既有的圖上加點 |
| `abline(a, b)` | `abline p a b (col := "red")` | 加直線 y = a + b·x |
| `hist(x)` | `hist x (main := "Histogram") (xlab := "") (ylab := "Frequency")` | 直方圖，組數採 Sturges 規則，區間左開右閉 |
| `barplot(h, names.arg)` | `barplot heights (names := #[]) (main := "") ...` | 長條圖 |
| `boxplot(groups)` | `boxplot groups (names := #[]) (main := "") ...` | 箱形圖，鬚線延伸至 1.5 倍 IQR 內，之外畫為離群值 |
| `png()` / `pdf()` + `dev.off()` | `savePlot p "file.svg"` | 寫出 SVG 檔 |

`plot`、`hist`、`barplot`、`boxplot` 回傳 `Plot`，可以用 `lines`、`points`、`abline` 逐層疊加，與 R 的繪圖流程相同。

## 使用範例

```lean
import RPlot
open RPlot

def xs : Array Float := #[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
def ys : Array Float := #[2.1, 3.9, 6.2, 7.8, 10.1, 12.2, 13.8, 16.1, 18.3, 19.9]

def main : IO Unit := do
  -- 等同 plot(x, y, main = "散佈圖"); abline(0, 2, col = "red")
  let p := abline (plot xs ys "p" "散佈圖" "x" "y") 0 2 "red"
  savePlot p "scatter.svg"
  -- 等同 boxplot(list(g1, g2), names = c("A", "B"))
  savePlot (boxplot #[ys, xs] #["A", "B"] "箱形圖") "box.svg"
```

## 範例輸出

以下五張 SVG 都在 `examples/` 目錄中，由 `examples/Demo.lean` 產生：

- `scatter.svg`：散佈圖加上參考線 y = 2x（`abline`）。
- `line.svg`：點加線（`kind = "b"`）。
- `hist.svg`：直方圖，組數 8 組，次數總和 200。
- `barplot.svg`：長條圖，4 個類別。
- `boxplot.svg`：三組箱形圖，第一組含一個離群值 12.0。

## 驗證

`tests/Check.lean` 檢查以下項目，全部通過：

- 刻度：`niceTicks(0, 9.8)` 產生 0, 2, …, 10。
- 直方圖：各組次數總和等於樣本數 200。
- 箱形圖：離群值 12.0 被繪製於 (1, 12)。
- 長條圖：高度為 12, 7, 15, 9。
- `renderSvg` 輸出以 `<svg` 開頭、以 `</svg>` 結尾。

另外，我把五張 SVG 轉成 PNG 逐一目視檢查，點、線、長條、箱體、鬚線與離群值的位置都正確。

## 與 R 的差異

- 刻度演算法採用與 R 的 `pretty` 相近的 1、2、5 × 10^k 規則，但不完全相同，刻度位置可能與 R 略有差異。
- 資料範圍外擴 4%，與 R 的預設相同。
- 目前沒有圖例（`legend`）、子圖（`par(mfrow)`）、文字標註（`text`）與 ggplot 式的圖層系統。
- 顏色直接使用 SVG 的顏色名稱或十六進位值，例如 `"red"`、`"#4C72B0"`。
- SVG 中的中文字型由瀏覽器決定，系統沒有中文字型時會顯示為方框。

## 已知限制

- 沒有互動功能，只能輸出靜態 SVG。
- 目前只輸出 SVG，沒有 PNG 或 PDF 輸出。
- 座標軸沒有對數刻度。
- 大量資料（數萬個點）時，SVG 檔案會很大。
