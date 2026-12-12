namespace RPlot

/-- 點的形狀（對應 R 的 `pch` 子集；Fill 結尾為實心）。 -/
inductive Pch where
  | circle | square | triangleUp | triangleDown | cross | xmark | diamond
  | circleFill | squareFill | triangleFill | diamondFill
deriving Inhabited, Repr, DecidableEq, BEq

/-- R 的 `pch` 編號轉形狀：0 方、1 圓、2 上三角、3 十字、4 叉、5 菱、6 下三角、
    15–18 實心方/圓/三角/菱，其餘為圓。 -/
def pchOfNat (n : Nat) : Pch :=
  match n % 26 with
  | 0 => .square | 2 => .triangleUp | 3 => .cross | 4 => .xmark
  | 5 => .diamond | 6 => .triangleDown
  | 15 => .squareFill | 16 => .circleFill | 17 => .triangleFill
  | 18 => .diamondFill | 19 => .circleFill | 20 => .circleFill
  | _ => .circle


/-- 圖例項目：標籤與樣式（kind = "p" 點、"l" 線）。 -/
structure LegendItem where
  label : String
  kind : String := "l"
  col : String := "black"
  pch : Pch := Pch.circle
  lty : Nat := 1
deriving Inhabited, Repr

/-- 資料座標系中的基本圖形元素。 -/
inductive Prim where
  | point (x y : Float) (col : String) (pch : Pch) (cex : Float)
  | polyline (xs ys : Array Float) (col : String) (lty : Nat) (lwd : Float)
  | rect (x0 x1 y0 y1 : Float) (fill stroke : String)
  | seg (x0 y0 x1 y1 : Float) (col : String) (lty : Nat) (lwd : Float)
  | abline (a b : Float) (col : String) (lty : Nat) (lwd : Float)
  | ablineH (h : Float) (col : String) (lty : Nat) (lwd : Float)
  | ablineV (v : Float) (col : String) (lty : Nat) (lwd : Float)
  | text (x y : Float) (s : String) (col : String)
  | polygon (xs ys : Array Float) (fill stroke : String)
  | arrow (x0 y0 x1 y1 : Float) (col : String)
  deriving Inhabited

/-- 一張圖：標題、軸標籤、圖形元素，以及可選的座標範圍與刻度。 -/
structure Plot where
  main : String := ""
  xlab : String := ""
  ylab : String := ""
  prims : Array Prim := #[]
  xlim : Option (Float × Float) := none
  ylim : Option (Float × Float) := none
  /-- 自訂 x 軸刻度（位置, 標籤）；為空時自動選擇刻度。 -/
  xTicks : Array (Float × String) := #[]
  /-- 自訂 y 軸刻度（位置, 標籤）；為空時自動選擇刻度。 -/
  yTicks : Array (Float × String) := #[]
  /-- 不繪製座標軸（圓餅圖等使用）。 -/
  noAxes : Bool := false
  /-- 圖例（位置關鍵字, 項目），由 `legend` 加入。 -/
  legends : Array (String × Array LegendItem) := #[]
  deriving Inhabited

def fmin (a b : Float) : Float := if b < a then b else a
def fmax (a b : Float) : Float := if b > a then b else a

/-- 能讓刻度落在 1、2、5 × 10^k 的步長，約為 range / n。 -/
def niceUnit (range : Float) (n : Nat) : Float := Id.run do
  let cell := range / n.toFloat
  let base := Float.pow 10 (Float.floor (Float.log10 cell))
  let cands := #[base, 2 * base, 5 * base, 10 * base]
  for c in cands do
    if c >= cell then return c
  return 10 * base

/-- 類似 R 的 `pretty`：在 [lo, hi] 上產生約 n 個整齊的刻度。 -/
def niceTicks (lo0 hi0 : Float) (n : Nat := 5) : Array Float :=
  let flat := hi0 - lo0 < 1e-12
  let lo := if flat then lo0 - 1 else lo0
  let hi := if flat then hi0 + 1 else hi0
  let unit := niceUnit (hi - lo) n
  let s := Float.floor (lo / unit)
  let e := Float.ceil (hi / unit)
  let cnt := (e - s).toUInt64.toNat
  (Array.range (cnt + 1)).map fun i => (s + i.toFloat) * unit

/-- 陣列的最小值與最大值（空陣列回傳 (0, 1)）。 -/
def extent (xs : Array Float) : Float × Float :=
  if xs.size == 0 then (0, 1)
  else (xs.foldl fmin xs[0]!, xs.foldl fmax xs[0]!)

/-! ## 顏色與調色盤（近似 R 的 rainbow / heat.colors / terrain.colors / topo.colors） -/

/-- 單一十六進位字元的數值。 -/
def hexVal (c : Char) : Nat :=
  if c.isDigit then c.toNat - '0'.toNat
  else if 'A' ≤ c && c ≤ 'F' then c.toNat - 'A'.toNat + 10
  else if 'a' ≤ c && c ≤ 'f' then c.toNat - 'a'.toNat + 10
  else 0

/-- 兩位十六進位。 -/
def hex2 (v : Nat) : String :=
  let digits := "0123456789ABCDEF"
  let hi := (min v 255) / 16
  let lo := (min v 255) % 16
  String.ofList [digits.toList[hi]!, digits.toList[lo]!]

