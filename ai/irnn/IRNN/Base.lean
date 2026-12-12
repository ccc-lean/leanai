import IR
import IR.Mps

/-! # IRNN 基礎：廣播、重塑、隨機、加速後端派發

與 `nn/` 完全獨立（nn 只用 CPU 的 tensor 套件）。
IRNN 建構在 ir/ 之上：
- 逐元素運算 → Cranelift CPU JIT（`IR.Jit`）
- matmul → MPS GPU（`IR.Mps.matmulFF`，小矩陣自動退回 CPU）
- JIT/GPU 皆失敗時退回純 Lean 參考實作，保證永遠算得出來。 -/

namespace IRNN
open IR

abbrev Shape := Array Nat

/-- 重塑（元素數不變）。 -/
def reshapeT (t : Tensor) (shape : Shape) : Except String Tensor := do
  unless t.data.size == shape.foldl (· * ·) 1 do
    throw s!"reshape: 元素數不符 {t.data.size} vs {shape}"
  return { shape := shape, data := t.data }

/-- 轉置（二維）。 -/
def transposeT (t : Tensor) : Except String Tensor := do
  unless t.shape.size == 2 do
    throw s!"transpose: 需要二維（{t.shape}）"
  let m := t.shape[0]!
  let n := t.shape[1]!
  let data : Array Float := Id.run do
    let mut out : Array Float := Array.replicate (m * n) 0
    for i in [0:m] do
      for j in [0:n] do
        out := out.set! (j * m + i) (t.data.getD (i * n + j) 0)
    return out
  return { shape := #[n, m], data := data }

/-- 全部元素求和（結果為 [1] 形狀）。 -/
def sumAllT (t : Tensor) : Tensor :=
  { shape := #[1], data := #[t.data.foldl (· + ·) 0] }

/-- NumPy 廣播規則的目標形狀。 -/
def bcastTarget (a b : Shape) : Except String Shape := do
  let n := max a.size b.size
  let pa := a.size
  let pb := b.size
  let mut out : Array Nat := Array.replicate n 1
  for i in [0:n] do
    let da := if i + pa < n then 1 else a[i + pa - n]!
    let db := if i + pb < n then 1 else b[i + pb - n]!
    if da == db then out := out.set! i da
    else if da == 1 then out := out.set! i db
    else if db == 1 then out := out.set! i da
    else throw s!"bcast: 無法廣播 {a} 與 {b}"
  return out

/-- 把 `t` 廣播到 `target` 形狀（NumPy 規則，row-major 複製）。 -/
def broadcastTo (t : Tensor) (target : Shape) : Except String Tensor := do
  let n := target.size
  unless t.shape.size <= n do
    throw s!"broadcast: {t.shape} 維度多於 {target}"
  let mut src : Array Nat := Array.replicate n 1
  let off := n - t.shape.size
  for i in [0:t.shape.size] do
    let d := t.shape[i]!
    unless d == target[i + off]! || d == 1 do
      throw s!"broadcast: {t.shape} 無法廣播到 {target}"
    src := src.set! (i + off) d
  let realStrides := Tensor.stridesOf src
  let mut strides : Array Nat := Array.replicate n 0
  for i in [0:n] do
    if src[i]! > 1 then strides := strides.set! i realStrides[i]!
  let tStrides := Tensor.stridesOf target
  let total := target.foldl (· * ·) 1
  let data : Array Float := Id.run do
    let mut out : Array Float := Array.replicate total 0
    let mut idx : Array Nat := Array.replicate n 0
    for flat in [0:total] do
      let mut s := 0
      for i in [0:n] do
        s := s + idx[i]! * strides[i]!
      out := out.set! flat (t.data.getD s 0)
      -- target 的 row-major 索引前進
      let mut k := n
      let mut carry := true
      while carry && k > 0 do
        k := k - 1
        if idx[k]! + 1 < target[k]! then
          idx := idx.set! k (idx[k]! + 1)
          carry := false
        else
          idx := idx.set! k 0
      let _ := tStrides
    return out
  return { shape := target, data := data }

/-- 廣播式逐元素運算。 -/
def zipWithB (f : Float → Float → Float) (a b : Tensor) : Except String Tensor := do
  if a.shape == b.shape then
    return { a with data := (a.data.zip b.data).map (fun p => f p.1 p.2) }
  let target ← bcastTarget a.shape b.shape
  let a' ← broadcastTo a target
  let b' ← broadcastTo b target
  return { a' with data := (a'.data.zip b'.data).map (fun p => f p.1 p.2) }

/-- 把梯度從廣播後的形狀還原：加總多出的前導維度與大小為 1 的維度。 -/
def unbroadcast (g : Tensor) (target : Shape) : Except String Tensor := do
  let mut cur := g
  while cur.shape.size > target.size do
    cur ← cur.sumAxis 0
  for i in [0:target.size] do
    if target[i]! == 1 && cur.shape[i]! != 1 then
      cur ← cur.sumAxis i true
  return cur

/-- 把純量複製成 `target` 形狀。 -/
def broadcastScalar (v : Float) (target : Shape) : Tensor :=
  { shape := target, data := Array.replicate (target.foldl (· * ·) 1) v }

/-- xorshift64* 隨機數（傳回新狀態與亂數）。 -/
partial def xorshift (s : UInt64) : UInt64 × UInt64 :=
  let x := s ^^^ (s <<< 13)
  let x := x ^^^ (x >>> 7)
  let x := x ^^^ (x <<< 17)
  (x, x * 0x2545F4914F6CDD1D)

/-- 均勻亂數張量（範圍 [-limit, limit]，row-major）。 -/
def randTensor (shape : Shape) (limit : Float) (seed : UInt64) : Tensor :=
  let total := shape.foldl (· * ·) 1
  let data : Array Float := Id.run do
    let mut s := if seed == 0 then 0x9E3779B97F4A7C15 else seed
    let mut out : Array Float := Array.replicate total 0
    for i in [0:total] do
      let (s', r) := xorshift s
      s := s'
      let u := (r >>> 11).toNat.toFloat / 9007199254740992.0
      out := out.set! i ((u * 2 - 1) * limit)
    return out
  { shape := shape, data := data }

/-! ## 亂數工具（xorshift64*，狀態即 UInt64；同 seed 可重現） -/

/-- [0,1) 均勻亂數，回傳（亂數, 新狀態）。 -/
def nextFloat (s : UInt64) : Float × UInt64 :=
  let (s', r) := xorshift s
  ((r >>> 11).toNat.toFloat / 9007199254740992.0, s')

/-- [lo, hi) 均勻亂數張量，回傳（張量, 新狀態）。 -/
def uniform (shape : Shape) (lo hi : Float) (s : UInt64) : Tensor × UInt64 :=
  let total := shape.foldl (· * ·) 1
  let (data, st) := Id.run do
    let mut st := s
    let mut out : Array Float := Array.replicate total 0
    for i in [0:total] do
      let (u, st') := nextFloat st
      st := st'
      out := out.set! i (lo + (hi - lo) * u)
    return (out, st)
  ({ shape := shape, data := data }, st)

/-- Bernoulli 遮罩：以機率 `pKeep` 取 1，回傳（遮罩, 新狀態）。 -/
def bernoulliMask (shape : Shape) (pKeep : Float) (s : UInt64) : Tensor × UInt64 :=
  let total := shape.foldl (· * ·) 1
  let (data, st) := Id.run do
    let mut st := s
    let mut out : Array Float := Array.replicate total 0
    for i in [0:total] do
      let (u, st') := nextFloat st
      st := st'
      out := out.set! i (if u < pKeep then 1.0 else 0.0)
    return (out, st)
  ({ shape := shape, data := data }, st)

/-- 0..n-1 的隨機排列（Fisher–Yates），回傳（排列, 新狀態）。 -/
def randPerm (n : Nat) (s : UInt64) : Array Nat × UInt64 :=
  let (perm, st) := Id.run do
    let mut st := s
    let mut a := Array.range n
    let mut i := n
    while i > 1 do
      i := i - 1
      let (u, st') := nextFloat st
      st := st'
      let j := (u * Float.ofNat (i + 1)).toUInt64.toNat % (i + 1)
      let tmp := a[i]!
      a := a.set! i a[j]!
      a := a.set! j tmp
    return (a, st)
  (perm, st)

/-- 有界亂數 [0, bound)，回傳（值, 新狀態）。 -/
def nextBounded (s : UInt64) (bound : Nat) : Nat × UInt64 :=
  let (u, s') := nextFloat s
  (min bound ((u * Float.ofNat bound).toUInt64.toNat), s')

/-! ## 加速後端派發 -/

/-- matmul 使用 MPS GPU 的門檻：m·n·k 低於此值用 CPU（避免 per-call overhead）。 -/
initialize gpuThreshRef : IO.Ref Nat ← IO.mkRef 16384

/-- 調整 GPU matmul 門檻。 -/
def setGpuThreshold (n : Nat) : IO Unit := gpuThreshRef.set n

/-- 二元逐元素運算：同形狀走 Cranelift JIT，否則廣播後純 Lean；JIT 失敗自動退回。 -/
def binAccel (op : IR.BinOp) (f : Float → Float → Float) (a b : Tensor) : IO Tensor := do
  if a.shape == b.shape then
    try
      return ← IR.Jit.runBin op a b
    catch _ =>
      return (Tensor.map2 f a b).toOption.getD (Tensor.zeros a.shape)
  else
    match zipWithB f a b with
    | .ok t => return t
    | .error e => throw (IO.userError e)

/-- 一元逐元素運算：Cranelift JIT，失敗退回純 Lean。 -/
def unAccel (op : IR.UnOp) (f : Float → Float) (a : Tensor) : IO Tensor := do
  try
    return ← IR.Jit.runUn op a
  catch _ =>
    return Tensor.map1 f a

/-- matmul：大矩陣走 MPS GPU，小矩陣或失敗時用 CPU 參考實作。 -/
def matmulAccel (a b : Tensor) : IO Tensor := do
  unless a.shape.size == 2 && b.shape.size == 2 && a.shape[1]! == b.shape[0]! do
    throw (IO.userError s!"matmul: 形狀不符 {a.shape} · {b.shape}")
  let m := a.shape[0]!
  let n := b.shape[1]!
  let k := a.shape[1]!
  -- 參考實作只在需要時才計算（Lean 的 let 是嚴格求值，先算會白費 GPU 路徑的時間）
  let cpu : Unit → Tensor := fun _ => (Tensor.matmul a b).toOption.getD (Tensor.zeros #[m, n])
  if m * n * k < (← gpuThreshRef.get) then
    return cpu ()
  try
    let out ← IR.Mps.matmulFF (toF32leBytes a) (toF32leBytes b)
        (UInt64.ofNat m) (UInt64.ofNat n) (UInt64.ofNat k)
    return ofF32leBytes #[m, n] out
  catch _ =>
    return cpu ()

end IRNN
