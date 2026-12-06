namespace RPlot

/-- 資料座標系中的基本圖形元素。 -/
inductive Prim where
  | point (x y : Float) (col : String)
  | polyline (xs ys : Array Float) (col : String)
  | rect (x0 x1 y0 y1 : Float) (fill stroke : String)
  | seg (x0 y0 x1 y1 : Float) (col : String)
  | abline (a b : Float) (col : String)
  | ablineH (h : Float) (col : String)
  | ablineV (v : Float) (col : String)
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

def primXY : Prim → Array Float × Array Float
  | .point x y _ => (#[x], #[y])
  | .polyline xs ys _ => (xs, ys)
  | .rect x0 x1 y0 y1 _ _ => (#[x0, x1], #[y0, y1])
  | .seg x0 y0 x1 y1 _ => (#[x0, x1], #[y0, y1])
  | .abline _ _ _ => (#[], #[])
  | .ablineH _ _ => (#[], #[])
  | .ablineV _ _ => (#[], #[])
  | .text _ _ _ _ => (#[], #[])
  | .polygon xs ys _ _ => (xs, ys)
  | .arrow _ _ _ _ _ => (#[], #[])

/-- 所有圖形元素在資料座標上的 x、y 範圍。 -/
def dataBounds (p : Plot) : (Float × Float) × (Float × Float) :=
  let allX := p.prims.foldl (fun acc pr => acc ++ (primXY pr).1) #[]
  let allY := p.prims.foldl (fun acc pr => acc ++ (primXY pr).2) #[]
  (extent allX, extent allY)

end RPlot
