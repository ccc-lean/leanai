import Mc.Dist

/-! # 機率模型（仿 PyMC 的 `with pm.Model()` 建模方式）

PyMC：
```python
with pm.Model():
    mu = pm.Normal("mu", 0, 10)
    sigma = pm.HalfNormal("sigma", 1)
    pm.Normal("y", mu, sigma, observed=ys)
```

Lean（`mc`）：
```lean
let m := Mc.model do
  let mu ← Mc.normal "mu" (← Mc.constant "zero" 0) (← Mc.constant "ten" 10)
  let sigma ← Mc.halfNormal "sigma" (← Mc.constant "one" 1)
  let _ ← Mc.observedNormal "y" mu sigma ys
```

節點分三種：
- `latent`：未知量（PyMC 的自由隨機變數），由 MCMC 推論。
- `observed`：已知資料（PyMC 的 `observed=`），貢獻似然函數。
- `det`：確定性變換（PyMC 的 `pm.Deterministic`），例如 `det "x2" #[a] (fun v => 2 * v[0]!)`。

參數以 `RV`（節點索引）傳遞；節點的分布可依父節點的值而定，因此能表達階層模型。
目前限制：每個節點都是純量（不支援向量參數）。 -/

namespace Mc

/-- 節點種類。 -/
inductive Kind where
  /-- 潛變數：父節點值 → 先驗分布。 -/
  | latent (mk : Array Float → Dist)
  /-- 觀測：資料向量與父節點值 → 分布；每個資料點各計一次對數機率。 -/
  | observed (data : Array Float) (mk : Array Float → Dist)
  /-- 確定性變換：父節點值 → 值。 -/
  | det (f : Array Float → Float)

/-- 模型中的一個節點。 -/
structure Node where
  name : String
  parents : Array Nat
  kind : Kind

instance : Inhabited Node :=
  ⟨{ name := "", parents := #[], kind := .det (fun _ => 0.0) }⟩

/-- 隨機變數參考（節點索引）。 -/
abbrev RV := Nat

/-- 已建好的模型。 -/
structure Model where
  nodes : Array Node := #[]

/-- 建模用的狀態單子（PyMC 的 model context）。 -/
abbrev ModelM := StateM Model

/-- 加入一個節點並回傳其參考。 -/
def addNode (n : Node) : ModelM RV :=
  modifyGet fun m => (m.nodes.size, { m with nodes := m.nodes.push n })

def latent (name : String) (parents : Array RV) (mk : Array Float → Dist) : ModelM RV :=
  addNode { name := name, parents := parents, kind := .latent mk }

def observed (name : String) (parents : Array RV) (data : Array Float)
    (mk : Array Float → Dist) : ModelM RV :=
  addNode { name := name, parents := parents, kind := .observed data mk }

def det (name : String) (parents : Array RV) (f : Array Float → Float) : ModelM RV :=
  addNode { name := name, parents := parents, kind := .det f }

/-- 常數節點（PyMC 中直接傳入數字的情形）。 -/
def constant (name : String) (x : Float) : ModelM RV :=
  det name #[] (fun _ => x)

/-! ### 常用的潛變數與觀測的便利函數 -/

def normal (name : String) (mu sigma : RV) : ModelM RV :=
  latent name #[mu, sigma] (fun v => Dist.normal v[0]! v[1]!)

def halfNormal (name : String) (sigma : RV) : ModelM RV :=
  latent name #[sigma] (fun v => Dist.halfNormal v[0]!)

def uniform (name : String) (lo hi : RV) : ModelM RV :=
  latent name #[lo, hi] (fun v => Dist.uniform v[0]! v[1]!)

def exponential (name : String) (rate : RV) : ModelM RV :=
  latent name #[rate] (fun v => Dist.exponential v[0]!)

def observedNormal (name : String) (mu sigma : RV) (data : Array Float) : ModelM RV :=
  observed name #[mu, sigma] data (fun v => Dist.normal v[0]! v[1]!)

def observedBernoulli (name : String) (p : RV) (data : Array Float) : ModelM RV :=
  observed name #[p] data (fun v => Dist.bernoulli v[0]!)

/-- 建立模型（仿 `with pm.Model()`）。 -/
def model (f : ModelM Unit) : Model :=
  (f.run {}).snd

/-! ### 模型的求值 -/

namespace Model

/-- 潛變數節點的索引（依建立順序）。 -/
def latentIdx (m : Model) : Array Nat :=
  (Array.range m.nodes.size).filter fun i =>
    match m.nodes[i]!.kind with
    | .latent _ => true
    | _ => false

/-- 潛變數的名稱（順序同 `latentIdx`）。 -/
def latentNames (m : Model) : Array String :=
  m.latentIdx.map fun i => m.nodes[i]!.name

/-- 依所有潛變數的值（順序同 `latentIdx`）計算每個節點的值與對數聯合機率。 -/
def eval (m : Model) (lat : Array Float) : Float × Array Float := Id.run do
  let n := m.nodes.size
  let mut vals : Array Float := Array.replicate n 0.0
  let mut lp : Float := 0.0
  let mut k := 0
  for i in [0:n] do
    let nd := m.nodes[i]!
    let pv := nd.parents.map fun j => vals[j]!
    match nd.kind with
    | .latent dm =>
      let x := lat[k]!
      k := k + 1
      vals := vals.set! i x
      lp := lp + (dm pv).logpdf x
    | .observed data dm =>
      let d := dm pv
      for x in data do
        lp := lp + d.logpdf x
    | .det f =>
      vals := vals.set! i (f pv)
  return (lp, vals)

/-- 對數聯合機率（只看潛變數的值）。 -/
def logp (m : Model) (lat : Array Float) : Float :=
  (m.eval lat).fst

/-- 從先驗分布抽一組潛變數的值（依序抽樣，父節點先於子節點）。 -/
def priorDraw (m : Model) (r : Rng) : Array Float × Rng := Id.run do
  let n := m.nodes.size
  let mut vals : Array Float := Array.replicate n 0.0
  let mut out : Array Float := #[]
  let mut rng := r
  for i in [0:n] do
    let nd := m.nodes[i]!
    let pv := nd.parents.map fun j => vals[j]!
    match nd.kind with
    | .latent dm =>
      let (x, r') := (dm pv).sample rng
      rng := r'
      vals := vals.set! i x
      out := out.push x
    | .observed _ _ => pure ()
    | .det f => vals := vals.set! i (f pv)
  return (out, rng)

end Model
end Mc
