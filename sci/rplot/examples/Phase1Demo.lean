import RPlot

open RPlot

def main : IO Unit := do
  -- 1. 函數曲線 + 圖形元素（text、ablineH/V、polygon、arrows）
  let p1 := curve (fun x => 0.1 * x * x) 0 10 101 "l" "函數曲線與圖形元素" "x" "f(x)"
  let p1 := ablineH p1 5 "gray"
  let p1 := ablineV p1 5 "gray"
  let p1 := polygon p1 #[3.0, 5.0, 5.0, 3.0] #[1.0, 1.0, 2.5, 2.5] "#FFE08A" "gray"
  let p1 := text p1 4.0 1.7 "重點區域" "gray"
  let p1 := arrows p1 4.0 2.2 4.8 3.2 "gray"
  savePlot p1 "examples/curve_annot.svg"
  -- 2. xlim/ylim 與自訂 y 軸刻度
  let p2 := plot #[1.0, 2.0, 3.0, 4.0] #[1.0, 4.0, 9.0, 16.0] "b" "自訂座標範圍與 y 刻度" "x" "y"
    "steelblue" (some (0.0, 5.0)) (some (0.0, 20.0))
    #[(0.0, "0"), (5.0, "5"), (10.0, "10"), (15.0, "15"), (20.0, "20")]
  savePlot p2 "examples/custom_axis.svg"
  IO.println "已輸出 examples/curve_annot.svg 與 examples/custom_axis.svg"
