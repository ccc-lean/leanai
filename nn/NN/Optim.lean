import NN.Functional
import NN.Layers

namespace NN
open Tensor

/-- SGD 更新：p ← p - lr · g。 -/
def sgdUpdate (lr : Float) (params grads : List (NDArray Float)) :
    Except String (List (NDArray Float)) :=
  match params, grads with
  | p :: ps, g :: gs => do
    let p' ← NDArray.zipWith (fun (a b : Float) => a - lr * b) p g
    let rest ← sgdUpdate lr ps gs
    pure (p' :: rest)
  | _, _ => pure []

/-- 以 MSE 為損失的前向圖。 -/
def mseGraph (model : Sequential) (x y : NDArray Float) : M Var := do
  let xv ← input x
  let yv ← input y
  let pred ← model.forward xv
  mseLoss pred yv

/-- 單步訓練：建圖 → 反向傳播 → SGD 更新。回傳新模型與損失值。 -/
def trainStep (model : Sequential) (lr : Float) (x y : NDArray Float) :
    Except String (Sequential × Float) := do
  let (loss, tape) ← (mseGraph model x y).run #[]
  let grads ← backward tape loss
  let ps' ← sgdUpdate lr model.params (paramGrads tape grads)
  pure (model.setParams ps', loss.value.data.getD 0 0)

/-- 推論（不建立梯度）。 -/
def predict (m : Sequential) (x : NDArray Float) : Except String (NDArray Float) := do
  let act : M Var := do
    let xv ← input x
    m.forward xv
  let (v, _) ← act.run #[]
  pure v.value

/-- 訓練 `steps` 步，回傳最終模型與最後一步的損失。 -/
def fit (model : Sequential) (lr : Float) (x y : NDArray Float) (steps : Nat) :
    Except String (Sequential × Float) := do
  let mut m := model
  let mut last : Float := 0
  for _ in [0:steps] do
    let (m', l) ← trainStep m lr x y
    m := m'
    last := l
  pure (m, last)

end NN