/-- 由 RGB（0–255）組出 `#RRGGBB`。 -/
def rgbHex (r g b : Nat) : String := "#" ++ hex2 r ++ hex2 g ++ hex2 b

/-- 解析 `#RRGGBB` 為 0–1 的 RGB。 -/
def hexToRgb (s : String) : Float × Float × Float :=
  let cs := s.toList
  if cs.length < 7 then (0.0, 0.0, 0.0)
  else
    let v (i : Nat) : Nat := hexVal cs[2 * i + 1]! * 16 + hexVal cs[2 * i + 2]!
    ((v 0).toFloat / 255, (v 1).toFloat / 255, (v 2).toFloat / 255)

/-- 兩顏色之間線性插值（t ∈ [0, 1]）。 -/
def lerpColor (t : Float) (c1 c2 : String) : String :=
  let (r1, g1, b1) := hexToRgb c1
  let (r2, g2, b2) := hexToRgb c2
  let mix (a b : Float) : Nat := ((a + (b - a) * t) * 255).round.toUInt64.toNat
  rgbHex (mix r1 r2) (mix g1 g2) (mix b1 b2)

/-- HSL 轉 `#RRGGBB`（h ∈ [0, 360)、s、l ∈ [0, 1]）。 -/
def hslToHex (h s l : Float) : String :=
  let c := (1 - Float.abs (2 * l - 1)) * s
  let hp := h / 60
  let hpm := hp - 2 * Float.floor (hp / 2)
  let x := c * (1 - Float.abs (hpm - 1))
  let rgb1 : Float × Float × Float :=
    if hp < 1 then (c, x, 0.0)
    else if hp < 2 then (x, c, 0.0)
    else if hp < 3 then (0.0, c, x)
    else if hp < 4 then (0.0, x, c)
    else if hp < 5 then (x, 0.0, c)
    else (c, 0.0, x)
  let m := l - c / 2
  let to255 (v : Float) : Nat := ((v + m) * 255).round.toUInt64.toNat
  rgbHex (to255 rgb1.1) (to255 rgb1.2.1) (to255 rgb1.2.2)

/-- 依 stop 端點做線性內插的調色盤（stops 的位置需遞增、首尾為 0 與 1）。 -/
def paletteLerp (n : Nat) (stops : Array (Float × String)) : Array String :=
  if n == 0 then #[]
  else (Array.range n).map fun i =>
    let t := if n == 1 then 0.0 else i.toFloat / (n - 1).toFloat
    let t' := max 0.0 (min t 1.0)
    Id.run do
      let mut idx := 0
      while idx + 1 < stops.size && stops[idx + 1]!.1 < t' do
        idx := idx + 1
      let (t0, c0) := stops[idx]!
      let (t1, c1) := stops[min (idx + 1) (stops.size - 1)]!
      let localT := if t1 - t0 < 1e-12 then 0.0 else (t' - t0) / (t1 - t0)
      return lerpColor localT c0 c1

/-- 彩虹調色盤：色相 0→360 掃描（紅→黃→綠→藍→洋紅），近似 R 的 `rainbow`。 -/
def rainbow (n : Nat) : Array String :=
  (Array.range n).map fun i =>
    hslToHex (360 * i.toFloat / (if n == 1 then 1 else n.toFloat)) 1 0.5

/-- 熱力調色盤：紅→橙→黃，近似 R 的 `heat.colors`。 -/
def heatColors (n : Nat) : Array String :=
  paletteLerp n #[(0.0, "#FF0000"), (1.0, "#FFFF00")]

/-- 地形調色盤：綠→黃褐→藍→白，近似 R 的 `terrain.colors`。 -/
def terrainColors (n : Nat) : Array String :=
  paletteLerp n #[(0.0, "#00A600"), (0.4, "#EBC79E"), (0.75, "#6EA5D8"), (1.0, "#F7F7F7")]

/-- 高程調色盤：藍→青→黃→白，近似 R 的 `topo.colors`。 -/
def topoColors (n : Nat) : Array String :=
  paletteLerp n #[(0.0, "#4F4FFF"), (0.4, "#00C8C8"), (0.75, "#FDE47F"), (1.0, "#FFFFFF")]

def primXY : Prim → Array Float × Array Float
  | .point x y _ _ _ => (#[x], #[y])
  | .polyline xs ys _ _ _ => (xs, ys)
  | .rect x0 x1 y0 y1 _ _ => (#[x0, x1], #[y0, y1])
  | .seg x0 y0 x1 y1 _ _ _ => (#[x0, x1], #[y0, y1])
  | .abline _ _ _ _ _ => (#[], #[])
  | .ablineH _ _ _ _ => (#[], #[])
  | .ablineV _ _ _ _ => (#[], #[])
  | .text _ _ _ _ => (#[], #[])
  | .polygon xs ys _ _ => (xs, ys)
  | .arrow _ _ _ _ _ => (#[], #[])

/-- 所有圖形元素在資料座標上的 x、y 範圍。 -/
def dataBounds (p : Plot) : (Float × Float) × (Float × Float) :=
  let allX := p.prims.foldl (fun acc pr => acc ++ (primXY pr).1) #[]
  let allY := p.prims.foldl (fun acc pr => acc ++ (primXY pr).2) #[]
  (extent allX, extent allY)

end RPlot
