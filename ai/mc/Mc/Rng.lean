/-! # 亂數產生器（SplitMix64）

純函數式：每次抽樣回傳新的狀態，結果可由種子重現（與 `Ct` 的做法一致）。 -/

namespace Mc

/-- 亂數狀態。 -/
structure Rng where
  s : UInt64

namespace Rng

def init (seed : UInt64) : Rng := ⟨seed⟩

/-- SplitMix64 的一步：回傳 (隨機 64 位元, 新狀態)。 -/
def nextU64 (r : Rng) : UInt64 × Rng :=
  let s := r.s + 0x9E3779B97F4A7C15
  let z1 := (s ^^^ (s >>> 30)) * 0xBF58476D1CE4E5B9
  let z2 := (z1 ^^^ (z1 >>> 27)) * 0x94D049BB133111EB
  (z2 ^^^ (z2 >>> 31), ⟨s⟩)

/-- 均勻分布於開區間 (0, 1)（不會得到 0，可安全取 log）。 -/
def uniform (r : Rng) : Float × Rng :=
  let (z, r') := r.nextU64
  (((z >>> 11).toNat.toFloat + 0.5) / 9007199254740992.0, r')

/-- 標準常態（Box–Muller，丟棄第二個變量以保持狀態簡單）。 -/
def stdNormal (r : Rng) : Float × Rng :=
  let (u1, r1) := r.uniform
  let (u2, r2) := r1.uniform
  (Float.sqrt (-2.0 * Float.log u1) * Float.cos (2.0 * 3.141592653589793 * u2), r2)

end Rng
end Mc
