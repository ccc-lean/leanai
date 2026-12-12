/-!
# Anim.Scene — manim 式數學動畫（純 Lean）

場景（Scene）由一組 Mobject（文字、線段、箭頭、圓、矩形、多邊形、
函數圖形、點）與一條時間軸（Clip 序列）組成。動畫以 builder 風格組裝：

```lean
def scene : Scene :=
  Scene.empty
    |>.add (Mobject.polygon "tri" #[⟨0,0⟩, ⟨3,0⟩, ⟨0,4⟩] |>.styled "#58C4DD" "none")
    |>.add (Mobject.text "title" "Pythagoras" ⟨0, 3.5⟩ 0.6)
    |>.play (create "tri" 1.5)
    |>.play (write "title" 1.0)
    |>.wait 1.0
    |>.play (indicate "tri" 0.8)
```

座標系為數學座標（y 向上），渲染時映射到 SVG 像素座標。

## 渲染管線

* `renderSvg`：單檔動畫 SVG（SMIL `<animate>` / `<animateTransform>`），
  瀏覽器（Chrome/Firefox/Safari）直接播放，零相依。
* `renderFrameSvg scene t`：取樣時刻 t 的靜態 SVG 幀；
  逐幀輸出後可用 ffmpeg（librsvg 解碼）編碼成 mp4/gif：
  `ffmpeg -framerate 30 -i frame%04d.svg -c:v libx264 -pix_fmt yuv420p out.mp4`
  （需要編入 librsvg 的 ffmpeg；VM 內的 ffmpeg 8.1.2 已確認可用，
  macOS Homebrew 版通常亦然，但不保證。動畫 SVG 本身不需要 ffmpeg。）

## 誠實限制

* 文字寬度以 ASCII 0.6 / CJK 1.0 字級近似（無字型度量），置中與 write
  揭示範圍因此是近似值。
* morph（transform）只支援多邊形/折線的點集插值（弧長重取樣到同點數）；
  其他形狀請用 fadeOut+fadeIn 或 shift/scale 組合。
* SMIL 與 `sample` 取樣語意一致到「每個 clip 線性內插其屬性」；
  indicate 的脈衝在兩者皆為 there-and-back。
-/

namespace Anim

def pi : Float := 3.141592653589793

/-- 二維向量（數學座標）。 -/
structure Vec2 where
  x : Float
  y : Float
deriving Inhabited, Repr

namespace Vec2
def add (a b : Vec2) : Vec2 := ⟨a.x + b.x, a.y + b.y⟩
def sub (a b : Vec2) : Vec2 := ⟨a.x - b.x, a.y - b.y⟩
def scale (s : Float) (a : Vec2) : Vec2 := ⟨s * a.x, s * a.y⟩
def lerp (a b : Vec2) (t : Float) : Vec2 :=
  ⟨a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t⟩
def dist (a b : Vec2) : Float :=
  let d := a.sub b; Float.sqrt (d.x * d.x + d.y * d.y)
instance : Add Vec2 := ⟨add⟩
instance : Sub Vec2 := ⟨sub⟩
end Vec2

/-- 顏色以 CSS 色碼字串表示（"#58C4DD"、"white"、"none"）。 -/
abbrev Color := String

-- manim 風格常用色。
namespace Palette
def blue : Color := "#58C4DD"
def teal : Color := "#5CD0B3"
def green : Color := "#83C167"
def yellow : Color := "#FFFF00"
def gold : Color := "#F0AC5F"
def red : Color := "#FC6255"
def purple : Color := "#9A72AC"
def pink : Color := "#D147BD"
def white : Color := "#FFFFFF"
def grey : Color := "#BBBBBB"
def darkGrey : Color := "#444444"
end Palette

/-- Mobject 的幾何形狀（數學座標）。 -/
inductive Shape where
  | text (s : String) (pos : Vec2) (size : Float)
  | line (a b : Vec2)
  | arrow (a b : Vec2)
  | circle (center : Vec2) (radius : Float)
  | rect (corner : Vec2) (w h : Float)          -- corner 為左下角
  | polygon (pts : Array Vec2)
  | polyline (pts : Array Vec2)
  | dot (pos : Vec2) (radius : Float)
deriving Inhabited

/-- 一個可動畫的物件。`name` 為時間軸 clip 引用的識別名（重複時後者優先）。 -/
structure Mobject where
  name : String
  shape : Shape
  stroke : Color := Palette.white
  fill : Color := "none"
  strokeWidth : Float := 4.0        -- SVG 像素
  fillOpacity : Float := 0.35       -- fill ≠ "none" 時的填充不透明度
  opacity : Float := 1.0            -- 初始不透明度（動畫可覆寫）
