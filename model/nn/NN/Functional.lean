import NN.Autograd

namespace NN
open Tensor

/-- 均方誤差：mean((pred - target)²)。 -/
def mseLoss (pred target : Var) : M Var := do
  let d ← sub pred target
  let sq ← mul d d
  mean sq

/-- 每一列的最大值（形狀 [N, 1]），用於數值穩定化。 -/
def rowMax (x : NDArray Float) : NDArray Float := Id.run do
  let n := x.shape[0]!
  let c := x.shape[1]!
  let mut out : Array Float := #[]
  for r in [0:n] do
    let mut m := x.data[r * c]!
    for k in [1:c] do
      m := max m x.data[r * c + k]!
    out := out.push m
  return { shape := #[n, 1], data := out }

/-- 沿最後一維（x 須為二維 [N, C]）計算 log-softmax。
    減去每列最大值是數值穩定技巧；log-softmax 對常數平移不變，因此梯度仍正確。 -/
def logSoftmax (x : Var) : M Var := do
  let n := x.value.shape[0]!
  let mv ← input (rowMax x.value)
  let xs ← sub x mv
  let e ← exp xs
  let s ← sumAxis e 1
  let l ← log s
  let l2 ← reshape l #[n, 1]
  sub xs l2

/-- softmax = exp(log-softmax)。 -/
def softmax (x : Var) : M Var := do
  let ls ← logSoftmax x
  exp ls

/-- 交叉熵損失。`target` 為 one-hot 編碼的 [N, C] 矩陣。 -/
def crossEntropyLoss (logits target : Var) : M Var := do
  let n := logits.value.shape[0]!
  let lp ← logSoftmax logits
  let p ← mul target lp
  let s ← sum p
  scale s (-1.0 / n.toFloat)

end NN
