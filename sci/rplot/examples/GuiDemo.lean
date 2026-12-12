import RPlot

open RPlot

/-- 用瀏覽器顯示五張範例圖（在 rplot/ 目錄下執行：
    `lake env lean --run examples/GuiDemo.lean`，Ctrl-C 結束）。 -/
def main : IO Unit := do
  let xs : Array Float := #[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
  let ys : Array Float := #[2.1, 3.9, 6.2, 7.8, 10.1, 12.2, 13.8, 16.1, 18.3, 19.9]

  let p1 := abline (plot xs ys "p" "散佈圖與迴歸線" "x" "y") 0.0 2.0 "red"
  let p2 := plot xs ys "b" "點加線" "時間" "數值" "navy"
  let noise : Array Float := (Array.range 200).map fun i =>
    let t := i.toFloat
    5.0 + 2.0 * Float.sin (t * 0.7) + 1.5 * Float.cos (t * 1.9) + 0.4 * Float.sin (t * 5.3)
  let p3 := hist noise "直方圖" "值" "次數"
  let p4 := barplot #[12, 7, 15, 9] #["蘋果", "香蕉", "芭樂", "柳丁"] "水果產量" "種類" "公斤"
  let g1 : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9, 12.0]
  let g2 : Array Float := #[6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1]
  let g3 : Array Float := #[4.2, 4.8, 5.0, 4.5, 4.9, 5.2, 4.4, 4.7]
  let p5 := boxplot #[g1, g2, g3] #["A 組", "B 組", "C 組"] "箱形圖" "組別" "值"

  showPlots #[p1, p2, p3, p4, p5] 8080 "RPlot GUI 範例"
