# rplot 功能藍圖（補足 R 基本繪圖的重要功能）

接續 [`roadmap1_tensor.md`](roadmap1_tensor.md)、[`roadmap2_rstat.md`](roadmap2_rstat.md)。

## 現況

rplot 目前提供：`plot`（p/l/b）、`lines`、`points`、`abline(a,b)`、`hist`、`barplot`、
`boxplot`，圖形元素 `Prim` 有 point/polyline/rect/seg/abline，`Plot` 有
main/xlab/ylab/xlim/ylim/xTicks（y 軸刻度尚不支援自訂），輸出 SVG，
`showPlots` 提供瀏覽器 GUI。

## 規劃原則

- API 對齊 R 的 `graphics` 套件（保留字以 `kind`、`lowess` 等命名調整，文件註明）。
- 只輸出 SVG；不做 PNG（點陣渲染工程大、瀏覽器可直接開 SVG）。
- 統計性性質（quantile、qnorm、sd）用 `rstat` 既有函數，不重複實作。
- 驗證方式：`tests/Check.lean` 結構性測試（檢查 Prim/SVG 內容）+ `examples/` 產生的 SVG 目視檢查。

## 第一階段：基本繪圖元素補完（✅ 已完成）

已於 `RPlot/Core.lean`（`Prim` 新增 `.text`/`.ablineH`/`.ablineV`/`.polygon`/`.arrow`；`Plot` 新增 `yTicks`）、`RPlot/Render.lean`（新元素的 SVG 渲染，含箭頭三角計算；`primSvg` 改收兩軸）、`RPlot/Api.lean`（`ablineH`/`ablineV`/`text`/`segments`/`arrows`/`polygon`/`curve`/`curveAdd`/`title`，`plot` 增加 `xlim`/`ylim`/`yTicks` 參數）實作；`tests/Check.lean` 13 項全過，`examples/Phase1Demo.lean` 產生 `curve_annot.svg` 與 `custom_axis.svg` 目視檢查。`mtext` 暫緩（邊距文字需要渲染層擴充）。

| 函數 | R 對應 | 說明 |
|---|---|---|
| `text` | `text(x, y, labels)` | 在座標上加文字（Prim 新增 `.text`） |
| `ablineH` / `ablineV` | `abline(h=)` / `abline(v=)` | 水平線／垂直線（目前只有 y = a + b·x） |
| `segments` | `segments(x0, y0, x1, y1)` | 公開的線段函數（Prim `.seg` 已有但無 API） |
| `arrows` | `arrows(...)` | 帶箭頭的線段（SVG marker） |
| `polygon` | `polygon(x, y)` | 多邊形（填色 + 邊框） |
| `curve` | `curve(f(x), from, to)` | 畫函數曲線（f : Float → Float，取 n 點折線） |
| `title` / `mtext` | `title(main=)` / `mtext(...)` | 事後修改標題與軸標籤（改 `Plot` 欄位） |
| `xlim` / `ylim` 參數 | `plot(..., xlim=, ylim=)` | `plot`、`points` 等直接接受座標範圍 |
| y 軸自訂刻度 | `axis(2, ...)` | `Plot` 增加 `yTicks`（目前只有 xTicks） |

## 第二階段：圖形參數（✅ 已完成；pch / lty / lwd / cex 與顏色）

已於 `RPlot/Core.lean`（`Pch` 形狀列舉與 `pchOfNat` 對應 R 的 pch 編號；`Prim` 的 point/polyline/seg/abline 系列增加形狀、cex、lty、lwd 欄位；`hslToHex`/`lerpColor`/`paletteLerp` 調色盤工具）與 `RPlot/Render.lean`（點形狀 SVG、stroke-dasharray 虛線、線寬）實作；`plot`/`lines`/`points`/`abline` 系列/`curve` 均增加對應參數。`tests/Check.lean` 19 項全過，`examples/Phase2Demo.lean` 產生 `pch_demo.svg` 與 `lty_demo.svg` 目視檢查。