deriving Inhabited

namespace Mobject

def text (name s : String) (pos : Vec2) (size : Float := 0.5) : Mobject :=
  { name, shape := .text s pos size, fill := Palette.white }

def line (name : String) (a b : Vec2) : Mobject :=
  { name, shape := .line a b }

def arrow (name : String) (a b : Vec2) : Mobject :=
  { name, shape := .arrow a b, fill := Palette.white }

def circle (name : String) (center : Vec2) (radius : Float) : Mobject :=
  { name, shape := .circle center radius }

def rect (name : String) (corner : Vec2) (w h : Float) : Mobject :=
  { name, shape := .rect corner w h }

def polygon (name : String) (pts : Array Vec2) : Mobject :=
  { name, shape := .polygon pts }

def polyline (name : String) (pts : Array Vec2) : Mobject :=
  { name, shape := .polyline pts }

def dot (name : String) (pos : Vec2) (radius : Float := 0.08) : Mobject :=
  { name, shape := .dot pos radius, fill := Palette.white, stroke := "none" }

/-- 函數圖形：x ∈ [x0, x1] 取樣 n 點的折線。 -/
def plot (name : String) (f : Float → Float) (x0 x1 : Float) (n : Nat := 200) : Mobject :=
  let pts := (List.range (n + 1)).map (fun i =>
    let x := x0 + (x1 - x0) * i.toFloat / n.toFloat
    (⟨x, f x⟩ : Vec2)) |>.toArray
  { name, shape := .polyline pts }

/-- 設定描邊/填充色。 -/
def styled (m : Mobject) (stroke fill : Color) : Mobject :=
  { m with stroke, fill }

def withStrokeWidth (m : Mobject) (w : Float) : Mobject :=
  { m with strokeWidth := w }

def withFillOpacity (m : Mobject) (o : Float) : Mobject :=
  { m with fillOpacity := o }

/-- 形狀中心（scale/rotate 的樞紐；近似包圍盒中心）。 -/
def center (m : Mobject) : Vec2 :=
  match m.shape with
  | .text _ pos _ => pos
  | .line a b => a.lerp b 0.5
  | .arrow a b => a.lerp b 0.5
  | .circle c _ => c
  | .rect corner w h => ⟨corner.x + w / 2, corner.y + h / 2⟩
  | .polygon pts | .polyline pts =>
    if pts.isEmpty then ⟨0, 0⟩
    else
      let s := pts.foldl (fun acc p => acc + p) ⟨0, 0⟩
      ⟨s.x / pts.size.toFloat, s.y / pts.size.toFloat⟩
  | .dot pos _ => pos

/-- 文字寬度近似（數學單位）：ASCII 約 0.6 字級、CJK 約 1.0 字級。 -/
def textWidth (s : String) (size : Float) : Float :=
  size * s.foldl (fun acc c => acc + if c.toNat > 0x2E7F then 1.0 else 0.6) 0.0

end Mobject

/-- 座標軸（含刻度與數字標籤）產生一組 Mobject，name 以 prefix 開頭。
    呼叫端逐一 add，並可用 fadeIn prefix 逐個或整組（同前綴需逐一 clip）。 -/
def axes (pfx : String) (x0 x1 y0 y1 : Float)
    (xStep yStep : Float := 1.0) (col : Color := Palette.grey) : Array Mobject := Id.run do
  let mut out : Array Mobject := #[]
  out := out.push ((Mobject.arrow s!"{pfx}-xaxis" ⟨x0, 0⟩ ⟨x1, 0⟩).styled col col)
  out := out.push ((Mobject.arrow s!"{pfx}-yaxis" ⟨0, y0⟩ ⟨0, y1⟩).styled col col)
  let mut x := xStep
  let mut i := 0
  while x < x1 do
    out := out.push ((Mobject.line s!"{pfx}-xt{i}" ⟨x, -0.08⟩ ⟨x, 0.08⟩).styled col "none")
    out := out.push ((Mobject.text s!"{pfx}-xl{i}" (toString x.toInt64) ⟨x, -0.32⟩ 0.28).styled col col)
    x := x + xStep; i := i + 1
  let mut y := yStep
  let mut j := 0
  while y < y1 do
    out := out.push ((Mobject.line s!"{pfx}-yt{j}" ⟨-0.08, y⟩ ⟨0.08, y⟩).styled col "none")
    out := out.push ((Mobject.text s!"{pfx}-yl{j}" (toString y.toInt64) ⟨-0.32, y⟩ 0.28).styled col col)
    y := y + yStep; j := j + 1
  return out

/-! ## 緩動函數 -/

inductive Easing where
  | linear | smooth | rushInto | rushFrom | thereAndBack
