import Tensor.Core
import Tensor.Ops
import Tensor.Shape
import Tensor.UFunc
import Tensor.Linalg
import Tensor.Decomp
import Lib.Complex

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

/-! ### 張量收縮（np.tensordot / np.einsum，第六階段） -/

/-- 在陣列中找值的位置。 -/
def posOfOpt [BEq α] [Inhabited α] (arr : Array α) (v : α) : Option Nat :=
  (Array.range arr.size).find? (fun i => arr[i]! == v)

/-- 張量點積：把 `axesA` 與 `axesB` 指定的軸兩兩收縮（乘積求和），
    類似 `np.tensordot(a, b, (axesA, axesB))`。 -/
def tensordot (a b : NDArray Float) (axesA axesB : Array Nat) : Except String (NDArray Float) := do
  unless axesA.size == axesB.size do
    throw "tensordot: 兩邊的收縮軸數需相同"
  unless (Array.range axesA.size).all (fun i =>
    (Array.range axesA.size).all (fun j => i >= j || axesA[i]! != axesA[j]!)) do
    throw "tensordot: 收縮軸不可重複"
  unless axesA.all (· < a.ndim) && axesB.all (· < b.ndim) do
    throw "tensordot: 收縮軸超出維度"
  let dimsA := axesA.map (fun i => a.shape[i]!)
  let dimsB := axesB.map (fun i => b.shape[i]!)
  unless dimsA == dimsB do
    throw "tensordot: 收縮軸大小需相同"
  let restA := (Array.range a.ndim).filter (fun i => !axesA.contains i)
  let restB := (Array.range b.ndim).filter (fun i => !axesB.contains i)
  -- A 的收縮軸移到最後、B 的移到最前，再以矩陣乘法收縮
  let pa ← permuteAxes a (restA ++ axesA)
  let pb ← permuteAxes b (axesB ++ restB)
  let k := dimsA.foldl (· * ·) 1
  let p := restA.foldl (fun acc i => acc * a.shape[i]!) 1
  let q := restB.foldl (fun acc i => acc * b.shape[i]!) 1
  let ra ← pa.reshape #[p, k]
  let rb ← pb.reshape #[k, q]
  let r ← matmul ra rb
  r.reshape (restA.map (fun i => a.shape[i]!) ++ restB.map (fun i => b.shape[i]!))

/-- `tensordot` 的簡便版：收縮 a 的最後 n 個軸與 b 的最前 n 個軸，
    類似 `np.tensordot(a, b, n)`。 -/
def tensordotN (a b : NDArray Float) (n : Nat := 2) : Except String (NDArray Float) := do
  unless n <= a.ndim && n <= b.ndim do
    throw "tensordotN: n 超出維度"
  tensordot a b ((Array.range a.ndim).extract (a.ndim - n) a.ndim) ((Array.range b.ndim).extract 0 n)

/-- 解析 einsum 下標字串（去空白、需為字母、不可重複）。 -/
def parseSub (s : String) : Except String (Array Char) := do
  let cs := (s.toList.filter (· != ' ')).toArray
  unless cs.all (fun c => c.isAlpha) do
    throw s!"einsum: 下標「{s}」需為英文字母"
  unless (Array.range cs.size).all (fun i =>
    (Array.range cs.size).all (fun j => i >= j || cs[i]! != cs[j]!)) do
    throw s!"einsum: 下標「{s}」有重複標籤（不支援對角線）"
  return cs

/-- Einstein 求和約定（支援 1 或 2 個運算元），類似 `np.einsum(spec, ...)`。
    例：`einsum "ij,jk->ik" A B` 等於矩陣乘法、`einsum "i,i->" u v` 等於內積、
    `einsum "i,j->ij" u v` 等於外積、`einsum "ij->i" A` 對行加總。
    省略 `->` 時，輸出為出現恰好一次的標籤（按字母序）。
    限制：不支援同一運算元內重複標籤（對角線），以及輸出標籤同時出現於兩個運算元的廣播式用法。 -/
