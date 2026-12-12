# 第 19 章：數學動畫（`sci/anim/`）

> **對應 Python 套件**：manim。場景（`Scene`）由一組物件
> （`Mobject`：文字、線段、箭頭、圓、矩形、多邊形、函數圖形、點）
> 與一條時間軸（clip 序列）組成；用 builder 風格排動畫：
> 畫出、寫字、淡入、移動、縮放、旋轉、變形、脈衝強調。
> 輸出**動畫 SVG**（SMIL，瀏覽器直接播放、零相依），
> 也可逐幀輸出後用 ffmpeg 編碼 mp4。
>
> **學完能做什麼**：把數學概念做成動畫——畫出三角形、
> 外接正方形逐一出現、方程式寫出來——輸出單檔 SVG
> 貼進網頁，或 mp4 拿去簡報。

> **建置**：`sci/anim/` 已接進 `lakefile.lean`（`lean_lib Anim`），
> 在 leanai 根目錄 `lake build Anim` 後即可 `import Anim`。
> 注意 `import Leanai` 目前**不含** Anim，要另外 `import Anim`。
> 測試在 `sci/anim/tests/AnimCheck.lean`（36 項），範例在
> `sci/anim/examples/Pythagoras.lean`（產物 `pythagoras.svg`、
> `pythagoras.mp4` 已附在範例目錄，可直接打開看）：
>
> ```bash
> lake build Anim
> lake env lean --run sci/anim/tests/AnimCheck.lean
> lake env lean --run sci/anim/examples/Pythagoras.lean
> ```

## 核心概念：物件 + 時間軸

直覺：manim 的模型是「舞台上有物件，你依序下指令：
`play(Create(tri))`、`play(Write(title))`、`wait()`」。
leanai 照這個模型，但全部是純函數資料：

- **座標是數學座標**（y 向上），預設畫面 x ∈ [-8, 8]、
  y ∈ [-4.5, 4.5]、1280×720、黑底；渲染時才映射到 SVG 像素。
  `Scene` 的 `widthPx/heightPx/xMin/xMax/yMin/yMax/background`
  都可改。
- **物件先宣告、動畫後排程**：`Scene.empty |>.add m1 |>.add m2`
  把物件放上舞台（每個物件有名字），再用
  `|>.play (create "tri" 1.5)` 依序排 clip（名字、種類、秒數）。
  `playAll #[...]` 平行播放，`wait 秒` 停頓。
  有 intro 動畫（create/write/fadeIn）的物件在輪到它之前隱藏。
- **緩動**預設 smooth（smoothstep），另有 linear、rushInto
  （ease-in）、rushFrom（ease-out）、thereAndBack。
- **雙管線輸出**：`renderSvg` 單檔動畫 SVG（SMIL
  `<animate>`/`<animateTransform>`），瀏覽器直接播；
  `renderFrameSvg scene t` 取樣時刻 t 的靜態幀，
  `writeFrames` 逐幀輸出後 ffmpeg 編 mp4。
  `sample scene t` 則在 Lean 裡直接問「t 秒時每個物件的
  位置/透明度/畫出比例」，語意與 SMIL 一致，方便寫測試。

誠實限制：文字寬度以 ASCII 0.6 / CJK 1.0 字級近似
（無字型度量），置中與 write 揭示範圍是近似值，字型用
系統 sans-serif；morph 只支援多邊形/折線點集插值
（弧長重取樣 64 點），其他形狀 `transformTo` 退化為
indicate；無 LaTeX 公式排版（用 Unicode 上標如 a² 代替）、
無 3D、無相機移動；mp4 需要編入 librsvg 的 ffmpeg
（動畫 SVG 本身不需要）。

## 19.1 第一個場景