deriving Inhabited, DecidableEq, Repr

def Easing.apply : Easing → Float → Float
  | .linear, t => t
  | .smooth, t => t * t * (3 - 2 * t)               -- smoothstep
  | .rushInto, t => t * t                           -- ease-in
  | .rushFrom, t => 1 - (1 - t) * (1 - t)           -- ease-out
  | .thereAndBack, t => if t < 0.5 then 2 * t else 2 - 2 * t

/-! ## 時間軸 -/

/-- clip 動畫的屬性種類。 -/
inductive ClipKind where
  | fadeIn
  | fadeOut
  | create          -- 描邊畫出（drawFrac 0→1）；文字則等同 write
  | write           -- 文字揭示（clip 寬度）；非文字等同 create
  | shift (d : Vec2)              -- 位移 d（相對）
  | moveTo (target : Vec2)        -- 中心移到 target（絕對，含既有位移）
  | scaleTo (s : Float)           -- 縮放到 s（絕對）
  | rotateBy (angle : Float)      -- 旋轉 angle 弧度（相對，繞中心）
  | morphTo (pts : Array Vec2)    -- 多邊形/折線點集變形
  | indicate                      -- 脈衝放大 1.15 倍再回來
deriving Inhabited

/-- 時間軸上的一段動畫。 -/
structure Clip where
  target : String
  kind : ClipKind
  start : Float
  dur : Float
  easing : Easing := .smooth
deriving Inhabited

/-- 場景：物件 + 時間軸 + 畫面設定。builder 的 cursor 為下一個 clip 的開始時刻。 -/
structure Scene where
  objects : Array Mobject := #[]
  clips : Array Clip := #[]
  cursor : Float := 0.0
  widthPx : Nat := 1280
  heightPx : Nat := 720
  xMin : Float := -8.0
  xMax : Float := 8.0
  yMin : Float := -4.5
  yMax : Float := 4.5
  background : Color := "#000000"
deriving Inhabited

namespace Scene

def empty : Scene := {}

def add (sc : Scene) (m : Mobject) : Scene :=
  { sc with objects := sc.objects.push m }

def addAll (sc : Scene) (ms : Array Mobject) : Scene :=
  ms.foldl add sc

/-- 在 cursor 處播放一個 clip，cursor 前進 dur。 -/
def playClip (sc : Scene) (target : String) (kind : ClipKind) (dur : Float)
    (easing : Easing := .smooth) : Scene :=
  { sc with
    clips := sc.clips.push { target, kind, start := sc.cursor, dur, easing }
    cursor := sc.cursor + dur }

/-- 同時播放多個 clip（同起點），cursor 前進最長者。 -/
def playAll (sc : Scene) (items : Array (String × ClipKind × Float)) : Scene :=
  let maxDur := items.foldl (fun acc it => max acc it.2.2) 0.0
  let clips := items.foldl (fun acc it =>
    acc.push { target := it.1, kind := it.2.1, start := sc.cursor, dur := it.2.2 }) sc.clips
  { sc with clips, cursor := sc.cursor + maxDur }

def wait (sc : Scene) (dur : Float) : Scene :=
  { sc with cursor := sc.cursor + dur }

/-- 總時長（秒）。 -/
def duration (sc : Scene) : Float := sc.cursor

def findObject (sc : Scene) (name : String) : Option Mobject :=
  sc.objects.reverse.find? (·.name == name)

end Scene

/-! ## 動畫建構子（manim 風格命名） -/

def fadeIn (target : String) (dur : Float := 1.0) : String × ClipKind × Float :=
  (target, .fadeIn, dur)
def fadeOut (target : String) (dur : Float := 1.0) : String × ClipKind × Float :=
  (target, .fadeOut, dur)
def create (target : String) (dur : Float := 1.0) : String × ClipKind × Float :=
  (target, .create, dur)
def write (target : String) (dur : Float := 1.0) : String × ClipKind × Float :=
  (target, .write, dur)
def shift (target : String) (d : Vec2) (dur : Float := 1.0) : String × ClipKind × Float :=
  (target, .shift d, dur)
def moveTo (target : String) (p : Vec2) (dur : Float := 1.0) : String × ClipKind × Float :=
  (target, .moveTo p, dur)
def scaleTo (target : String) (s : Float) (dur : Float := 1.0) : String × ClipKind × Float :=
  (target, .scaleTo s, dur)
def rotateBy (target : String) (angle : Float) (dur : Float := 1.0) : String × ClipKind × Float :=
  (target, .rotateBy angle, dur)
def indicate (target : String) (dur : Float := 0.8) : String × ClipKind × Float :=
  (target, .indicate, dur)

