import RPlot

open RPlot

/-- 寫出範例 SVG 圖檔到 examples/ 目錄（請在 rplot/ 目錄下執行）。 -/
def main : IO Unit := do
  let xs : Array Float := #[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
  let ys : Array Float := #[2.1, 3.9, 6.2, 7.8, 10.1, 12.2, 13.8, 16.1, 18.3, 19.9]

  -- 散佈圖加參考線，等同 plot(x, y); abline(a, b)
  let p1 := plot xs ys "p" "散佈圖與迴歸線" "x" "y"
  let p1 := abline p1 0.0 2.0 "red"
  savePlot p1 "examples/scatter.svg"

  -- 折線圖（type = "l"）與點加線（type = "b"）
  let p2 := plot xs ys "b" "點加線" "時間" "數值" "navy"
  savePlot p2 "examples/line.svg"

  -- 直方圖，等同 hist(x)
  let noise : Array Float := (Array.range 200).map fun i =>
    let t := i.toFloat
    5.0 + 2.0 * Float.sin (t * 0.7) + 1.5 * Float.cos (t * 1.9) + 0.4 * Float.sin (t * 5.3)
  savePlot (hist noise "直方圖" "值" "次數") "examples/hist.svg"

  -- 長條圖，等同 barplot(height, names.arg)
  let heights : Array Float := #[12, 7, 15, 9]
  savePlot (barplot heights #["蘋果", "香蕉", "芭樂", "柳丁"] "水果產量" "種類" "公斤") "examples/barplot.svg"

  -- 箱形圖，等同 boxplot(groups)
  let g1 : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9, 12.0]
  let g2 : Array Float := #[6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1]
  let g3 : Array Float := #[4.2, 4.8, 5.0, 4.5, 4.9, 5.2, 4.4, 4.7]
  savePlot (boxplot #[g1, g2, g3] #["A 組", "B 組", "C 組"] "箱形圖" "組別" "值") "examples/boxplot.svg"

  IO.println "已寫出 examples/*.svg"
