import NN
import Tensor.Typed
import examples.TypedModels

/-! ## nn 形狀型別版測試（roadmap7 #11 第二期）

驗收：形狀版 MLP/GPT 與動態版同參數同輸入數值一致（逐位元）、
訓練 smoke test loss 下降、MNIST 維度（784→128→10）前向形狀串接。

執行（接線前手動編譯 TypedModels）：
```
lake env lean --root=ai/nn -o /tmp/typednn/examples/TypedModels.olean ai/nn/examples/TypedModels.lean
LEAN_PATH=/tmp/typednn:$(lake env printenv LEAN_PATH) lean --run ai/nn/tests/TypedCheck.lean
```
-/

open NN Tensor

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def maxDiff (a b : Array Float) : Float :=
  (a.zip b).foldl (fun acc p => max acc (Float.abs (p.1 - p.2))) 0

def main : IO Unit := do
  let mut results : Array Bool := #[]
  let rng := Lib.Rng.setSeed 7

  -- MLP 形狀版 vs 動態版 Sequential（同參數）
  let mlp : MLP 4 8 3 := MLP.init 4 8 3 11
  let dyn : Sequential := { layers :=
    [.linear mlp.l1.w.val mlp.l1.b.val, .relu,
     .linear mlp.l2.w.val mlp.l2.b.val] }
  let (x, rng) := STensor.randn [5, 4] 0 1 rng
  let typedOut := (mlp.predict x).toOption.getD default
  let dynOut := (NN.predict dyn x.val).toOption.getD default
  results := results.push (← check "MLP 形狀版 vs 動態版逐位元"
    (maxDiff typedOut.val.data dynOut.data == 0
      && typedOut.val.shape == #[5, 3]))

  -- MNIST 維度前向（784→128→10，batch 型別變數）
  let mnistMlp : MLP 784 128 10 := MLP.init 784 128 10 3
  let (xb, rng) := STensor.randn [16, 784] 0 1 rng
  let out := (mnistMlp.predict xb).toOption.getD default
  results := results.push (← check "MLP 784→128→10 batch=16 形狀"
    (out.val.shape == #[16, 10]))
  let (xb1, rng) := STensor.randn [1, 784] 0 1 rng
  let out1 := (mnistMlp.predict xb1).toOption.getD default
  results := results.push (← check "同一 MLP batch=1 形狀"
    (out1.val.shape == #[1, 10]))

  -- MLP 訓練 smoke：XOR 式小資料，loss 下降
  let xs : Mat 4 2 Float := STensor.ofData #[0, 0, 0, 1, 1, 0, 1, 1] (by decide)
  let ys : Mat 4 1 Float := STensor.ofData #[0, 1, 1, 0] (by decide)
  let mut model : MLP 2 8 1 := MLP.init 2 8 1 5
  let mut firstLoss : Float := 0
  let mut lastLoss : Float := 0
  let mut trainOk := true
  for step in [0:200] do
    match model.trainStep 0.5 xs ys with
    | .ok (m', loss) =>
      model := m'
      if step == 0 then firstLoss := loss
      lastLoss := loss
    | .error _ => trainOk := false
  IO.println s!"  MLP XOR loss: {firstLoss} -> {lastLoss}"
  results := results.push (← check "MLP 訓練 200 步 loss 下降"
    (trainOk && lastLoss < firstLoss * 0.5))

  -- GPT 形狀版 vs 動態版（同參數同輸入，logits 逐位元）
  let cfg : GPTConfig := { vocab := 20, dim := 8, ctx := 16 }
  let dynParams := GPTConfig.initParams cfg 13
  let typedParams := (GPTParams.ofList (v := 20) (d := 8) (ctx := 16) (h := 16)
    dynParams).getD default
  let ids : Array Nat := #[1, 5, 3, 19, 0, 7]
  let dynLogits := (gptLogitsValue cfg dynParams ids).toOption.getD default
  let idsFin : Array (Fin 20) := ids.map fun i => ⟨i % 20, by omega⟩
  let typedLogits := (typedParams.gptLogitsValue idsFin (by rw [Array.size_map]; decide)).toOption.getD default
  IO.println s!"  GPT logits max diff: {maxDiff typedLogits.val.data dynLogits.data}"
  results := results.push (← check "GPT 形狀版 vs 動態版 logits 逐位元"
    (maxDiff typedLogits.val.data dynLogits.data == 0
      && typedLogits.val.shape == #[6, 20]))

  -- GPT 參數 roundtrip
  results := results.push (← check "GPTParams toList/ofList roundtrip"
    ((typedParams.toList.zip dynParams).all
      (fun p => p.1.shape == p.2.shape && p.1.data == p.2.data)
      && typedParams.toList.length == dynParams.length))

  -- GPT 損失圖 + 反向 smoke
  let targets : Array (Fin 20) := #[5, 3, 19, 0, 7, 2].map fun i => ⟨i % 20, by omega⟩
  let lossOk : Bool :=
    match (typedParams.gptLossGraph idsFin targets (by rw [Array.size_map]; decide) (by rw [Array.size_map, Array.size_map]; decide)).run #[] with
    | .error _ => false
    | .ok (lossVar, tape) =>
      match NN.backward tape lossVar.var with
      | .error _ => false
      | .ok grads =>
        let pg := NN.paramGrads tape grads
        pg.length == 12
          && lossVar.var.value.data.getD 0 0 > 0
  results := results.push (← check "GPT 損失圖 + 反向（12 組梯度）" lossOk)

  -- 純 STensor attention / gptBlock（4d 前饋，變數序列長）
  let (ax, rng) := STensor.randn [6, 8] 0 0.5 rng
  let (wq, rng) := STensor.randn [8, 8] 0 0.5 rng
  let (wk, rng) := STensor.randn [8, 8] 0 0.5 rng
  let (wv, rng) := STensor.randn [8, 8] 0 0.5 rng
  let (wo, rng) := STensor.randn [8, 8] 0 0.5 rng
  let att := attentionS ax wq wk wv wo
  results := results.push (← check "attentionS 形狀 [6,8]"
    (att.val.shape == #[6, 8]))
  let (w1, rng) := STensor.randn [8, 32] 0 0.5 rng
  let (w2, rng) := STensor.randn [32, 8] 0 0.5 rng
  let block := gptBlockS ax wq wk wv wo w1 w2
    (STensor.ones [8]) (STensor.zeros [8])
    (STensor.zeros [32]) (STensor.zeros [8])
  results := results.push (← check "gptBlockS 形狀 [6,8] 且數值有限"
    (block.val.shape == #[6, 8]
      && block.val.data.all (fun v => v == v && Float.abs v < 1e6)))

  let passed := results.filter id |>.size
  IO.println s!"{passed}/{results.size} checks passed"
  if passed != results.size then
    IO.Process.exit 1
