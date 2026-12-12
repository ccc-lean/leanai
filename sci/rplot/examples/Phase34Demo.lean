import RPlot
import RStat

open RPlot

def main : IO Unit := do
  -- 1. matplot + legend：三組序列
  let x : Array Float := #[1.0, 2.0, 3.0, 4.0, 5.0]
  let Y : Array (Array Float) := #[#[1.0, 2.5, 2.0, 4.0, 3.5],
    #[2.0, 1.5, 3.0, 2.5, 4.5], #[0.5, 1.0, 0.8, 1.5, 1.2]]
  match matplot x Y "l" "matplot：多序列與圖例" "x" "y" with
  | .ok m => savePlot m "examples/matplot_demo.svg"
  | .error e => IO.println s!"matplot 錯誤：{e}"
  -- 2. pairs 散佈圖矩陣（單頁 3×3）
  let X : Array (Array Float) := #[#[1.0, 2.0, 5.0], #[2.0, 1.0, 4.0],
    #[3.0, 4.0, 3.0], #[4.0, 3.0, 6.0], #[5.0, 5.0, 5.5]]
  saveGrid (pairs X #["長度", "寬度", "高度"]) 3 3 "examples/pairs_demo.svg"
  -- 3. pie 圓餅圖
  savePlot (pie #[30.0, 25.0, 20.0, 15.0, 10.0]
    #["甲", "乙", "丙", "丁", "戊"] "圓餅圖範例") "examples/pie_demo.svg"
  -- 4. 常態 Q-Q 圖（含 qqline）
  let noise : Array Float := #[1.2, 2.3, 3.1, 4.8, 5.0, 6.9, 7.2, 8.8,
    2.8, 3.3, 4.1, 5.5, 6.1, 3.8, 5.2, 4.4]
  savePlot (qqline (qqnorm noise "常態 Q-Q 圖") noise) "examples/qq_demo.svg"
  -- 5. 直方圖 + 常態 Q-Q + ecdf + density（同一組資料）
  let sample : Array Float := #[0.1, 0.4, -0.2, 0.3, -0.1, 0.2, -0.3, 0.05,
    0.25, -0.15, 0.35, -0.25, 0.15, -0.05, 0.45, -0.35, 0.0, 0.2, -0.4, 0.1]
  savePlot (hist sample "樣本直方圖") "examples/hist_phase4.svg"
  savePlot (ecdf sample "經驗累積分佈") "examples/ecdf_demo.svg"
  match density sample 101 with
  | .ok k => savePlot (densityPlot k "核密度估計") "examples/density_demo.svg"
  | .error e => IO.println s!"density 錯誤：{e}"
  -- 6. lowess：散佈圖 + 平滑線
  let xs : Array Float := (Array.range 40).map (fun i => Float.ofNat i)
  let ys : Array Float := xs.map (fun x => 0.5 * x + 2.0 * Float.sin x + 1.5)
  let p6 := plot xs ys "p" "散佈圖與 lowess 平滑" "x" "y" "steelblue"
  savePlot (lowessLines p6 xs ys 0.3) "examples/lowess_demo.svg"
  IO.println "已輸出 matplot_demo.svg、pairs_demo.svg、pie_demo.svg、qq_demo.svg、hist_phase4.svg、ecdf_demo.svg、density_demo.svg、lowess_demo.svg"
