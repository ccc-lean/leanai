import RPlot

open RPlot

/-- 印出 PASS/FAIL 並計數失敗數。 -/
def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def closeTo (a b : Float) : Bool := Float.abs (a - b) < 1e-9

def main : IO Unit := do
  let mut results : Array Bool := #[]
  -- 刻度：類似 R 的 pretty(c(0, 9.8))
  let ticks := niceTicks 0 9.8
  results := results.push (← check "niceTicks(0, 9.8) = 0,2,...,10"
    (ticks.size == 6 && closeTo ticks[0]! 0 && closeTo ticks[5]! 10))
  -- 直方圖：各組高度總和等於樣本數
  let xs : Array Float := (Array.range 200).map fun i => (i.toFloat * 0.37).sin * 3 + 5
  let h := hist xs
  let total := h.prims.foldl (fun acc pr =>
    match pr with
    | .rect _ _ _ y1 _ _ => acc + y1
    | _ => acc) 0
  results := results.push (← check "hist 各組次數總和 = 200" (closeTo total 200))
  -- 箱形圖：第 1 組的 12.0 為離群值，應以點繪製於 (1, 12)
  let g1 : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9, 12.0]
  let bp := boxplot #[g1]
  let hasOutlier := bp.prims.any fun pr =>
    match pr with
    | .point x y _ => closeTo x 1 && closeTo y 12
    | _ => false
  results := results.push (← check "boxplot 離群值 (1, 12.0) 被繪出" hasOutlier)
  -- 長條圖：高度與輸入一致
  let bar := barplot #[12, 7, 15, 9]
  let heights : Array Float := bar.prims.map fun pr =>
    match pr with
    | .rect _ _ _ y1 _ _ => y1
    | _ => 0
  results := results.push (← check "barplot 高度 = 12,7,15,9" (heights == (#[12.0, 7.0, 15.0, 9.0] : Array Float)))
  -- SVG 基本結構
  let svg := renderSvg bar
  results := results.push (← check "renderSvg 產生 <svg> 並以 </svg> 結尾"
    (svg.startsWith "<svg" && svg.endsWith "</svg>"))
  -- 第一階段：text / ablineH / ablineV / polygon / arrows / curve / title / xlim / yTicks
  let p1 := text (plot #[1, 2, 3] #[1, 2, 3] "p" "測試") 2 2 "標註<點>"
  let svg1 := renderSvg p1
  results := results.push (← check "text 渲染含跳脫後的文字" (svg1.contains "標註&lt;點&gt;"))
  let p2 := ablineH (ablineV (plot #[0, 10] #[0, 10] "p") 5) 7
  let svg2 := renderSvg p2
  results := results.push (← check "ablineH/V 渲染出水平線與垂直線"
    ((svg2.splitOn "<line").length - 1 ≥ 6))
  let p3 := polygon (plot #[0, 1, 2] #[0, 2, 0] "p") #[0.5, 1.0, 1.5] #[0.3, 0.9, 0.3]
  results := results.push (← check "polygon 渲染出 <polygon>" ((renderSvg p3).contains "<polygon"))
  let p4 := arrows (plot #[0, 10] #[0, 10] "p") 2 2 6 6
  results := results.push (← check "arrows 渲染出箭頭" ((renderSvg p4).contains "<polygon"))
  let c1 := curve (fun x => x * x) 0 2 5 "l" "曲線"
  let yvals := c1.prims.foldl (fun acc pr =>
    match pr with | .polyline _ ys _ => acc ++ ys | _ => acc) #[]
  results := results.push (← check "curve f(x)=x² 的 5 點 = 0, 0.25, 1, 2.25, 4"
    (yvals.size == 5 && closeTo yvals[0]! 0 && closeTo yvals[1]! 0.25 &&
     closeTo yvals[2]! 1 && closeTo yvals[3]! 2.25 && closeTo yvals[4]! 4))
  let c2 := curveAdd (plot #[0, 2] #[0, 4] "p" "add") (fun x => 2 * x) 0 2
  results := results.push (← check "curveAdd 保留原圖形並加曲線" (c2.prims.size ≥ 2))
  let t1 := title (plot #[1, 2] #[1, 2] "p" "舊標題") "新標題" "新x" "新y"
  results := results.push (← check "title 事後修改標題與軸標籤"
    (t1.main == "新標題" && t1.xlab == "新x" && t1.ylab == "新y"))
  let p5 := plot #[1, 2, 3] #[1, 2, 3] "p" "" "" "" "black" (some (0, 100)) (some (0, 5))
    #[(1.0, "一"), (2.0, "二"), (3.0, "三")]
  let svg5 := renderSvg p5
  results := results.push (← check "xlim/ylim/yTicks 生效"
    (svg5.contains "一" && svg5.contains "100"))
  let failed := results.filter (fun ok => !ok) |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
