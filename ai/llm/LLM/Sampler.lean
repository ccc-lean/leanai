import LLM.Model

/-! # 取樣策略（roadmap7 #8）：greedy / temperature / top-k / top-p /
repetition penalty。隨機源內嵌 xoshiro256**（種子可指定；為獨立連結不 import Lib）。 -/

namespace LLM

/-- xoshiro256** RNG（與 Rng 同演算法，內嵌以便獨立連結）。 -/
structure Rng where
  s0 : UInt64
  s1 : UInt64
  s2 : UInt64
  s3 : UInt64
deriving Repr, Inhabited

namespace Rng

private def splitmix (x : UInt64) : UInt64 × UInt64 :=
  let x' := x + 0x9E3779B97F4A7C15
  let z := (x' ^^^ (x' >>> 30)) * 0xBF58476D1CE4E5B9
  let z := (z ^^^ (z >>> 27)) * 0x94D049BB133111EB
  (x', z ^^^ (z >>> 31))

def setSeed (seed : UInt64) : Rng :=
  let (a, s0) := splitmix seed
  let (b, s1) := splitmix a
  let (c, s2) := splitmix b
  let (_, s3) := splitmix c
  ⟨s0, s1, s2, s3⟩

@[inline] private def rotl (x : UInt64) (k : UInt64) : UInt64 :=
  (x <<< k) ||| (x >>> (64 - k))

def next (r : Rng) : UInt64 × Rng :=
  let result := rotl (r.s1 * 5) 7 * 9
  let t := r.s1 <<< 17
  let s2 := r.s2 ^^^ r.s0
  let s3 := r.s3 ^^^ r.s1
  let s1 := r.s1 ^^^ s2
  let s0 := r.s0 ^^^ s3
  let s2 := s2 ^^^ t
  let s3 := rotl s3 45
  (result, ⟨s0, s1, s2, s3⟩)

/-- [0,1) 均勻 Float。 -/
def nextFloat (r : Rng) : Float × Rng :=
  let (v, r') := r.next
  ((v >>> 11).toNat.toFloat / 9007199254740992.0, r')

end Rng

structure SamplerConfig where
  temperature : Float := 0.0   -- 0 = greedy
  topK : Nat := 0              -- 0 = 不限制
  topP : Float := 1.0
  repetitionPenalty : Float := 1.0
deriving Repr, Inhabited

/-- 套用 repetition penalty（HF 語意：正 logit 除、負 logit 乘）。 -/
def applyRepetitionPenalty (logits : Array Float) (history : Array Nat)
    (penalty : Float) : Array Float := Id.run do
  if penalty == 1.0 then return logits
  let mut seen : Std.HashSet Nat := {}
  let mut out := logits
  for tok in history do
    if !seen.contains tok && tok < out.size then
      seen := seen.insert tok
      let v := out[tok]!
      out := out.set! tok (if v > 0.0 then v / penalty else v * penalty)
  return out

def argmax (xs : Array Float) : Nat := Id.run do
  let mut best := 0
  let mut bestVal := xs[0]!
  for i in [1:xs.size] do
    if xs[i]! > bestVal then
      bestVal := xs[i]!
      best := i
  return best

/-- 依設定取樣一個 token。回傳 (token, 新 Rng)。 -/
def sample (cfg : SamplerConfig) (logits0 : Array Float)
    (history : Array Nat) (rng : Rng) : Nat × Rng := Id.run do
  let logits := applyRepetitionPenalty logits0 history cfg.repetitionPenalty
  if cfg.temperature ≤ 0.0 then
    return (argmax logits, rng)
  -- temperature scaling
  let scaled := logits.map (· / cfg.temperature)
  -- 候選集：top-k 或全部
  let mut cand : Array (Nat × Float) := #[]
  if cfg.topK > 0 && cfg.topK < scaled.size then
    -- 部分選擇：反覆取最大（k 小時可接受）
    let mut work := scaled
    for _ in [:cfg.topK] do
      let idx := argmax work
      cand := cand.push (idx, work[idx]!)
      work := work.set! idx (-1.0/0.0)
  else
    for i in [:scaled.size] do
      cand := cand.push (i, scaled[i]!)
    cand := cand.qsort (fun a b => a.2 > b.2)
  -- softmax over candidates
  let maxLogit := cand[0]!.2
  let mut probs : Array (Nat × Float) := #[]
  let mut sum : Float := 0.0
  for (idx, v) in cand do
    let e := Float.exp (v - maxLogit)
    probs := probs.push (idx, e)
    sum := sum + e
  probs := probs.map (fun (idx, e) => (idx, e / sum))
  -- top-p 截斷
  if cfg.topP < 1.0 then
    let mut kept : Array (Nat × Float) := #[]
    let mut cum : Float := 0.0
    for (idx, p) in probs do
      kept := kept.push (idx, p)
      cum := cum + p
      if cum ≥ cfg.topP then break
    let keptSum := kept.foldl (fun s x => s + x.2) 0.0
    probs := kept.map (fun (idx, p) => (idx, p / keptSum))
  -- 依機率抽樣
  let (u, rng') := rng.nextFloat
  let mut cum : Float := 0.0
  for (idx, p) in probs do
    cum := cum + p
    if u < cum then return (idx, rng')
  return (probs[probs.size - 1]!.1, rng')

end LLM
