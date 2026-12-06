
namespace Lib

/-! ## 可重現亂數（PCG32）與抽樣

`Rng` 是自帶狀態的 PCG32 偽亂數產生器，`setSeed` 對應 R 的 `set.seed` 精神：
相同種子必產生相同序列。`r*With` 系列是 `Dist.lean` 中 `r*` 函數（`IO.rand` 版）
的帶狀態版本；`sample`/`shuffledIndices` 對齊 R 的 `sample` 與 ml 需要的洗牌。本模組放在獨立的 `lib` 套件，tensor/rstat/ml 都可使用。 -/

/-- PCG32 亂數產生器狀態。 -/
structure Rng where
  state : UInt64

namespace Rng

/-- 由種子建立亂數產生器。演算法照 `pcg32_srandom_r`：
    state = 0 → 推進 → += initstate → 再推進（暖機兩次；inc 固定為預設奇數）。 -/
def setSeed (seed : UInt64) : Rng :=
  let inc : UInt64 := 1442695040888963407
  let s0 : UInt64 := inc                          -- state = 0 * M + inc
  let s1 := s0 * 6364136223846793005 + inc        -- 第一次推進
  let s2 := s1 + seed                             -- state += initstate
  { state := s2 * 6364136223846793005 + inc }     -- 第二次推進（暖機）

/-- PCG-XSH-RR 一步：回傳 32 位元亂數與更新後的狀態（與 pcg32_random_r 相同的演算法）。 -/
def next (r : Rng) : UInt64 × Rng :=
  let old := r.state
  let newState := old * 6364136223846793005 + 1442695040888963407
  let xs := UInt64.toUInt32 (UInt64.shiftRight (UInt64.xor (UInt64.shiftRight old 18) old) 27)
  let rot := (UInt64.shiftRight old 59).toNat
  let out := UInt32.lor (UInt32.shiftRight xs (UInt32.ofNat rot))
    (UInt32.shiftLeft xs (UInt32.ofNat ((32 - rot) % 32)))
  (out.toUInt64, { state := newState })