/-- 變形到目標多邊形/折線的點集（取目標 Mobject 的點）。 -/
def transformTo (target : String) (dest : Mobject) (dur : Float := 1.5) :
    String × ClipKind × Float :=
  match dest.shape with
  | .polygon pts => (target, .morphTo pts, dur)
  | .polyline pts => (target, .morphTo pts, dur)
  | _ => (target, .indicate, dur)  -- 非點集形狀退化為 indicate（文件明示）

namespace Scene
/-- 播放單一動畫（配合上方建構子）：`sc.play (create "tri" 1.5)`。 -/
def play (sc : Scene) (item : String × ClipKind × Float) : Scene :=
  sc.playClip item.1 item.2.1 item.2.2
end Scene

/-! ## 取樣：時刻 t 的物件狀態 -/

/-- 物件在某時刻的渲染狀態。 -/
structure MState where
  offset : Vec2 := ⟨0, 0⟩
  scale : Float := 1.0
  rot : Float := 0.0
  opacity : Float := 1.0
  drawFrac : Float := 1.0
  points : Option (Array Vec2) := none   -- morph 覆寫點集
deriving Inhabited

/-- 弧長重取樣點集到 n 點（closed=true 時首尾相連）。 -/
def resample (pts : Array Vec2) (n : Nat) (closed : Bool) : Array Vec2 := Id.run do
  if pts.size < 2 || n == 0 then return pts
  let segs : Array (Vec2 × Vec2) :=
    (List.range (pts.size - 1)).map (fun i => (pts[i]!, pts[i+1]!)) |>.toArray
  let segs := if closed then segs.push (pts[pts.size - 1]!, pts[0]!) else segs
  let lens := segs.map (fun s => s.1.dist s.2)
  let total := lens.foldl (· + ·) 0.0
  if total == 0 then return Array.replicate n pts[0]!
  let mut out : Array Vec2 := #[]
  for i in List.range n do
    let target := total * i.toFloat / n.toFloat
    let mut acc := 0.0
    let mut p := pts[0]!
    for j in List.range segs.size do
      let l := lens[j]!
      if acc + l >= target then
        let f := if l == 0 then 0 else (target - acc) / l
        p := segs[j]!.1.lerp segs[j]!.2 f
        break
      acc := acc + l
      p := segs[j]!.2
    out := out.push p
  return out

/-- morph 用的正規化點數。 -/
def morphPoints : Nat := 64

private def shapePoints (m : Mobject) : Option (Array Vec2 × Bool) :=
  match m.shape with
  | .polygon pts => some (pts, true)
  | .polyline pts => some (pts, false)
  | _ => none

/-- 計算物件在時刻 t 的狀態：依序套用所有針對它的 clip（未開始者不套用，
    進行中者以 easing 內插，已結束者套用終值）。 -/
def sampleObject (sc : Scene) (m : Mobject) (t : Float) : MState := Id.run do
  let mut st : MState := { opacity := m.opacity }
  -- 物件若有任何「出現型」clip（fadeIn/create/write），初始隱藏
  let hasIntro := sc.clips.any (fun c => c.target == m.name &&
    match c.kind with | .fadeIn | .create | .write => true | _ => false)
  if hasIntro then st := { st with opacity := 0, drawFrac := 0 }
  for c in sc.clips do
    if c.target != m.name || t < c.start then continue
    let raw := if c.dur <= 0 then 1.0 else min 1.0 ((t - c.start) / c.dur)
    let e := c.easing.apply raw
    match c.kind with
    | .fadeIn => st := { st with opacity := e, drawFrac := 1 }
    | .fadeOut => st := { st with opacity := 1 - e }
    | .create | .write => st := { st with opacity := 1, drawFrac := e }
    | .shift d =>
      -- 相對位移：以 clip 開始前的 offset 為基準需重算；此處以累積方式近似：
      -- 進行中套用 e*d、結束後套用 d。重複取樣同一 t 結果一致（純函數）。
      st := { st with offset := st.offset + Vec2.scale e d }
    | .moveTo target =>
      let base := m.center + st.offset
      st := { st with offset := st.offset + Vec2.scale e (target - base) }
    | .scaleTo s => st := { st with scale := st.scale + (s - st.scale) * e }
    | .rotateBy a => st := { st with rot := st.rot + a * e }
    | .morphTo destPts =>
      match shapePoints m with
      | some (srcPts, closed) =>
        let src := st.points.getD (resample srcPts morphPoints closed)
        let dst := resample destPts morphPoints closed
        let pts := (List.range morphPoints).map (fun i =>
          src[i]!.lerp dst[i]! e) |>.toArray
        st := { st with points := some pts, opacity := 1, drawFrac := 1 }
      | none => pure ()
    | .indicate =>
      let pulse := 1 + 0.15 * Easing.thereAndBack.apply raw
      st := { st with scale := st.scale * pulse }
  return st

