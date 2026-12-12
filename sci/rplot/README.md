# rplot

[English](README.md) | [繁體中文](README.tw.md)

A plotting library implemented in Lean 4 that outputs SVG images (openable directly in a browser). Function names and parameters closely follow R's base graphics API: `plot`, `lines`, `points`, `abline`, `hist`, `barplot`, `boxplot`.

rplot requires no external plotting programs — the SVG is generated entirely by Lean. It depends on `../rstat`; boxplots use rstat's `quantile` and `median` to compute statistics.

## GUI: Display in a Browser

`RPlot.Server` provides functionality equivalent to matplotlib's `plt.show()`: `showPlots` starts an HTTP server on localhost (127.0.0.1) implemented with Lean's built-in `Std.Http`, assembles the plots into a single-page HTML document, and automatically opens the default browser (`open` on macOS, `xdg-open` on Linux, `start` on Windows); it then keeps serving until you stop it with Ctrl-C.

```lean
import RPlot

open RPlot

def main : IO Unit := do
  let p := plot #[1, 2, 3] #[2, 4, 6] "p" "範例"
  showPlots #[p] 8080 "我的圖形"
```

```bash
lake env lean --run examples/GuiDemo.lean   # five example plots shown in the browser
```

## Interactive HTML (plotly-style)

`Plot.toHtml` renders the same `Plot` as a self-contained interactive HTML
fragment (embedded vanilla JS + SVG, no CDN, works offline): hover tooltip
with nearest-point values, wheel / drag-box zoom, pan (Pan mode or
Shift+drag), double-click / Reset to restore, legend click toggles series,
axis ticks recompute on zoom. Multiple charts per page are safe (no fixed
ids), and each fragment embeds a static SVG fallback for JS-stripped
environments. `saveHtml` / `saveInteractivePage` write standalone pages;
`showPlots` pages are interactive too. In leanai colab, print the fragment
from a cell and it renders inline; in Notebook app mode, `Notebook.chart`
is interactive (`chartStatic` for plain SVG).

```lean
def main : IO Unit :=
  saveHtml (plot #[1, 2, 3] #[2, 4, 6] "b" "demo") "chart.html"
```

## Requirements

- Lean **4.36.0** (specified in `lean-toolchain`; elan installs it automatically).

## Directory Structure

```
sci/rplot/
├── lakefile.lean             # require rstat from "../rstat"
├── lean-toolchain
├── Plot.lean             # root module
├── Plot/
│   ├── Core.lean             # Prim, Plot structures, ticks and data ranges
│   ├── Render.lean           # SVG rendering, axes, file output
│   ├── Api.lean              # plot, lines, points, abline, hist, barplot, boxplot
│   └── Server.lean           # showPlots: HTTP server + open browser (GUI)
├── examples/
│   ├── Demo.lean             # example program (writes SVG files)
│   ├── GuiDemo.lean          # example program (browser GUI)
│   └── *.svg                 # example output: scatter, line, hist, barplot, boxplot
└── tests/
    ├── Check.lean            # structural tests
    └── run_check.sh
```

## How to Run

The folder layout must place `sci/rstat/` and `sci/rplot/` side by side (rplot depends on rstat).

```bash
cd rplot
lake build
lake env lean --run examples/Demo.lean    # writes 5 SVG files into examples/
lake env lean --run examples/GuiDemo.lean # shows 5 example plots in the browser (Ctrl-C to exit)
sh tests/run_check.sh                     # runs the structural tests
```

## API Comparison

| R | rplot | Description |
|---|---|---|
| `plot(x, y)` | `plot x y (kind := "p") (main := "") (xlab := "") (ylab := "") (col := "black")` | Scatter plot. R's `type` is called `kind` in Lean: `"p"` for points, `"l"` for lines, `"b"` for both |
| `lines(x, y)` | `lines p x y (col := "black")` | Adds a polyline to an existing plot |
| `points(x, y)` | `points p x y (col := "black")` | Adds points to an existing plot |
| `abline(a, b)` | `abline p a b (col := "red")` | Adds the straight line y = a + b·x |
| `hist(x)` | `hist x (main := "Histogram") (xlab := "") (ylab := "Frequency")` | Histogram; number of bins follows Sturges' rule, bins are left-open and right-closed |
| `barplot(h, names.arg)` | `barplot heights (names := #[]) (main := "") ...` | Bar plot |
| `boxplot(groups)` | `boxplot groups (names := #[]) (main := "") ...` | Box plot; whiskers extend to within 1.5 × IQR, points beyond are drawn as outliers |
| `png()` / `pdf()` + `dev.off()` | `savePlot p "file.svg"` | Writes an SVG file |

`plot`, `hist`, `barplot`, and `boxplot` return a `Plot`, which can be layered incrementally with `lines`, `points`, and `abline` — the same workflow as in R.

## Usage Example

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

## Example Output

The following five SVG files are in the `examples/` directory, produced by `examples/Demo.lean`:

- `scatter.svg`: scatter plot with the reference line y = 2x (`abline`).
- `line.svg`: points with lines (`kind = "b"`).
- `hist.svg`: histogram with 8 bins; the frequencies sum to 200.
- `barplot.svg`: bar plot with 4 categories.
- `boxplot.svg`: box plots of three groups; the first group contains one outlier, 12.0.

## Verification

`tests/Check.lean` checks the following items, all passing:

- Ticks: `niceTicks(0, 9.8)` produces 0, 2, …, 10.
- Histogram: the bin frequencies sum to the sample size, 200.
- Box plot: the outlier 12.0 is drawn at (1, 12).
- Bar plot: heights are 12, 7, 15, 9.
- The output of `renderSvg` starts with `<svg` and ends with `</svg>`.

In addition, I converted the five SVG files to PNG and visually inspected each one; the positions of the points, lines, bars, boxes, whiskers, and outliers are all correct.

## Differences from R

- The tick algorithm uses a 1, 2, 5 × 10^k rule similar to R's `pretty`, but not exactly the same; tick positions may differ slightly from R.
- The data range is padded by 4% on each side, matching R's default.
- There is currently no legend (`legend`), subplots (`par(mfrow)`), text annotations (`text`), or a ggplot-style layering system.
- Colors are used directly as SVG color names or hex values, e.g. `"red"`, `"#4C72B0"`.
- Chinese fonts in the SVG are decided by the browser; if the system has no Chinese fonts, characters appear as boxes.

## Known Limitations

- No interactivity; only static SVG output.
- Currently outputs SVG only; no PNG or PDF output.
- The axes have no logarithmic scale.
- With large amounts of data (tens of thousands of points), the SVG file becomes very large.
