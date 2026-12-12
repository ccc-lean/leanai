import Anim

open Anim

def approx (a b : Float) (eps : Float := 0.001) : Bool :=
  (a - b).abs < eps

def main : IO UInt32 := do
  let passRef ← IO.mkRef 0
  let failRef ← IO.mkRef 0
  let check : String → Bool → IO Unit := fun name ok => do
    if ok then
      IO.println s!"PASS {name}"; passRef.modify (· + 1)
    else
      IO.println s!"FAIL {name}"; failRef.modify (· + 1)

  -- 緩動函數端點與中點
  check "easing linear endpoints" (Easing.linear.apply 0 == 0 && Easing.linear.apply 1 == 1)
  check "easing smooth midpoint" (approx (Easing.smooth.apply 0.5) 0.5)
  check "easing smooth endpoints" (Easing.smooth.apply 0 == 0 && Easing.smooth.apply 1 == 1)
  check "easing rushInto slow start" (Easing.rushInto.apply 0.5 < 0.5)
  check "easing rushFrom fast start" (Easing.rushFrom.apply 0.5 > 0.5)
  check "easing thereAndBack peak" (approx (Easing.thereAndBack.apply 0.5) 1)

  -- fmt
  check "fmt int" (fmt 3 == "3")
  check "fmt frac" (fmt 1.5 == "1.5")
  check "fmt neg" (fmt (-2.25) == "-2.25")
  check "fmt zero" (fmt 0 == "0")
  check "fmt round" (fmt 0.1236 == "0.124")

  -- 時間軸時長組合：play 串聯、playAll 平行取最長、wait
  let tri := Mobject.polygon "tri" #[⟨0,0⟩, ⟨3,0⟩, ⟨0,4⟩]
  let lbl := Mobject.text "lbl" "hello" ⟨0, 3⟩ 0.5
  let sc := Scene.empty.add tri |>.add lbl
    |>.play (create "tri" 2.0)
    |>.playAll #[fadeIn "lbl" 1.0, indicate "tri" 0.5]
    |>.wait 1.0
    |>.play (fadeOut "lbl" 1.0)
  check "duration composition" (approx sc.duration 5.0)

  -- 取樣：create 中點 drawFrac≈0.5（smooth 緩動中點）
  let stMid := sampleObject sc tri 1.0
  check "sample create midpoint" (approx stMid.drawFrac 0.5 && approx stMid.opacity 1)
  -- 出現型 clip 之前隱藏
  let st0 := sampleObject sc lbl 0.5
  check "sample before intro hidden" (approx st0.opacity 0)
  -- fadeIn 結束後可見，fadeOut 中點半透明
  let stIn := sampleObject sc lbl 3.0
  check "sample after fadeIn" (approx stIn.opacity 1)
  let stOut := sampleObject sc lbl 4.5
  check "sample fadeOut midpoint" (approx stOut.opacity 0.5)
  -- indicate 脈衝峰值（t=2.25 為 0.5 秒 clip 中點）
  let stPulse := sampleObject sc tri 2.25
  check "sample indicate peak scale" (approx stPulse.scale 1.15 0.01)

  -- shift / moveTo / scaleTo / rotateBy 取樣
  let box := Mobject.rect "box" ⟨0, 0⟩ 2 2
  let sc2 := Scene.empty.add box
    |>.play (shift "box" ⟨2, 0⟩ 1.0)
    |>.play (scaleTo "box" 2.0 1.0)
    |>.play (rotateBy "box" pi 1.0)
  let stShift := sampleObject sc2 box 1.0
  check "sample shift end" (approx stShift.offset.x 2 && approx stShift.offset.y 0)
  let stScale := sampleObject sc2 box 2.0
  check "sample scaleTo end" (approx stScale.scale 2)
  let stRot := sampleObject sc2 box 3.0
  check "sample rotateBy end" (approx stRot.rot pi)

  -- morph 中點：正方形 → 平移後的正方形，中點應為半程位置
  let sq1 := Mobject.polygon "sq" #[⟨0,0⟩, ⟨1,0⟩, ⟨1,1⟩, ⟨0,1⟩]
  let sq2 := Mobject.polygon "sq2" #[⟨2,0⟩, ⟨3,0⟩, ⟨3,1⟩, ⟨2,1⟩]
  let sc3 := Scene.empty.add sq1 |>.play (transformTo "sq" sq2 2.0)
  let stMorph := sampleObject sc3 sq1 1.0
  match stMorph.points with
  | some pts =>
    let c := pts.foldl (fun acc p => acc + p) ⟨0, 0⟩
    check "morph midpoint center" (approx (c.x / pts.size.toFloat) 1.5 0.05)
    check "morph point count" (pts.size == morphPoints)
  | none => check "morph midpoint center" false
  let stMorphEnd := sampleObject sc3 sq1 2.0
  match stMorphEnd.points with
  | some pts =>
    let c := pts.foldl (fun acc p => acc + p) ⟨0, 0⟩
    check "morph end center" (approx (c.x / pts.size.toFloat) 2.5 0.05)
  | none => check "morph end center" false

  -- resample
  let rs := resample #[⟨0,0⟩, ⟨3,0⟩, ⟨0,4⟩] 64 true
  check "resample count" (rs.size == 64)
  check "resample starts at first point" (approx rs[0]!.x 0 && approx rs[0]!.y 0)

  -- 函數圖形取樣點數
  let plotMob := Mobject.plot "f" (fun x => x * x) (-2) 2 100
  match plotMob.shape with
  | .polyline pts => check "plot points" (pts.size == 101 && approx pts[50]!.y 0)
  | _ => check "plot points" false

  -- 動畫 SVG 含 SMIL 元素與正確 begin/dur
  let svg := renderSvg sc
  check "svg has animate" ((svg.splitOn "<animate ").length > 1)
  check "svg has animateTransform" ((svg.splitOn "<animateTransform").length > 1)
  check "svg begin time" ((svg.splitOn "begin=\"2s\"").length > 1)
  check "svg dashoffset anim" ((svg.splitOn "stroke-dashoffset").length > 1)
  check "svg root" ((svg.splitOn "<svg ").length > 1 && (svg.splitOn "</svg>").length > 1)

  -- 靜態幀：t=0 三角形 drawFrac=0 仍輸出（opacity=1）、lbl 隱藏不輸出
  let frame0 := renderFrameSvg sc 0
  check "frame0 hides label" ((frame0.splitOn "hello").length == 1)
  let frame3 := renderFrameSvg sc 3.0
  check "frame3 shows label" ((frame3.splitOn "hello").length > 1)

  -- 座標映射：原點在畫面中心（預設 -8..8, -4.5..4.5, 1280x720）
  let vp := Scene.empty.viewport
  let o := vp.px ⟨0, 0⟩
  check "viewport origin center" (approx o.x 640 && approx o.y 360)
  let up := vp.px ⟨0, 1⟩
  check "viewport y up" (up.y < o.y)

  -- axes 產生物件
  let ax := axes "ax" (-5) 5 (-3) 3
  check "axes objects" (ax.size > 10)

  let pass ← passRef.get
  let fail ← failRef.get
  IO.println s!"{pass}/{pass + fail} checks passed"
  return if fail == 0 then 0 else 1
