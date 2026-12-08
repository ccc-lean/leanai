import IRNN.Autograd

/-! # IRNN 損失函數與 softmax（對應 `NN.Functional`） -/

namespace IRNN
open IR

/-- 每一列的最大值（形狀 [N, 1]），用於數值穩定化。 -/
def rowMax (x : Tensor) : Tensor := Id.run do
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
  let mv ← inputV (rowMax x.value)
  let xs ← subV x mv
  let e ← expV xs
  let s ← sumAxisV e 1
  let l ← logV s
  let l2 ← reshapeV l #[n, 1]
  subV xs l2

/-- softmax = exp(log-softmax)。 -/
def softmaxV (x : Var) : M Var := do
  let ls ← logSoftmax x
  expV ls

/-- 均方誤差：mean((pred - target)²)。 -/
def mseLoss (pred target : Var) : M Var := do
  let d ← subV pred target
  let sq ← mulV d d
  meanV sq

/-- 交叉熵損失。`target` 為 one-hot 編碼的 [N, C] 矩陣。 -/
def crossEntropyLoss (logits target : Var) : M Var := do
  let n := logits.value.shape[0]!
  let lp ← logSoftmax logits
  let p ← mulV target lp
  let s ← sumV p
  scaleV s (-1.0 / Float.ofNat n)

end IRNN