/-- `[0, 1)` 的均勻亂數（32 位元精度，約 2.3e-7）。 -/
def nextFloat (r : Rng) : Float × Rng :=
  let (x, r') := next r
  (x.toNat.toFloat / 4294967296.0, r')

/-- `[0, n)` 的整數亂數。照 `pcg32_boundedrand_r` 以拒絕取樣避免模數偏差。 -/
def nextBounded (r : Rng) (n : Nat) : Nat × Rng := Id.run do
  if n <= 1 then
    return (0, r)
  let threshold := (4294967296 - n) % n
  let mut r' := r
  for _ in [0:100] do
    let (x, r'') := next r'
    r' := r''
    if x.toNat >= threshold then
      return (x.toNat % n, r')
  -- 連續 100 次被捨棄（機率可忽略）：退回模數法
  let (x, r'') := next r'
  return (x.toNat % n, r'')

/-- 均勻分佈 `[a, b)` 的帶狀態版本。 -/
def runifWith (r : Rng) (a : Float := 0) (b : Float := 1) : Float × Rng :=
  let (u, r') := nextFloat r
  (a + (b - a) * u, r')

/-- 常態亂數（Box–Muller 變換）的帶狀態版本。 -/
def rnormWith (r : Rng) (mean : Float := 0) (sd : Float := 1) : Float × Rng :=
  let (u1, r1) := nextFloat r
  let (u2, r2) := nextFloat r1
  let u1 := if u1 == 0 then 1e-16 else u1
  let z := Float.sqrt (-2 * Float.log u1) * Float.cos (2 * 3.141592653589793 * u2)
  (mean + sd * z, r2)

/-- 指數亂數（反變換法）的帶狀態版本。 -/
def rexpWith (r : Rng) (rate : Float := 1) : Float × Rng :=
  let (u, r') := nextFloat r
  (-Float.log (1 - u) / rate, r')

/-- 卜瓦松亂數（Knuth 演算法；λ 很大時用常態近似）的帶狀態版本。 -/
def rpoisWith (r : Rng) (lambda : Float) : Nat × Rng := Id.run do
  if lambda <= 0 then
    return (0, r)
  if lambda > 700 then
    let (z, r') := rnormWith r lambda (Float.sqrt lambda)
    return (z.round.toUInt64.toNat, r')
  let l := Float.exp (-lambda)
  let mut k := 0
  let mut prod := 1.0
  let mut r' := r
  while prod > l do
    let (u, r'') := nextFloat r'
    prod := prod * u
    k := k + 1
    r' := r''
  return (k - 1, r')

/-- 二項亂數（size 次白努利試驗）的帶狀態版本。 -/
def rbinomWith (r : Rng) (size : Nat) (prob : Float) : Nat × Rng := Id.run do
  let mut k := 0
  let mut r' := r
  for _ in [0:size] do
    let (u, r'') := nextFloat r'
    if u < prob then k := k + 1
    r' := r''
  return (k, r')

/-- 幾何亂數（成功前的失敗次數）的帶狀態版本。 -/
def rgeomWith (r : Rng) (prob : Float) : Nat × Rng := Id.run do
  let mut k := 0
  let mut ok := false
  let mut r' := r
  while !ok do
    let (u, r'') := nextFloat r'
    r' := r''
    if u < prob then ok := true else k := k + 1
  return (k, r')

/-- 多項亂數（逐類別二項抽樣：剩餘數量、剩餘機率）的帶狀態版本，
    回傳各類別次數。 -/
def rmultinomWith (r : Rng) (n : Nat) (prob : Array Float) : Array Nat × Rng := Id.run do
  let sp := prob.foldl (· + ·) 0
  let mut remaining := n
  let mut pRem := sp
  let mut out : Array Nat := Array.replicate prob.size 0
  let mut r' := r
  for i in [0:prob.size] do
    if i == prob.size - 1 then
      out := out.set! i remaining
    else
      let pi := prob[i]! / pRem
      let (k, r'') := rbinomWith r' remaining pi
      out := out.set! i k
      remaining := remaining - k
      pRem := pRem - prob[i]!
      r' := r''
  return (out, r')

/-- 抽樣：從 `x` 抽 `n` 個（`replace` = true 可放回、false 不可放回），
    類似 R 的 `sample(x, n, replace)`。不可放回時超過母體大小則取全部。 -/
def sampleWith (r : Rng) (x : Array Float) (n : Nat) (replace : Bool := false) :
    Array Float × Rng := Id.run do
  if replace then
    let mut out := #[]
    let mut r' := r
    for _ in [0:n] do
      let (k, r'') := nextBounded r' x.size
      out := out.push x[k]!
      r' := r''
    return (out, r')
  else
    let nTake := min n x.size
    let mut idx := Array.range x.size
    let mut r' := r
    for i in [0:nTake] do
      let (j0, r'') := nextBounded r' (x.size - i)
      let j := j0 + i
      let tmp := idx[i]!
      idx := idx.set! i idx[j]!
      idx := idx.set! j tmp
      r' := r''
    return ((idx.take nTake).map (fun i => x[i]!), r')

/-- 決定性地洗牌 `0..n-1`（Fisher–Yates），帶狀態版本。 -/
def shuffledIndicesWith (r : Rng) (n : Nat) : Array Nat × Rng := Id.run do
  let mut idx := Array.range n
  let mut r' := r
  for i in [0:n] do
    let (j0, r'') := nextBounded r' (n - i)
    let j := j0 + i
    let tmp := idx[i]!
    idx := idx.set! i idx[j]!
    idx := idx.set! j tmp
    r' := r''
  return (idx, r')

/-- 以種子直接洗牌 `0..n-1`（方便包裝）。 -/
def shuffledIndices (n : Nat) (seed : UInt64) : Array Nat :=
  (shuffledIndicesWith (setSeed seed) n).1

end Rng

end Lib