```lean
import Anim
open Anim

def scene : Scene :=
  Scene.empty
    |>.add ((Mobject.polygon "tri" #[⟨0,0⟩, ⟨3,0⟩, ⟨0,4⟩]).styled Palette.blue "none")
    |>.add ((Mobject.text "title" "Pythagoras" ⟨0, 3.5⟩ 0.6).styled Palette.white Palette.white)
    |>.add ((Mobject.circle "c" ⟨4, 0⟩ 1.0).styled Palette.gold "none")
    |>.play (create "tri" 1.5)
    |>.play (write "title" 1.0)
    |>.playAll #[fadeIn "c" 0.8, indicate "tri" 0.8]
    |>.wait 1.0

def main : IO Unit := do
  IO.println s!"duration={fmt scene.duration}s objects={scene.objects.size} clips={scene.clips.size}"
  let svg := renderSvg scene
  IO.println s!"svgChars={svg.length} animateTags={(svg.splitOn "<animate").length - 1}"
  IO.FS.writeFile "tri.svg" svg
  for (m, st) in sample scene 0.75 do
    IO.println s!"{m.name}: opacity={fmt st.opacity} drawFrac={fmt st.drawFrac}"
```

預期輸出（實際執行結果）：

```
duration=4.3s objects=3 clips=4
svgChars=2100 animateTags=6
tri: opacity=1 drawFrac=0.5
title: opacity=0 drawFrac=0
c: opacity=0 drawFrac=0
```

總時長 = 1.5 + 1.0 + 0.8（平行取最長）+ 1.0 = 4.3 秒。
t=0.75 秒時三角形畫出一半（`drawFrac=0.5`，create 是
描邊畫出效果），標題與圓還沒輪到、透明度 0。
用瀏覽器打開 `tri.svg` 就會播放。

物件建構子：`Mobject.text name s pos (size := 0.5)`、
`line/arrow name a b`、`circle name center radius`、
`rect name corner w h`（corner 為左下角）、
`polygon/polyline name pts`、`dot name pos`、
`plot name f x0 x1 (n := 200)`（函數取樣折線）。
`.styled stroke fill` 設描邊/填充色（CSS 色碼字串，
`"none"` 表示不填），`Palette` 是 manim 色票
（`blue/teal/green/yellow/gold/red/purple/pink/white/grey`）。
`Anim.axes` 產生座標軸物件組，配合 `plot` 畫函數圖。

## 19.2 動畫種類

每個動畫是 `(目標名字, ClipKind, 秒數)`，有現成函數：

| 動畫 | 效果 |
|---|---|
| `create target dur` | 描邊畫出（文字則等同 write） |
| `write target dur` | 文字逐字揭示（非文字等同 create） |
| `fadeIn/fadeOut target dur` | 淡入/淡出 |
| `shift target d dur` | 相對位移 `d : Vec2` |
| `moveTo target p dur` | 中心移到絕對位置 p |
| `scaleTo target s dur` | 縮放到 s 倍（絕對） |
| `rotateBy target angle dur` | 繞中心旋轉 angle 弧度（相對） |
| `transformTo target dest dur` | morph 成 dest（多邊形/折線點集插值） |
| `indicate target dur` | 脈衝放大 1.15 倍再回來（預設 0.8 秒） |

排程：`scene.play item` 串聯、`scene.playAll #[...]` 平行、
`scene.wait dur` 停頓、`scene.duration` 總時長。
緩動在 `Clip` 的 `easing` 欄位（builder 預設 smooth）。

## 19.3 完整範例：畢氏定理

`sci/anim/examples/Pythagoras.lean` 是驗收範例，約 14 秒：
標題 write → 3-4-5 三角形 create → 邊長標籤淡入 →
三個外接正方形平行 create → 面積 9/16/25 →
方程式 a²+b²=c² → 9+16=25 → indicate 強調 → 結論。
骨架節錄：

