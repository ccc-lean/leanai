/-! 梯度下降法（求最小值）：提供固定步長的梯度下降、動量（heavy-ball）梯度下降、
    Adam 最佳化器，以及不需解析梯度的中央差分數值梯度版本。 -/

namespace Opt

/-- 梯度法共通結果。 -/
structure GDResult where
  x : Array Float        -- 求得的點
  value : Float          -- 該點的目標值
  iters : Nat            -- 執行的迭代次數
  gradNorm : Float       -- 終點的梯度範數

/-- 向量的歐幾里得範數。 -/
def norm2 (v : Array Float) : Float :=
  Float.sqrt (v.foldl (fun a x => a + x * x) 0.0)

/-- 中央差分數值梯度：不提供解析梯度時的近似導數。 -/
def numericalGradient (f : Array Float → Float) (x : Array Float) (h : Float := 1.0e-5) :
    Array Float :=
  (Array.range x.size).map fun i =>
    let xp := x.set! i (x[i]! + h)
    let xm := x.set! i (x[i]! - h)
    (f xp - f xm) / (2.0 * h)

/-- 梯度下降（求最小值）：固定學習率，梯度範數小於 `tol` 即停止。 -/
def gradientDescent (f : Array Float → Float) (grad : Array Float → Array Float)
    (x0 : Array Float) (lr : Float := 0.01) (maxIters : Nat := 1000) (tol : Float := 1.0e-8) :
    GDResult :=
  Id.run do
    let mut x := x0
    let mut g := grad x0
    let mut k := 0
    while k < maxIters && norm2 g > tol do
      x := (Array.range x.size).map fun i => x[i]! - lr * g[i]!
      g := grad x
      k := k + 1
    return ⟨x, f x, k, norm2 g⟩

/-- 動量梯度下降（求最小值）：以速度項累積歷史梯度，穿越狹長谷地時比純梯度下降快。 -/
def gradientDescentMomentum (f : Array Float → Float) (grad : Array Float → Array Float)
    (x0 : Array Float) (lr : Float := 0.01) (beta : Float := 0.9)
    (maxIters : Nat := 1000) (tol : Float := 1.0e-8) : GDResult :=
  Id.run do
    let mut x := x0
    let mut v : Array Float := Array.replicate x0.size 0.0
    let mut g := grad x0
    let mut k := 0
    while k < maxIters && norm2 g > tol do
      v := (Array.range x.size).map fun i => beta * v[i]! + g[i]!
      x := (Array.range x.size).map fun i => x[i]! - lr * v[i]!
      g := grad x
      k := k + 1
    return ⟨x, f x, k, norm2 g⟩

/-- Adam 最佳化器（求最小值）：自適應學習率，對梯度尺度不敏感，適合非凸問題。 -/
def adam (f : Array Float → Float) (grad : Array Float → Array Float) (x0 : Array Float)
    (lr : Float := 0.05) (beta1 : Float := 0.9) (beta2 : Float := 0.999) (eps : Float := 1.0e-8)
    (maxIters : Nat := 2000) (tol : Float := 1.0e-8) : GDResult :=
  Id.run do
    let mut x := x0
    let mut m : Array Float := Array.replicate x0.size 0.0
    let mut v : Array Float := Array.replicate x0.size 0.0
    let mut g := grad x0
    let mut k := 0
    while k < maxIters && norm2 g > tol do
      let t := (k + 1).toFloat
      m := (Array.range x.size).map fun i => beta1 * m[i]! + (1.0 - beta1) * g[i]!
      v := (Array.range x.size).map fun i => beta2 * v[i]! + (1.0 - beta2) * g[i]! * g[i]!
      let mh := (Array.range x.size).map fun i => m[i]! / (1.0 - beta1 ^ t)
      let vh := (Array.range x.size).map fun i => v[i]! / (1.0 - beta2 ^ t)
      x := (Array.range x.size).map fun i => x[i]! - lr * mh[i]! / (Float.sqrt vh[i]! + eps)
      g := grad x
      k := k + 1
    return ⟨x, f x, k, norm2 g⟩

/-- 數值梯度版的梯度下降：僅需目標函式即可使用（每次迭代要多呼叫 2n 次函式）。 -/
def gradientDescentNum (f : Array Float → Float) (x0 : Array Float)
    (lr : Float := 0.01) (maxIters : Nat := 1000) (tol : Float := 1.0e-8)
    (h : Float := 1.0e-5) : GDResult :=
  gradientDescent f (fun x => numericalGradient f x h) x0 lr maxIters tol

end Opt