| 項目 | R 對應 | 說明 |
|---|---|---|
| `pch` | `pch = 0..25` | 點形狀：圓、三角、方、菱形、十字等（SVG path），`Prim.point` 增加形狀欄位 |
| `cex` | `cex` | 點與文字大小倍率 |
| `lty` | `lty = 1..6` | 線型：實線、虛線、點線（SVG stroke-dasharray） |
| `lwd` | `lwd` | 線寬 |
| 調色盤 | `rainbow(n)`、`heat.colors(n)`、`terrain.colors(n)`、`topo.colors(n)` | 回傳顏色字串陣列，供多序列使用 |

## 第三階段：圖例與多圖版面（✅ 已完成）

已實作：`legend`（`Plot` 新增 `legends` 欄位，`Render` 的 `legendSvg` 支援 8 種位置關鍵字與點/線樣式）、`renderGrid`/`saveGrid`（巢狀 `<svg>` 定位，等似 `par(mfrow)`）、`pairs`（p×p 散佈圖矩陣，對角線為變數名）、`matplot`（多序列 + 自動 rainbow 配色與圖例）。

| 函數 | R 對應 | 說明 |
|---|---|---|
| `legend` | `legend("topright", legend, ...)` | 圖例框：位置關鍵字 + 線段/點樣式 + 文字 |
| 多圖版面 | `par(mfrow = c(r, c))` | 一頁 SVG 內以 `<g transform>` 排出 r×c 的多張子圖（`Grid` 結構） |
| `pairs` | `pairs(X)` | 散佈圖矩陣（p×p 版面，對角線為變數名） |
| `matplot` | `matplot(X, Y)` | 多序列一次畫出（自動配 pch/col） |

## 第四階段：統計圖（✅ 已完成）

已實作：`pie`（扇形 polygon + 標籤，`Plot` 新增 `noAxes`）、`qqnorm`/`qqline`（理論分位數用 `rstat.qnorm`，qqline 過 Q1/Q3）、`ecdf`（階梯圖）、`density`/`densityPlot`（高斯核 + Silverman 頻寬，積分 ≈ 1）、`lowess`/`lowessLines`（移動視窗最小平方法平滑）。

| 函數 | R 對應 | 說明 |
|---|---|---|
| `pie` | `pie(x, labels)` | 圓餅圖（扇形 path + 標籤） |
| `qqnorm` / `qqline` | `qqnorm(y)`、`qqline(y)` | 常態 Q-Q 圖（理論分位數用 `rstat.qnorm`）+ 參考線 |
| `ecdf` | `plot(ecdf(x))` | 經驗累積分佈階梯圖 |
| `density` | `density(x)`、`plot(density(x))` | 高斯核密度估計（Silverman 頻寬）+ 曲線 |
| `lowess` | `lowess(x, y)` | 局部加權平滑（簡化版 loess / 移動中位數）散佈圖疊加平滑線 |

## 第五階段（暫緩）

- 對數軸（`log = "x"` / `"y"`）與日期軸。
- `mosaicplot`、`fourfoldplot`（列聯表視覺化）。
- `smoothScatter`（2D 密度漸層）。
- ggplot2 風格的圖層式 API（工程量大，屬另一個套件的定位）。
- PNG/PDF 輸出。

## 里程碑

| 階段 | 內容 | 狀態 |
|---|---|---|
| ✅ 已完成 | plot/lines/points/abline/hist/barplot/boxplot、SVG 渲染、showPlots GUI | — |
| ✅ 第一階段 | text、ablineH/V、segments/arrows、polygon、curve、title、xlim/ylim、yTicks（mtext 暫緩） | 完成 |
| ✅ 第二階段 | pch/cex/lty/lwd、rainbow/heat/terrain/topo 調色盤 | 完成 |
| ✅ 第三階段 | legend、多圖版面（renderGrid/saveGrid）、pairs、matplot | 完成 |
| ✅ 第四階段 | pie、qqnorm/qqline、ecdf、density、lowess | 完成 |
| ❌ 第五階段 | 對數軸、mosaicplot、ggplot 風格、PNG | 不做（收工） |
