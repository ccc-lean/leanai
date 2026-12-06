import Lib
import Tensor.Core

namespace Tensor

/-! ## 隨機陣列（包裝 `Lib.Rng` 的 PCG32，可重現）

所有函數都是純函數式：吃一個 `Lib.Rng` 狀態、回傳「結果 × 新狀態」，
不用 IO、不隱藏全域狀態。同種子必得相同序列；亂數核心只有一份
（`lib` 套件的 PCG32），rstat/ml 已在使用的 `Lib.Rng` 不受影響。 -/

/-- 逐元素 U[0,1)，對應 `torch.rand(shape)`。 -/
def rand (shape : Array Nat) (rng : Lib.Rng) : NDArray Float × Lib.Rng := Id.run do
  let n := shape.foldl (· * ·) 1
  let mut r := rng
  let mut out : Array Float := Array.mkEmpty n
  for _ in [0:n] do
    let (u, r') := r.nextFloat
    r := r'
    out := out.push u
  return ({ shape := shape, data := out }, r)

/-- 逐元素 U[lo, hi)，對應 `lo + (hi - lo) * torch.rand(shape)`。 -/
def uniform (shape : Array Nat) (lo hi : Float) (rng : Lib.Rng) :
    NDArray Float × Lib.Rng :=
  let (a, r') := rand shape rng
  (a.map fun v => lo + (hi - lo) * v, r')

/-- 逐元素 N(mean, sd²)，對應 `torch.randn(shape)`（`Lib.Rng.rnormWith`，Box–Muller）。 -/
def randn (shape : Array Nat) (mean sd : Float) (rng : Lib.Rng) :
    NDArray Float × Lib.Rng := Id.run do
  let n := shape.foldl (· * ·) 1
  let mut r := rng
  let mut out : Array Float := Array.mkEmpty n
  for _ in [0:n] do
    let (z, r') := r.rnormWith mean sd
    r := r'
    out := out.push z
  return ({ shape := shape, data := out }, r)

/-- 逐元素 0/1 遮罩：以機率 `pKeep` 取 1（dropout 的保留遮罩；
    遮罩以常數輸入進計算圖，`mul` 的梯度自動正確）。 -/
def bernoulliMask (shape : Array Nat) (pKeep : Float) (rng : Lib.Rng) :
    NDArray Float × Lib.Rng := Id.run do
  let n := shape.foldl (· * ·) 1
  let mut r := rng
  let mut out : Array Float := Array.mkEmpty n
  for _ in [0:n] do
    let (u, r') := r.nextFloat
    r := r'
    out := out.push (if u < pKeep then 1.0 else 0.0)
  return ({ shape := shape, data := out }, r)

/-- 0..n-1 的隨機排列，對應 `torch.randperm(n)`（包裝 `Lib.Rng.shuffledIndicesWith`）。 -/
def randPerm (n : Nat) (rng : Lib.Rng) : Array Nat × Lib.Rng :=
  Lib.Rng.shuffledIndicesWith rng n

/-- Xavier（Glorot）均勻初始化：U[−b, b]，b = sqrt(6/(fanIn+fanOut))，
    對應 `nn.init.xavier_uniform_`。 -/
def xavierUniform (shape : Array Nat) (fanIn fanOut : Nat) (rng : Lib.Rng) :
    NDArray Float × Lib.Rng :=
  let b := Float.sqrt (6.0 / (fanIn + fanOut).toFloat)
  uniform shape (-b) b rng

/-- He（Kaiming）常態初始化：N(0, sqrt(2/fanIn))，對應 `nn.init.kaiming_normal_`。 -/
def heNormal (shape : Array Nat) (fanIn : Nat) (rng : Lib.Rng) :
    NDArray Float × Lib.Rng :=
  randn shape 0.0 (Float.sqrt (2.0 / fanIn.toFloat)) rng

end Tensor