def einsum (spec : String) (a : NDArray Float) (b : Option (NDArray Float) := none) :
    Except String (NDArray Float) := do
  let pieces := spec.splitOn "->"
  unless pieces.length == 1 || pieces.length == 2 do
    throw "einsum: 規格需為「inputs」或「inputs->outputs」"
  let ins ← ((pieces[0]!.splitOn ",").mapM parseSub : Except String (List (Array Char)))
  let ins := ins.toArray
  let allLabels := (ins.foldl (· ++ ·) #[]).qsort (fun x y => decide (x.toNat < y.toNat))
  let countOf (c : Char) : Nat := (allLabels.filter (· == c)).size
  let outLabels : Array Char ←
    match pieces[1]? with
    | some os => parseSub os
    | none => pure (allLabels.filter (fun c => countOf c == 1))
  match b, ins with
  | none, #[subA] =>
    unless subA.size == a.ndim do
      throw s!"einsum: 下標數 {subA.size} 與維度 {a.ndim} 不符"
    unless outLabels.all (subA.contains ·) do
      throw "einsum: 輸出標籤需出現於運算元"
    let freePos := outLabels.filterMap (posOfOpt subA)
    let sumPos := (Array.range a.ndim).filter (fun i => !freePos.contains i)
    if sumPos.isEmpty then
      permuteAxes a freePos
    else
      let p := freePos.foldl (fun acc i => acc * a.shape[i]!) 1
      let k := sumPos.foldl (fun acc i => acc * a.shape[i]!) 1
      let pa ← permuteAxes a (freePos ++ sumPos)
      let m2 ← pa.reshape #[p, k]
      let summed ← reduceAxis (· + ·) 0 m2 1
      summed.reshape (freePos.map (fun i => a.shape[i]!))
  | some bv, #[subA, subB] =>
    unless subA.size == a.ndim && subB.size == bv.ndim do
      throw "einsum: 下標數與運算元維度不符"
    let dimOf (sub : Array Char) (z : NDArray Float) (c : Char) : Option Nat :=
      (posOfOpt sub c).map (fun i => z.shape[i]!)
    unless outLabels.all (fun c =>
      match dimOf subA a c, dimOf subB bv c with
      | none, none => false
      | some _, none => true
      | none, some _ => true
      | some d1, some d2 => d1 == d2) do
      throw "einsum: 輸出標籤需出現於至少一個運算元且維度一致"
    let shared := subA.filter (subB.contains ·)
    unless shared.all (fun c =>
      match dimOf subA a c, dimOf subB bv c with
      | some d1, some d2 => d1 == d2
      | _, _ => false) do
      throw "einsum: 收縮標籤在兩個運算元的維度不一致"
    -- 標籤分類：
    --   sharedOut：兩邊都有且在輸出（保留並對齊，如批次維）
    --   contracted：兩邊都有但不在輸出（收縮）
    --   aOnly / bOnly：只在一邊（在輸出 → 保留；不在 → 加總）
    let sharedOut := shared.filter outLabels.contains
    let contracted := shared.filter (fun c => !outLabels.contains c)
    let aOnly := subA.filter (fun c => !shared.contains c)
    let bOnly := subB.filter (fun c => !shared.contains c)
    let aKeep := outLabels.filter (aOnly.contains ·)
    let bKeep := outLabels.filter (bOnly.contains ·)
    let aSum := aOnly.filter (fun c => !outLabels.contains c)
    let bSum := bOnly.filter (fun c => !outLabels.contains c)
    let sDims := sharedOut.filterMap (dimOf subA a)
    let sCount := sDims.foldl (· * ·) 1
    let pa := aKeep.filterMap (dimOf subA a) |>.foldl (· * ·) 1
    let pb := bKeep.filterMap (dimOf subB bv) |>.foldl (· * ·) 1
    let k := contracted.filterMap (dimOf subA a) |>.foldl (· * ·) 1
    let da := aSum.filterMap (dimOf subA a) |>.foldl (· * ·) 1
    let db := bSum.filterMap (dimOf subB bv) |>.foldl (· * ·) 1
    -- A → [sCount, pa, k, da]（批次維需在最前，切片才連續），先加總 da 軸 → [sCount, pa, k]
    let aPerm := sharedOut.filterMap (posOfOpt subA)
      ++ aKeep.filterMap (posOfOpt subA)
      ++ contracted.filterMap (posOfOpt subA)
      ++ aSum.filterMap (posOfOpt subA)
    let pa2 ← permuteAxes a aPerm
    let a4 ← pa2.reshape #[sCount, pa, k, da]
    let a3 ← reduceAxis (· + ·) 0 a4 3
    -- B → [sCount, k, db, pb]，加總 db 軸 → [sCount, k, pb]
    let bPerm := sharedOut.filterMap (posOfOpt subB)
      ++ contracted.filterMap (posOfOpt subB)
      ++ bSum.filterMap (posOfOpt subB)
      ++ bKeep.filterMap (posOfOpt subB)
    let pb2 ← permuteAxes bv bPerm
    let b4 ← pb2.reshape #[sCount, k, db, pb]
    let b3 ← reduceAxis (· + ·) 0 b4 2
    -- 對每個批次位置 s 做矩陣乘法
    let blocks ← (Array.range sCount).mapM (fun s => do
      let as : NDArray Float :=
        { shape := #[pa, k], data := a3.data.extract (s * pa * k) ((s + 1) * pa * k) }
      let bs : NDArray Float :=
        { shape := #[k, pb], data := b3.data.extract (s * k * pb) ((s + 1) * k * pb) }
      matmul as bs)
    let r : NDArray Float :=
      { shape := #[sCount, pa, pb], data := blocks.foldl (fun acc blk => acc ++ blk.data) #[] }
    if outLabels.isEmpty then
      return { shape := #[], data := r.data }
    -- 把批次維 sCount 拆回各標籤維度，再依輸出順序排列
    let finalShape := sharedOut.filterMap (dimOf subA a)
      ++ aKeep.filterMap (dimOf subA a)
      ++ bKeep.filterMap (dimOf subB bv)
    let r2 ← r.reshape finalShape
    let curLabels := sharedOut ++ aKeep ++ bKeep
    let perm := outLabels.filterMap (posOfOpt curLabels)
    permuteAxes r2 perm
  | _, _ => throw "einsum: 運算元數量與下標組數不符"

end NDArray
end Tensor
