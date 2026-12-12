import Mc.Sample

/-! # 摘要統計（仿 ArviZ 的 `az.summary`）

- mean、sd、5%／50%／95% 分位數（所有鏈合併）
- ess：有效樣本數（以鏈平均的自相關估計，Geyer 初始正序列的截斷）
- rhat：Gelman–Rubin 統計量（需至少 2 條鏈；接近 1 表示鏈已收斂） -/

namespace Mc

/-- 一個潛變數的摘要。 -/
structure Stats where
  mean : Float
  sd : Float
  q05 : Float
  q50 : Float
  q95 : Float
  ess : Float
  rhat : Float

def mean (xs : Array Float) : Float :=
  if xs.isEmpty then 0.0 else xs.foldl (· + ·) 0.0 / xs.size.toFloat

/-- 樣本變異數（除以 n-1）。 -/
def variance (xs : Array Float) : Float :=
  let n := xs.size
  if n < 2 then 0.0
  else
    let mu := mean xs
    (xs.foldl (fun acc x => acc + (x - mu) * (x - mu)) 0.0) / (n - 1).toFloat

/-- 分位數（線性內插），p ∈ [0, 1]。 -/
def quantile (xs : Array Float) (p : Float) : Float :=
  if xs.isEmpty then 0.0
  else
    let s := xs.qsort (fun a b => decide (a < b))
    let pos := p * (s.size - 1).toFloat
    let lo := pos.floor
    let i := lo.toUInt64.toNat
    let frac := pos - lo
    if i + 1 < s.size then s[i]! * (1.0 - frac) + s[i+1]! * frac else s[i]!

/-- 鏈內的自共變異數（以鏈平均為中心，除以 n）。 -/
def autocov (xs : Array Float) (mu : Float) (lag : Nat) : Float :=
  let n := xs.size
  if lag ≥ n then 0.0
  else
    let s := (List.range (n - lag)).foldl (fun acc t => acc + (xs[t]! - mu) * (xs[t + lag]! - mu)) 0.0
    s / n.toFloat

/-- 有效樣本數。`chains` 為 [鏈][抽樣]。 -/
def ess (chains : Array (Array Float)) : Float :=
  let m := chains.size
  if m == 0 then 0.0 else
  let n := (chains.map (·.size)).foldl min (chains[0]!.size)
  let total := (m * n).toFloat
  if n < 4 then total else
  let mus := chains.map mean
  -- 鏈平均的自共變異數 γ_k；ρ_k = γ_k / γ_0
  let gamma (k : Nat) : Float :=
    (List.range m).foldl (fun acc c => acc + autocov (chains[c]!.extract 0 n) (mus[c]!) k) 0.0 / m.toFloat
  let g0 := gamma 0
  if g0 ≤ 0.0 then total else
  -- Geyer 初始正序列：成對和 Γ_t = ρ_{2t} + ρ_{2t+1} 取正值時累加
  let rho (k : Nat) := gamma k / g0
  let maxLag := n - 1
  let rec sumTau (t : Nat) (acc : Float) (fuel : Nat) : Float :=
    match fuel with
    | 0 => acc
    | fuel + 1 =>
      if 2 * t + 1 > maxLag then acc else
      let pair := rho (2 * t) + rho (2 * t + 1)
      if pair ≤ 0.0 then acc else sumTau (t + 1) (acc + pair) fuel
  -- τ = -1 + 2·Σ_t Γ_t（Γ_0 = 1 + ρ_1 已包含 ρ_0 = 1）
  let tau := -1.0 + 2.0 * sumTau 0 0.0 n
  let tau := if tau ≤ 1.0 then 1.0 else tau
  min total (total / tau)

/-- Gelman–Rubin R-hat。需至少 2 條鏈，否則回傳 NaN。 -/
def rhat (chains : Array (Array Float)) : Float :=
  let m := chains.size
  if m < 2 then 0.0 / 0.0 else
  let n := (chains.map (·.size)).foldl min (chains[0]!.size)
  if n < 2 then 0.0 / 0.0 else
  let means := chains.map (fun c => mean (c.extract 0 n))
  let vars := chains.map (fun c => variance (c.extract 0 n))
  let grand := mean means
  let b := n.toFloat / (m - 1).toFloat * (means.foldl (fun acc x => acc + (x - grand) * (x - grand)) 0.0)
  let w := mean vars
  let v := (n - 1).toFloat / n.toFloat * w + b / n.toFloat
  if w ≤ 0.0 then 1.0 else Float.sqrt (v / w)

namespace Trace

/-- 某潛變數的摘要。 -/
def summary (t : Trace) (name : String) : Option Stats :=
  let per := t.chainValues name
  if per.isEmpty then none else
  let pooled := per.foldl (· ++ ·) #[]
  some {
    mean := mean pooled,
    sd := Float.sqrt (variance pooled),
    q05 := quantile pooled 0.05,
    q50 := quantile pooled 0.5,
    q95 := quantile pooled 0.95,
    ess := ess per,
    rhat := rhat per }

/-- 文字報表（每列一個潛變數）。 -/
def report (t : Trace) : String :=
  let header := "name        mean       sd       q05       q50       q95       ess     r_hat"
  let rows := t.names.toList.filterMap fun nm =>
    (t.summary nm).map fun s =>
      s!"{nm}  {s.mean}  {s.sd}  {s.q05}  {s.q50}  {s.q95}  {s.ess}  {s.rhat}"
  String.intercalate "\n" (header :: rows)

end Trace
end Mc
