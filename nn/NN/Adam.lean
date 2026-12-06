import NN.Transformer

namespace NN
open Tensor

/-- Adam 超參數（`wd` 為 decoupled weight decay，0 表示不使用）。 -/
structure AdamCfg where
  lr : Float := 0.01
  beta1 : Float := 0.9
  beta2 : Float := 0.999
  eps : Float := 1e-8
  wd : Float := 0.0

/-- 單一參數的 Adam 更新，回傳新參數、一階動量、二階動量。 -/
def adamParam (lr b1 b2 eps : Float) (t : Nat) (p g m v : NDArray Float) :
    Except String (NDArray Float × NDArray Float × NDArray Float) := do
  let m' ← NDArray.zipWith (fun (a b : Float) => b1 * a + (1 - b1) * b) m g
  let v' ← NDArray.zipWith (fun (a b : Float) => b2 * a + (1 - b2) * b * b) v g
  let c1 := 1 - Float.pow b1 t.toFloat
  let c2 := 1 - Float.pow b2 t.toFloat
  let delta ← NDArray.zipWith
    (fun (mi vi : Float) => lr * (mi / c1) / (Float.sqrt (vi / c2) + eps)) m' v'
  let p' ← NDArray.sub p delta
  pure (p', m', v')

/-- 對整個參數列表做一次 Adam 更新。 -/
def adamStep (lr b1 b2 eps : Float) (t : Nat) :
    List (NDArray Float) → List (NDArray Float) → List (NDArray Float × NDArray Float) →
    Except String (List (NDArray Float) × List (NDArray Float × NDArray Float))
  | p :: ps, g :: gs, (m, v) :: st => do
    let (p', m', v') ← adamParam lr b1 b2 eps t p g m v
    let (ps', st') ← adamStep lr b1 b2 eps t ps gs st
    pure (p' :: ps', (m', v') :: st')
  | _, _, _ => pure ([], [])

/-- 單一參數的 AdamW 更新（decoupled weight decay）：先做 Adam 的動量更新，
    再額外減去 `lr · wd · p`（不把 wd 混入梯度，動量不受影響）。 -/
def adamParamWd (lr b1 b2 eps wd : Float) (t : Nat) (p g m v : NDArray Float) :
    Except String (NDArray Float × NDArray Float × NDArray Float) := do
  let (pAdam, m', v') ← adamParam lr b1 b2 eps t p g m v
  let p' ← NDArray.zipWith (fun (a b : Float) => a - lr * wd * b) pAdam p
  pure (p', m', v')

/-- 對整個參數列表做一次 AdamW 更新。 -/
def adamStepWd (lr b1 b2 eps wd : Float) (t : Nat) :
    List (NDArray Float) → List (NDArray Float) → List (NDArray Float × NDArray Float) →
    Except String (List (NDArray Float) × List (NDArray Float × NDArray Float))
  | p :: ps, g :: gs, (m, v) :: st => do
    let (p', m', v') ← adamParamWd lr b1 b2 eps wd t p g m v
    let (ps', st') ← adamStepWd lr b1 b2 eps wd t ps gs st
    pure (p' :: ps', (m', v') :: st')
  | _, _, _ => pure ([], [])

/-- 初始化 Adam 狀態（動量皆為零）。 -/
def initAdam (params : List (NDArray Float)) : List (NDArray Float × NDArray Float) :=
  params.map fun p =>
    ((NDArray.zeros p.shape : NDArray Float), (NDArray.zeros p.shape : NDArray Float))

/-- GPT 的單步訓練：建圖 → 反向傳播 → AdamW 更新（`cfg.wd = 0` 時即一般 Adam）。
    回傳新參數、新狀態與損失。 -/
def gptTrainStep (c : GPTConfig) (cfg : AdamCfg) (t : Nat)
    (params : List (NDArray Float)) (st : List (NDArray Float × NDArray Float))
    (ids targets : Array Nat) :
    Except String (List (NDArray Float) × List (NDArray Float × NDArray Float) × Float) := do
  let (loss, tape) ← (gptLossGraph c params ids targets).run #[]
  let grads ← backward tape loss
  let (ps', st') ←
    adamStepWd cfg.lr cfg.beta1 cfg.beta2 cfg.eps cfg.wd t params (paramGrads tape grads) st
  pure (ps', st', loss.value.data.getD 0 0)

end NN
