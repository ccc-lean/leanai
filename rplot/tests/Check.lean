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
  let heights := bar.prims.map fun pr =>
    match pr with
    | .rect _ _ _ y1 _ _ => y1
    | _ => 0
  results := results.push (← check "barplot 高度 = 12,7,15,9" (heights == #[12, 7, 15, 9]))
  -- SVG 基本結構
  let svg := renderSvg bar
  results := results.push (← check "renderSvg 產生 <svg> 並以 </svg> 結尾"
    (svg.startsWith "<svg" && svg.endsWith "</svg>"))
  let failed := results.filter (fun ok => !ok) |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