/-- 取樣整個場景在時刻 t 的所有物件狀態。 -/
def sample (sc : Scene) (t : Float) : Array (Mobject × MState) :=
  sc.objects.map (fun m => (m, sampleObject sc m t))

/-! ## SVG 渲染 -/

/-- Float 格式化：3 位小數去尾零。 -/
def fmt (x : Float) : String :=
  let neg := x < 0
  let ax := if neg then -x else x
  let scaled := (ax * 1000 + 0.5).floor
  let intPart := (scaled / 1000).floor
  let frac := (scaled - intPart * 1000).toUInt64.toNat
  let fracStr :=
    if frac == 0 then ""
    else
      let digits := (toString (1000 + frac)).toList.drop 1
      let trimmed := (digits.reverse.dropWhile (· == '0')).reverse
      "." ++ String.ofList trimmed
  (if neg && scaled != 0 then "-" else "") ++ toString intPart.toUInt64.toNat ++ fracStr

def xmlEscape (s : String) : String :=
  s.foldl (fun acc c => acc ++ match c with
    | '&' => "&amp;" | '<' => "&lt;" | '>' => "&gt;"
    | '"' => "&quot;" | _ => String.singleton c) ""

/-- 數學座標 → SVG 像素座標。 -/
structure Viewport where
  sx : Float  -- 每數學單位像素（x）
  sy : Float
  ox : Float  -- 原點像素位置
  oy : Float

def Scene.viewport (sc : Scene) : Viewport :=
  let sx := sc.widthPx.toFloat / (sc.xMax - sc.xMin)
  let sy := sc.heightPx.toFloat / (sc.yMax - sc.yMin)
  { sx, sy, ox := -sc.xMin * sx, oy := sc.yMax * sy }

def Viewport.px (vp : Viewport) (p : Vec2) : Vec2 :=
  ⟨vp.ox + p.x * vp.sx, vp.oy - p.y * vp.sy⟩

/-- 形狀的 SVG 元素（不含 transform/opacity 包裝；extra 為額外屬性，
    inner 為子元素如 SMIL animate）。ptsOverride 為 morph 點集。 -/
def shapeSvg (vp : Viewport) (m : Mobject) (ptsOverride : Option (Array Vec2))
    (extra : String) (inner : String) : String :=
  let sw := fmt m.strokeWidth
  let common := s!" stroke=\"{m.stroke}\" stroke-width=\"{sw}\" stroke-linecap=\"round\" stroke-linejoin=\"round\"{extra}"
  let fillAttr := if m.fill == "none" then " fill=\"none\""
    else s!" fill=\"{m.fill}\" fill-opacity=\"{fmt m.fillOpacity}\""
  match m.shape with
  | .text s pos size =>
    let p := vp.px pos
    s!"<text x=\"{fmt p.x}\" y=\"{fmt p.y}\" font-family=\"sans-serif\" font-size=\"{fmt (size * vp.sy)}\" fill=\"{m.fill}\" text-anchor=\"middle\" dominant-baseline=\"central\"{extra}>{xmlEscape s}{inner}</text>"
  | .line a b =>
    let pa := vp.px a; let pb := vp.px b
    s!"<line x1=\"{fmt pa.x}\" y1=\"{fmt pa.y}\" x2=\"{fmt pb.x}\" y2=\"{fmt pb.y}\"{common} pathLength=\"100\">{inner}</line>"
  | .arrow a b =>
    let pa := vp.px a; let pb := vp.px b
    let ang := Float.atan2 (pb.y - pa.y) (pb.x - pa.x)
    let hl := 14.0
    let p1 : Vec2 := ⟨pb.x - hl * Float.cos (ang - 0.42), pb.y - hl * Float.sin (ang - 0.42)⟩
    let p2 : Vec2 := ⟨pb.x - hl * Float.cos (ang + 0.42), pb.y - hl * Float.sin (ang + 0.42)⟩
    s!"<g{extra}><line x1=\"{fmt pa.x}\" y1=\"{fmt pa.y}\" x2=\"{fmt pb.x}\" y2=\"{fmt pb.y}\"{common} pathLength=\"100\"/>"
      ++ s!"<polygon points=\"{fmt pb.x},{fmt pb.y} {fmt p1.x},{fmt p1.y} {fmt p2.x},{fmt p2.y}\" fill=\"{m.fill}\"/>{inner}</g>"
  | .circle c r =>
    let p := vp.px c
    s!"<circle cx=\"{fmt p.x}\" cy=\"{fmt p.y}\" r=\"{fmt (r * vp.sx)}\"{common}{fillAttr} pathLength=\"100\">{inner}</circle>"
  | .rect corner w h =>
    let tl := vp.px ⟨corner.x, corner.y + h⟩
    s!"<rect x=\"{fmt tl.x}\" y=\"{fmt tl.y}\" width=\"{fmt (w * vp.sx)}\" height=\"{fmt (h * vp.sy)}\"{common}{fillAttr} pathLength=\"100\">{inner}</rect>"
  | .polygon pts =>
    let usePts := ptsOverride.getD pts
    let ps := String.intercalate " " (usePts.map (fun p =>
      let q := vp.px p; s!"{fmt q.x},{fmt q.y}")).toList
    s!"<polygon points=\"{ps}\"{common}{fillAttr} pathLength=\"100\">{inner}</polygon>"
  | .polyline pts =>
    let usePts := ptsOverride.getD pts
    let ps := String.intercalate " " (usePts.map (fun p =>
      let q := vp.px p; s!"{fmt q.x},{fmt q.y}")).toList
    s!"<polyline points=\"{ps}\" fill=\"none\"{common} pathLength=\"100\">{inner}</polyline>"
  | .dot pos r =>
    let p := vp.px pos
    s!"<circle cx=\"{fmt p.x}\" cy=\"{fmt p.y}\" r=\"{fmt (r * vp.sx)}\" fill=\"{m.fill}\"{extra}>{inner}</circle>"

