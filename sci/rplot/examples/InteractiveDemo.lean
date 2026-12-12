import RPlot

open RPlot

/-- 互動圖 demo：產生 examples/interactive.html（離線可開）。
    在 leanai 根目錄執行：
    `lake env lean --run sci/rplot/examples/InteractiveDemo.lean` -/
def main : IO Unit := do
  let xs : Array Float := (Array.range 41).map fun i => i.toFloat / 4
  let sinY := xs.map fun x => Float.sin x
  let cosY := xs.map fun x => Float.cos x
  -- 多 series 折線 + 圖例（點圖例切換、hover 看值）
  let p1 := match matplot xs #[sinY, cosY] "l" "sin / cos" "x" "y" with
    | .ok p => p
    | .error _ => plot xs sinY "l"
  -- 散佈 + 迴歸線
  let px : Array Float := #[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
  let py : Array Float := #[2.1, 3.9, 6.2, 7.8, 10.1, 12.2, 13.8, 16.1, 18.3, 19.9]
  let p2 := abline (plot px py "p" "散佈圖與迴歸線" "x" "y" "steelblue") 0.0 2.0 "red"
  -- 長條圖（hover 顯示類別與值）
  let p3 := barplot #[12, 7, 15, 9] #["蘋果", "香蕉", "芭樂", "柳丁"]
    "水果產量" "種類" "公斤"
  saveInteractivePage "RPlot 互動圖 demo" #[p1, p2, p3]
    "sci/rplot/examples/interactive.html"
  IO.println "已寫出 sci/rplot/examples/interactive.html"
