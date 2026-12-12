import Anim

open Anim

/-- 畢氏定理動畫（約 15 秒）：3-4-5 直角三角形，三邊外接正方形，
    面積 9 + 16 = 25。輸出動畫 SVG，並逐幀輸出後以 ffmpeg（librsvg）
    編碼 mp4（ffmpeg 不可用時跳過並說明）。

    在 leanai 根目錄執行：
      lean --root=anim -o /tmp/Anim.olean anim/Anim.lean   -- 先編譯函式庫
      LEAN_PATH=/tmp lean --run anim/examples/Pythagoras.lean
    （lakefile 接線後改為 lake env lean --run ...） -/

-- 三角形頂點：A 直角、AB=3（底）、AC=4（左）、BC=5（斜邊），縮放 0.85
def A : Vec2 := ⟨-3.6, -1.9⟩
def B : Vec2 := ⟨-1.05, -1.9⟩
def C : Vec2 := ⟨-3.6, 1.5⟩

def scene : Scene :=
  let tri := (Mobject.polygon "tri" #[A, B, C]).styled Palette.white "#1c1c1c"
    |>.withFillOpacity 1.0
  -- 直角標記
  let right := (Mobject.polyline "right"
    #[⟨A.x + 0.35, A.y⟩, ⟨A.x + 0.35, A.y + 0.35⟩, ⟨A.x, A.y + 0.35⟩])
    |>.styled Palette.grey "none"
  -- 三邊外接正方形
  let sqA := (Mobject.polygon "sqA"  -- 底邊（a=3）下方
    #[A, B, ⟨B.x, B.y - 2.55⟩, ⟨A.x, A.y - 2.55⟩]).styled Palette.blue Palette.blue
  let sqB := (Mobject.polygon "sqB"  -- 左邊（b=4）左方
    #[A, C, ⟨C.x - 3.4, C.y⟩, ⟨A.x - 3.4, A.y⟩]).styled Palette.teal Palette.teal
  let sqC := (Mobject.polygon "sqC"  -- 斜邊（c=5）外側
    #[B, C, ⟨C.x + 3.4, C.y + 2.55⟩, ⟨B.x + 3.4, B.y + 2.55⟩])
    |>.styled Palette.gold Palette.gold
  let title := (Mobject.text "title" "畢氏定理" ⟨0, 3.65⟩ 0.75).styled Palette.white Palette.white
  let la := (Mobject.text "la" "a = 3" ⟨-2.3, -1.55⟩ 0.42).styled Palette.blue Palette.blue
  let lb := (Mobject.text "lb" "b = 4" ⟨-3.25, -0.2⟩ 0.42).styled Palette.teal Palette.teal
  let lc := (Mobject.text "lc" "c = 5" ⟨-2.0, 0.15⟩ 0.42).styled Palette.gold Palette.gold
  let areaA := (Mobject.text "areaA" "9" ⟨-2.3, -3.2⟩ 0.7).styled Palette.blue Palette.blue
  let areaB := (Mobject.text "areaB" "16" ⟨-5.3, -0.2⟩ 0.7).styled Palette.teal Palette.teal
  let areaC := (Mobject.text "areaC" "25" ⟨-0.6, 1.1⟩ 0.7).styled Palette.gold Palette.gold
  let eq := (Mobject.text "eq" "a² + b² = c²" ⟨4.3, 1.6⟩ 0.8).styled Palette.white Palette.white
  let nums := (Mobject.text "nums" "9 + 16 = 25" ⟨4.3, 0.4⟩ 0.8).styled Palette.yellow Palette.yellow
  let concl := (Mobject.text "concl" "兩股平方和 = 斜邊平方" ⟨4.3, -1.2⟩ 0.55)
    |>.styled Palette.grey Palette.grey
  Scene.empty
    |>.add tri |>.add right |>.add sqA |>.add sqB |>.add sqC
    |>.add title |>.add la |>.add lb |>.add lc
    |>.add areaA |>.add areaB |>.add areaC
    |>.add eq |>.add nums |>.add concl
    |>.play (write "title" 1.2)
    |>.wait 0.3
    |>.play (create "tri" 1.5)
    |>.play (fadeIn "right" 0.5)
    |>.playAll #[fadeIn "la" 0.8, fadeIn "lb" 0.8, fadeIn "lc" 0.8]
    |>.wait 0.5
    |>.playAll #[create "sqA" 1.6, create "sqB" 1.6, create "sqC" 1.6]
    |>.playAll #[fadeIn "areaA" 0.8, fadeIn "areaB" 0.8, fadeIn "areaC" 0.8]
    |>.wait 0.4
    |>.play (write "eq" 1.2)
    |>.play (write "nums" 1.0)
    |>.play (indicate "sqC" 0.8)
    |>.play (indicate "eq" 0.8)
    |>.play (write "concl" 1.2)
    |>.wait 1.5

def main : IO Unit := do
  let sc := scene
  IO.println s!"scene duration: {fmt sc.duration}s, objects: {sc.objects.size}, clips: {sc.clips.size}"
  let svgPath := "sci/anim/examples/pythagoras.svg"
  IO.FS.writeFile svgPath (renderSvg sc)
  IO.println s!"wrote {svgPath}"
  let framesDir := "/tmp/pythagoras-frames"
  let n ← writeFrames sc framesDir 30
  IO.println s!"wrote {n} frames to {framesDir}"
  -- 嘗試以 ffmpeg（librsvg）編碼 mp4
  try
    let out ← IO.Process.output {
      cmd := "ffmpeg"
      args := #["-y", "-framerate", "30", "-i", s!"{framesDir}/frame%04d.svg",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
        "sci/anim/examples/pythagoras.mp4"]
    }
    if out.exitCode == 0 then
      IO.println "wrote anim/examples/pythagoras.mp4"
    else
      IO.println s!"ffmpeg failed (exit {out.exitCode}); animated SVG still available"
      IO.println (out.stderr.take 500)
  catch e =>
    IO.println s!"ffmpeg not available ({e}); animated SVG still available"
