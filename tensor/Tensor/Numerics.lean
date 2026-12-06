import Tensor.Core
import Tensor.Ops
import Tensor.Shape
import Tensor.UFunc
import Tensor.Linalg
import Tensor.Decomp
import Complex

namespace Tensor
namespace NDArray

/-! ## SciPy 經典數值功能（第五階段）：convolve、FFT、積分、距離、多項式、內插 -/

/-! ### 摺積（scipy.signal / np.convolve） -/

/-- 一維摺積，類似 `np.convolve(u, v, mode)`；`mode` 為 "full"、"same" 或 "valid"。 -/
def convolve (u v : NDArray Float) (mode : String := "full") : Except String (NDArray Float) := do
  unless u.ndim == 1 && v.ndim == 1 do
    throw "convolve: 需要一維陣列"
  let m := u.size
  let n := v.size
  unless m > 0 && n > 0 do
    throw "convolve: 陣列不可為空"
  let fullLen := m + n - 1
  let full := (Array.range fullLen).map fun k =>
    (Array.range m).foldl (fun acc i =>
      if k >= i && k - i < n then acc + u.data[i]! * v.data[k - i]! else acc) 0.0
  match mode with
  | "full" => return { shape := #[fullLen], data := full }
  | "same" =>
    let sameLen := max m n
    let start := (fullLen - sameLen) / 2
    return { shape := #[sameLen], data := full.extract start (start + sameLen) }
  | "valid" =>
    let validLen := max m n - min m n + 1
    let start := min m n - 1
    return { shape := #[validLen], data := full.extract start (start + validLen) }
  | other => throw s!"convolve: 未知的模式 {other}（可選 full / same / valid）"

/-! ### 快速傅立葉變換（Cooley-Tukey，長度需為 2 的冪） -/

/-- 檢查是否為 2 的冪。 -/
def isPow2 (n : Nat) : Bool := n != 0 && (n &&& (n - 1)) == 0

/-- 2 的冪次之快速傅立葉變換核心（遞迴 Cooley-Tukey，正向使用 e^{-2πi kn/N}）。 -/
partial def fftPow2Core (x : Array Complex) : Array Complex :=
  let n := x.size
  if n <= 1 then x
  else
    let even := fftPow2Core ((Array.range (n / 2)).map fun i => x[2 * i]!)
    let odd := fftPow2Core ((Array.range (n / 2)).map fun i => x[2 * i + 1]!)
    Id.run do
      let mut out : Array Complex := Array.replicate n 0
      for k in [0:n / 2] do
        let w := Complex.exp ⟨0.0, -2.0 * 3.141592653589793 * k.toFloat / n.toFloat⟩
        let t := w * odd[k]!
        out := out.set! k (even[k]! + t)
        out := out.set! (k + n / 2) (even[k]! - t)
      return out

/-- 複數 FFT，類似 `np.fft.fft`；長度需為 2 的冪。 -/
def fftC (a : NDArray Complex) : Except String (NDArray Complex) := do
  unless a.ndim == 1 do
    throw "fftC: 需要一維陣列"
  unless isPow2 a.size do
    throw s!"fftC: 長度 {a.size} 需為 2 的冪"
  return { shape := a.shape, data := fftPow2Core a.data }

/-- 實數 FFT，類似 `np.fft.fft`；長度需為 2 的冪。 -/
def fft (a : NDArray Float) : Except String (NDArray Complex) :=
  fftC (a.map Complex.ofReal)

/-- 複數反 FFT：`conj(fft(conj(x))) / n`，類似 `np.fft.ifft`；長度需為 2 的冪。 -/
def ifftC (a : NDArray Complex) : Except String (NDArray Complex) := do
  unless a.ndim == 1 do
    throw "ifftC: 需要一維陣列"
  unless isPow2 a.size do
    throw s!"ifftC: 長度 {a.size} 需為 2 的冪"
  let conj := a.map (·.conj)
  let f := fftPow2Core conj.data
  let n := a.size.toFloat
  return { shape := a.shape, data := f.map (·.conj.scale (1 / n)) }

/-- 實數反 FFT，回傳實部（反變換結果的虛部應近 0），類似 `np.fft.ifft` 的實數用法。 -/
def ifft (a : NDArray Float) : Except String (NDArray Complex) :=
  ifftC (a.map Complex.ofReal)

/-! ### 數值積分（scipy.integrate） -/

/-- 梯形積分，類似 `np.trapz(y)`；可給取樣點 `x`（不等距）或間距 `dx`（預設 1）。 -/
def trapz (y : NDArray Float) (x : Option (NDArray Float) := none) (dx : Float := 1.0) :
    Except String Float := do
  unless y.ndim == 1 && y.size >= 2 do
    throw "trapz: y 需為長度 ≥ 2 的一維陣列"
  match x with
  | none =>
    return (Array.range (y.size - 1)).foldl (fun acc i =>
      acc + (y.data[i]! + y.data[i + 1]!) / 2 * dx) 0.0
  | some xv =>
    unless xv.ndim == 1 && xv.size == y.size do
      throw "trapz: x 與 y 長度需相同"
    return (Array.range (y.size - 1)).foldl (fun acc i =>
      acc + (y.data[i]! + y.data[i + 1]!) / 2 * (xv.data[i + 1]! - xv.data[i]!)) 0.0

/-- 辛普森積分（偶數個等距區間），類似 `scipy.integrate.simpson(y, dx)`。 -/
def simpson (y : NDArray Float) (dx : Float := 1.0) : Except String Float := do
  unless y.ndim == 1 && y.size >= 3 do
    throw "simpson: y 需為長度 ≥ 3 的一維陣列"
  let n := y.size
  unless (n - 1) % 2 == 0 do
    throw "simpson: 需要偶數個區間（奇數個點）"
  let s := (Array.range n).foldl (fun acc i =>
    if i == 0 || i == n - 1 then acc + y.data[i]!
    else acc + y.data[i]! * (if i % 2 == 1 then 4.0 else 2.0)) 0.0
  return s * dx / 3.0

/-! ### 成對距離（scipy.spatial.distance.cdist） -/

/-- 距離度量。 -/
inductive DistMetric where
  | euclidean  -- 歐氏距離
  | manhattan  -- 曼哈頓距離
  | cosine     -- 餘弦距離（1 - cos θ）
deriving Repr, DecidableEq, Inhabited

/-- 兩組向量的成對距離矩陣（p×d 與 q×d → p×q），類似
    `scipy.spatial.distance.cdist(a, b, metric)`。 -/
def cdist (a b : NDArray Float) (metric : DistMetric := .euclidean) :
    Except String (NDArray Float) := do
  unless a.ndim == 2 && b.ndim == 2 do
    throw "cdist: 需要二維陣列"
  unless a.shape[1]! == b.shape[1]! do
    throw "cdist: 兩陣列的向量維度需相同"
  let p := a.shape[0]!
  let q := b.shape[0]!
  let d := a.shape[1]!
  let distOf : Nat → Nat → Float := fun i j =>
    match metric with
    | .euclidean =>
      Float.sqrt ((Array.range d).foldl (fun acc t =>
        let diff := a.data[i * d + t]! - b.data[j * d + t]!
        acc + diff * diff) 0.0)
    | .manhattan =>
      (Array.range d).foldl (fun acc t =>
        acc + Float.abs (a.data[i * d + t]! - b.data[j * d + t]!)) 0.0
    | .cosine =>
      let dot := (Array.range d).foldl (fun acc t =>
        acc + a.data[i * d + t]! * b.data[j * d + t]!) 0.0
      let na := Float.sqrt ((Array.range d).foldl (fun acc t =>
        acc + a.data[i * d + t]! * a.data[i * d + t]!) 0.0)
      let nb := Float.sqrt ((Array.range d).foldl (fun acc t =>
        acc + b.data[j * d + t]! * b.data[j * d + t]!) 0.0)
      if na == 0 || nb == 0 then 0.0 else 1.0 - dot / (na * nb)
  let data := (Array.range (p * q)).map fun k => distOf (k / q) (k % q)
  return { shape := #[p, q], data := data }

/-! ### 多項式（np.polyfit / np.polyval） -/

/-- 最小平方多項式擬合，回傳係數（次數由高到低，與 `np.polyfit` 相同），
    類似 `np.polyfit(x, y, deg)`。 -/
def polyfit (x y : NDArray Float) (deg : Nat) : Except String (NDArray Float) := do
  unless x.ndim == 1 && y.ndim == 1 && x.size == y.size do
    throw "polyfit: x 與 y 需為等長的一維陣列"
  unless x.size >= deg + 1 do
    throw s!"polyfit: 點數 {x.size} 需 ≥ 次數 + 1（{deg + 1}）"
  let n := x.size
  -- Vandermonde 矩陣：A[i][j] = x_i^(deg-j)
  let aData := (Array.range (n * (deg + 1))).map fun k =>
    let i := k / (deg + 1)
    let j := k % (deg + 1)
    Float.pow x.data[i]! (deg - j).toFloat
  let a : NDArray Float := { shape := #[n, deg + 1], data := aData }
  lstsq a y

/-- 以霍納法求多項式值（係數次數由高到低），類似 `np.polyval(p, x)`。 -/
def polyval (p : NDArray Float) (x : Float) : Float :=
  p.data.foldl (fun acc c => acc * x + c) 0.0

/-- 對一組點求多項式值，類似 `np.polyval(p, xs)`。 -/
def polyvalOn (p : NDArray Float) (xs : NDArray Float) : NDArray Float :=
  xs.map (polyval p)

/-! ### 線性內插（np.interp） -/

/-- 一維線性內插；超出範圍時夾在端點值（與 `np.interp` 相同）。
    `xp` 需遞增，`fp` 為對應的函數值。 -/
def interp (xq : Float) (xp fp : NDArray Float) : Except String Float := do
  unless xp.ndim == 1 && fp.ndim == 1 && xp.size == fp.size && xp.size >= 2 do
    throw "interp: xp 與 fp 需為等長（≥ 2）的一維陣列"
  if xq <= xp.data[0]! then
    return fp.data[0]!
  if xq >= xp.data[xp.size - 1]! then
    return fp.data[xp.size - 1]!
  match (Array.range xp.size).find? (fun i => xq <= xp.data[i]!) with
  | none => return fp.data[xp.size - 1]!
  | some i =>
    let t := (xq - xp.data[i - 1]!) / (xp.data[i]! - xp.data[i - 1]!)
    return fp.data[i - 1]! + t * (fp.data[i]! - fp.data[i - 1]!)

end NDArray
end Tensor