```lean
def scene : Scene :=
  let tri := (Mobject.polygon "tri" #[A, B, C]).styled Palette.white "#1c1c1c"
    |>.withFillOpacity 1.0
  let sqC := (Mobject.polygon "sqC"      -- 斜邊（c=5）外側正方形
    #[B, C, ⟨C.x + 3.4, C.y + 2.55⟩, ⟨B.x + 3.4, B.y + 2.55⟩])
    |>.styled Palette.gold Palette.gold
  -- ... 其餘物件 ...
  Scene.empty
    |>.add tri |>.add sqC |>.add title -- ... 全部 add ...
    |>.play (write "title" 1.2)
    |>.wait 0.3
    |>.play (create "tri" 1.5)
    |>.playAll #[create "sqA" 1.6, create "sqB" 1.6, create "sqC" 1.6]
    |>.play (write "eq" 1.2)
    |>.play (indicate "sqC" 0.8)
    |>.wait 1.5
```

執行會寫出動畫 SVG，並逐幀輸出後嘗試以 ffmpeg 編 mp4
（ffmpeg 不可用或無 librsvg 時保留 SVG 並說明）：

```bash
lake env lean --run sci/anim/examples/Pythagoras.lean
# scene duration: 14.1s, objects: 15, clips: 17
# wrote sci/anim/examples/pythagoras.svg
# wrote ... frames to /tmp/pythagoras-frames
# wrote sci/anim/examples/pythagoras.mp4
```

自己編 mp4 的指令（需要編入 librsvg 的 ffmpeg；
macOS Homebrew 版通常有但不保證）：

```bash
ffmpeg -framerate 30 -i frame%04d.svg -c:v libx264 -pix_fmt yuv420p out.mp4
```

## 常用 API 表

| 用途 | API | 說明 |
|---|---|---|
| 場景 | `Scene.empty`、`.add m`、`.addAll ms` | 物件以名字識別 |
| 排程 | `.play item`、`.playAll #[...]`、`.wait dur`、`.duration` | 串聯/平行/停頓/總時長 |
| 物件 | `Mobject.text/line/arrow/circle/rect/polygon/polyline/dot/plot` | 數學座標、y 向上 |
| 樣式 | `m.styled stroke fill`、`withStrokeWidth`、`withFillOpacity` | CSS 色碼、`"none"` 不填 |
| 色票 | `Palette.blue/teal/green/yellow/gold/red/purple/pink/white/grey` | manim 風格 |
| 座標軸 | `Anim.axes pfx x0 x1 y0 y1` | 回傳物件組，配合 `plot` |
| 動畫 | `create/write/fadeIn/fadeOut/shift/moveTo/scaleTo/rotateBy/transformTo/indicate` | `(名字, ClipKind, 秒數)` |
| 緩動 | `Easing.linear/smooth/rushInto/rushFrom/thereAndBack` | 預設 smooth |
| 輸出 SVG | `renderSvg scene : String` | SMIL 動畫，瀏覽器直接播 |
| 靜態幀 | `renderFrameSvg scene t`、`writeFrames scene dir (fps := 30)` | 逐幀 → ffmpeg 編 mp4 |
| 取樣 | `sample scene t`、`sampleObject scene m t` | 位置/透明度/drawFrac，寫測試用 |
| 畫面設定 | `Scene` 欄位 `widthPx/heightPx/xMin/xMax/yMin/yMax/background` | 預設 1280×720、黑底 |

## 練習

1. **函數圖形**：用 `Anim.axes` + `Mobject.plot` 畫
   sin 曲線，create 畫出後 indicate 強調。
   提示：`plot "sin" Float.sin (-6) 6`；axes 回傳多個物件，
   用 `addAll`。
2. **morph**：三角形 `transformTo` 正方形再變回來，
   觀察點集插值。提示：兩者都是 polygon 才能 morph；
   換成 circle 看退化成 indicate 的效果。
3. **改範例**：把畢氏定理範例的三角形改成 5-12-13，
   面積與方程式同步改，重新輸出 SVG 在瀏覽器看。
   提示：頂點 A/B/C 與正方形偏移量都要跟著縮放。

## 下一步

- 上一章：[18-notebook.md](18-notebook.md)
- 下一章：[20-llm.md](20-llm.md)——LLM 推論
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
