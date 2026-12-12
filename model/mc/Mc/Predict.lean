import Mc.Summary

/-! # 後驗預測（仿 `pm.sample_posterior_predictive`）

對每一筆後驗抽樣（所有鏈合併）：以該抽樣的潛變數值計算父節點的值，
再由觀測節點的分布重新抽樣，得到「若重做一次實驗，資料會長什麼樣子」。 -/

namespace Mc

/-- 後驗預測抽樣。回傳 [後驗抽樣][資料點]，資料點數同該觀測節點的資料長度。
若 `name` 不是觀測節點則回傳空陣列。 -/
def posteriorPredictive (m : Model) (t : Trace) (name : String) (seed : UInt64 := 7) :
    Array (Array Float) := Id.run do
  let some idx := m.nodes.findIdx? (·.name == name) | return #[]
  let nd := m.nodes[idx]!
  let n ← match nd.kind with
    | .observed data _ => pure data.size
    | _ => return #[]
  let mut rng := Rng.init seed
  let mut out : Array (Array Float) := #[]
  for lat in t.pooledDraws do
    let (_, vals) := m.eval lat
    let pv := nd.parents.map fun j => vals[j]!
    let d := match nd.kind with
      | .observed _ mk => mk pv
      | _ => Dist.normal 0.0 1.0   -- 不會發生（上面已檢查）
    let mut row : Array Float := #[]
    for _ in [0:n] do
      let (x, r') := d.sample rng
      rng := r'
      row := row.push x
    out := out.push row
  return out

end Mc