/-- 以狀態包裝形狀：translate(offset) → rotate → scale（繞中心），opacity，
    drawFrac 以 stroke-dashoffset 表現，文字 write 以 clip 寬度表現。 -/
def objectSvg (sc : Scene) (m : Mobject) (st : MState) (clipId : String) : String :=
  let vp := sc.viewport
  let c := vp.px m.center
  let offPx : Vec2 := ⟨st.offset.x * vp.sx, -st.offset.y * vp.sy⟩
  let deg := st.rot * 180 / pi
  let dash := if st.drawFrac < 1 then
      s!" stroke-dasharray=\"100\" stroke-dashoffset=\"{fmt (100 * (1 - st.drawFrac))}\""
    else ""
  let (extra, clipDef) := match m.shape with
    | .text s pos size =>
      if st.drawFrac < 1 then
        let w := Mobject.textWidth s size * vp.sx
        let p := vp.px pos
        (s!" clip-path=\"url(#{clipId})\"",
         s!"<clipPath id=\"{clipId}\"><rect x=\"{fmt (p.x - w / 2)}\" y=\"{fmt (p.y - size * vp.sy)}\" width=\"{fmt (w * st.drawFrac)}\" height=\"{fmt (2 * size * vp.sy)}\"/></clipPath>")
      else ("", "")
    | _ => (dash, "")
  clipDef
    ++ s!"<g opacity=\"{fmt st.opacity}\" transform=\"translate({fmt offPx.x} {fmt offPx.y})\">"
    ++ s!"<g transform=\"rotate({fmt deg} {fmt c.x} {fmt c.y})\">"
    ++ s!"<g transform=\"translate({fmt c.x} {fmt c.y}) scale({fmt st.scale}) translate({fmt (-c.x)} {fmt (-c.y)})\">"
    ++ shapeSvg vp m st.points extra ""
    ++ "</g></g></g>"

private def svgHeader (sc : Scene) : String :=
  s!"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{sc.widthPx}\" height=\"{sc.heightPx}\" viewBox=\"0 0 {sc.widthPx} {sc.heightPx}\">\n"
    ++ s!"<rect width=\"{sc.widthPx}\" height=\"{sc.heightPx}\" fill=\"{sc.background}\"/>\n"

/-- 靜態幀 SVG（時刻 t 取樣）。 -/
def renderFrameSvg (sc : Scene) (t : Float) : String := Id.run do
  let mut out := svgHeader sc
  let mut i := 0
  for (m, st) in sample sc t do
    if st.opacity > 0.001 then
      out := out ++ objectSvg sc m st s!"clip{i}" ++ "\n"
    i := i + 1
  return out ++ "</svg>\n"

/-! ### 動畫 SVG（SMIL）

每個物件輸出巢狀 `<g>`：translate / rotate / scale 各一層，
clip 轉成對應層的 `<animateTransform>` 或 `<animate>`（opacity、
stroke-dashoffset、points、clip 寬度）。初始屬性為 t=0 狀態，
每個 animate 以 from/to + fill="freeze" 疊加，語意與 sample 一致。
緩動以 calcMode="spline" 近似 smooth（keySplines），linear 用 calcMode="linear"。 -/

