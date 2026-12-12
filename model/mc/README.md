# mc — Lean 4 機率程式設計與 MCMC（仿 PyMC）

以 PyMC 的建模方式描述機率模型，以 Metropolis-within-Gibbs 做後驗抽樣。

| 模組 | 內容 |
|------|------|
| `Mc.Rng` | SplitMix64 亂數、均勻、Box–Muller 常態 |
| `Mc.Dist` | 分布：normal、halfNormal、uniform、exponential、bernoulli（logpdf + sample） |
| `Mc.Model` | 模型建構（`Mc.model do …`）、潛變數／觀測／確定性節點、對數聯合機率、先驗抽樣 |
| `Mc.Sample` | `sample`（多鏈、調校步長）、`Trace` |
| `Mc.Summary` | mean、sd、分位數、ESS、R-hat、`Trace.report` |
| `Mc.Predict` | `posteriorPredictive`（後驗預測） |

```lean
import Mc

open Mc

let m := Mc.model do
  let zero ← constant "zero" 0.0
  let ten ← constant "ten" 10.0
  let one ← constant "one" 1.0
  let mu ← normal "mu" zero ten
  let _ ← observedNormal "y" mu one #[1.2, 0.8, 1.5, 1.1]

let tr := sample m { draws := 2000, tune := 1000, chains := 2 }
IO.println tr.report
```

對應關係：`pm.Model()` → `Mc.model`；`pm.Normal("mu", …)` → `Mc.normal "mu" …`；
`observed=` → `Mc.observedNormal`；`pm.sample` → `Mc.sample`；`az.summary` → `Trace.report`；
`pm.sample_posterior_predictive` → `Mc.posteriorPredictive`。

限制：純量節點（無向量參數）；抽樣器為單變數隨機漫步 Metropolis，沒有 NUTS／HMC。

測試：`lake env lean --run model/mc/tests/Check.lean`（18 項，離線）。