private def splineAttrs (e : Easing) : String :=
  match e with
  | .linear => "calcMode=\"linear\""
  | .smooth => "calcMode=\"spline\" keyTimes=\"0;1\" keySplines=\"0.42 0 0.58 1\""
  | .rushInto => "calcMode=\"spline\" keyTimes=\"0;1\" keySplines=\"0.42 0 1 1\""
  | .rushFrom => "calcMode=\"spline\" keyTimes=\"0;1\" keySplines=\"0 0 0.58 1\""
  | .thereAndBack => "calcMode=\"linear\""

private def timing (c : Clip) : String :=
  s!"begin=\"{fmt c.start}s\" dur=\"{fmt c.dur}s\" fill=\"freeze\" {splineAttrs c.easing}"

/-- 物件的動畫 SVG：依 clip 開始時刻逐步推進「基準狀態」產生 from/to。 -/
def objectAnimSvg (sc : Scene) (m : Mobject) (clipId : String) : String := Id.run do
  let vp := sc.viewport
  let c := vp.px m.center
  let myClips := sc.clips.filter (·.target == m.name)
  -- 基準狀態（與 sampleObject 相同推進邏輯，但記錄每段 from/to）
  let mut st : MState := { opacity := m.opacity }
  let hasIntro := myClips.any (fun cl =>
    match cl.kind with | .fadeIn | .create | .write => true | _ => false)
  if hasIntro then st := { st with opacity := 0, drawFrac := 0 }
  let initSt := st
  let mut translateAnims := ""
  let mut rotateAnims := ""
  let mut scaleAnims := ""
  let mut opacityAnims := ""
  let mut dashAnims := ""
  let mut pointsAnims := ""
  let mut clipAnims := ""
  let isText := match m.shape with | .text .. => true | _ => false
  for cl in myClips do
    let tm := timing cl
    match cl.kind with
    | .fadeIn =>
      opacityAnims := opacityAnims ++
        s!"<animate attributeName=\"opacity\" from=\"{fmt st.opacity}\" to=\"1\" {tm}/>"
      st := { st with opacity := 1, drawFrac := 1 }
    | .fadeOut =>
      opacityAnims := opacityAnims ++
        s!"<animate attributeName=\"opacity\" from=\"{fmt st.opacity}\" to=\"0\" {tm}/>"
      st := { st with opacity := 0 }
    | .create | .write =>
      opacityAnims := opacityAnims ++
        s!"<animate attributeName=\"opacity\" from=\"{fmt st.opacity}\" to=\"1\" {tm}/>"
      if isText then
        match m.shape with
        | .text s _ size =>
          let w := Mobject.textWidth s size * vp.sx
          clipAnims := clipAnims ++
            s!"<animate attributeName=\"width\" from=\"{fmt (w * st.drawFrac)}\" to=\"{fmt w}\" {tm}/>"
        | _ => pure ()
      else
        dashAnims := dashAnims ++
          s!"<animate attributeName=\"stroke-dashoffset\" from=\"{fmt (100 * (1 - st.drawFrac))}\" to=\"0\" {tm}/>"
      st := { st with opacity := 1, drawFrac := 1 }
    | .shift d =>
      let fromOff : Vec2 := ⟨st.offset.x * vp.sx, -st.offset.y * vp.sy⟩
      let newOff := st.offset + d
      let toOff : Vec2 := ⟨newOff.x * vp.sx, -newOff.y * vp.sy⟩
      translateAnims := translateAnims ++
        s!"<animateTransform attributeName=\"transform\" type=\"translate\" from=\"{fmt fromOff.x} {fmt fromOff.y}\" to=\"{fmt toOff.x} {fmt toOff.y}\" {tm}/>"
      st := { st with offset := newOff }
    | .moveTo target =>
      let base := m.center + st.offset
      let newOff := st.offset + (target - base)
      let fromOff : Vec2 := ⟨st.offset.x * vp.sx, -st.offset.y * vp.sy⟩
      let toOff : Vec2 := ⟨newOff.x * vp.sx, -newOff.y * vp.sy⟩
      translateAnims := translateAnims ++
        s!"<animateTransform attributeName=\"transform\" type=\"translate\" from=\"{fmt fromOff.x} {fmt fromOff.y}\" to=\"{fmt toOff.x} {fmt toOff.y}\" {tm}/>"
      st := { st with offset := newOff }
    | .scaleTo s =>
      scaleAnims := scaleAnims ++
        s!"<animateTransform attributeName=\"transform\" type=\"scale\" from=\"{fmt st.scale}\" to=\"{fmt s}\" {tm}/>"
      st := { st with scale := s }
    | .rotateBy a =>
      let fromDeg := st.rot * 180 / pi
      let toDeg := (st.rot + a) * 180 / pi
      rotateAnims := rotateAnims ++
        s!"<animateTransform attributeName=\"transform\" type=\"rotate\" from=\"{fmt fromDeg} {fmt c.x} {fmt c.y}\" to=\"{fmt toDeg} {fmt c.x} {fmt c.y}\" {tm}/>"
      st := { st with rot := st.rot + a }
    | .morphTo destPts =>
      match shapePoints m with
      | some (srcPts, closed) =>
        let src := st.points.getD (resample srcPts morphPoints closed)
        let dst := resample destPts morphPoints closed
        let fmtPts := fun (pts : Array Vec2) => String.intercalate " "
          (pts.map (fun p => let q := vp.px p; s!"{fmt q.x},{fmt q.y}")).toList
        pointsAnims := pointsAnims ++
          s!"<animate attributeName=\"points\" from=\"{fmtPts src}\" to=\"{fmtPts dst}\" {tm}/>"
        opacityAnims := opacityAnims ++
          s!"<animate attributeName=\"opacity\" from=\"{fmt st.opacity}\" to=\"1\" {tm}/>"
        st := { st with points := some dst, opacity := 1, drawFrac := 1 }
      | none => pure ()
    | .indicate =>
      let s0 := st.scale
      scaleAnims := scaleAnims ++
        s!"<animateTransform attributeName=\"transform\" type=\"scale\" values=\"{fmt s0};{fmt (s0 * 1.15)};{fmt s0}\" keyTimes=\"0;0.5;1\" begin=\"{fmt cl.start}s\" dur=\"{fmt cl.dur}s\" fill=\"freeze\" calcMode=\"spline\" keySplines=\"0.42 0 0.58 1;0.42 0 0.58 1\"/>"
  -- 初始形狀：morph 物件以重取樣點集呈現，points animate 才有同點數起點
  let initPts := match shapePoints m with
    | some (pts, closed) =>
      if myClips.any (fun cl => match cl.kind with | .morphTo _ => true | _ => false)
      then some (resample pts morphPoints closed) else none
    | none => none
  let dashAttr := if initSt.drawFrac < 1 && !isText then
      " stroke-dasharray=\"100\" stroke-dashoffset=\"100\"" else ""
  let (extra, clipDef) := match m.shape with
    | .text s pos size =>
      if hasIntro then
        let w := Mobject.textWidth s size * vp.sx
        let p := vp.px pos
        (s!" clip-path=\"url(#{clipId})\"",
         s!"<clipPath id=\"{clipId}\"><rect x=\"{fmt (p.x - w / 2)}\" y=\"{fmt (p.y - size * vp.sy)}\" width=\"0\" height=\"{fmt (2 * size * vp.sy)}\">{clipAnims}</rect></clipPath>")
      else ("", "")
    | _ => (dashAttr, "")
  let inner := dashAnims ++ pointsAnims
  return clipDef
    ++ s!"<g opacity=\"{fmt initSt.opacity}\">{opacityAnims}"
    ++ s!"<g>{translateAnims}"
    ++ s!"<g>{rotateAnims}"
    ++ s!"<g transform=\"translate({fmt c.x} {fmt c.y})\">"
    ++ s!"<g>{scaleAnims}"
    ++ s!"<g transform=\"translate({fmt (-c.x)} {fmt (-c.y)})\">"
    ++ shapeSvg vp m initPts extra inner
    ++ "</g></g></g></g></g></g>"

/-- 動畫 SVG（SMIL 單檔）。 -/
def renderSvg (sc : Scene) : String := Id.run do
  let mut out := svgHeader sc
  let mut i := 0
  for m in sc.objects do
    out := out ++ objectAnimSvg sc m s!"clip{i}" ++ "\n"
    i := i + 1
  return out ++ "</svg>\n"

/-- 輸出逐幀 SVG 到目錄（frame0000.svg ...），回傳幀數。
    之後以 ffmpeg（需 librsvg）編碼：
    ffmpeg -framerate 30 -i frame%04d.svg -c:v libx264 -pix_fmt yuv420p out.mp4 -/
def writeFrames (sc : Scene) (dir : String) (fps : Nat := 30) : IO Nat := do
  IO.FS.createDirAll dir
  let n := (sc.duration * fps.toFloat).ceil.toUInt64.toNat + 1
  for i in List.range n do
    let t := i.toFloat / fps.toFloat
    let digits := toString i
    let pad := String.ofList (List.replicate (4 - digits.length) '0')
    IO.FS.writeFile s!"{dir}/frame{pad}{digits}.svg" (renderFrameSvg sc t)
  return n

end Anim
