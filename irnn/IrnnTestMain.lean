import IRNN.Optim
import IRNN.Layers

/-! # IRNN 測試：加速正確性、數值梯度檢查、XOR 訓練 -/

open IRNN IR

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def lossOf (e : Except String Float) : Float :=
  match e with
  | .ok l => l
  | .error _ => 0

def closeTo (a b : Float) : Bool :=
  let diff := Float.abs (a - b)
  let mag := if Float.abs a > Float.abs b then Float.abs a else Float.abs b
  let ref := if mag > 1.0 then mag else 1.0
  diff < 1e-4 * ref

def main : IO Unit := do
  let mut results : Array Bool := #[]

  -- 1) JIT 加速 add：與純 Lean 參考一致
  let n := 20000
  let a := { shape := #[n], data := (Array.range n).map (fun i => Float.ofNat i / 7.0 + 0.1) }
  let b := { shape := #[n], data := (Array.range n).map (fun i => Float.ofNat (n - i) / 11.0) }
  let rAdd ← binAccel .add (· + ·) a b
  let refAdd := (Tensor.map2 (· + ·) a b).toOption.getD (Tensor.zeros #[n])
  results := results.push (← check "加速 add：與參考一致"
    ((rAdd.data.zip refAdd.data).all (fun p => closeTo p.1 p.2)))

  -- 2) JIT 加速 relu / sigmoid
  let rRelu ← unAccel .relu (fun x => if x > 0 then x else 0) a
  let refRelu := Tensor.map1 (fun x => if x > 0 then x else 0) a
  results := results.push (← check "加速 relu：與參考一致"
    ((rRelu.data.zip refRelu.data).all (fun p => closeTo p.1 p.2)))
  let rSig ← unAccel .sigmoid (fun x => 1 / (1 + Float.exp (-x))) a
  let refSig := Tensor.map1 (fun x => 1 / (1 + Float.exp (-x))) a
  results := results.push (← check "加速 sigmoid：與參考一致"
    ((rSig.data.zip refSig.data).all (fun p => closeTo p.1 p.2)))

  -- 3) 廣播：[2,3] + [3]
  let m1 := { shape := #[2, 3], data := #[1.0, 2.0, 3.0, 4.0, 5.0, 6.0] }
  let v1 := { shape := #[3], data := #[10.0, 20.0, 30.0] }
  let rB ← binAccel .add (· + ·) m1 v1
  results := results.push (← check "廣播 add [2,3]+[3]"
    (rB.shape == #[2, 3] && rB.data == #[11.0, 22.0, 33.0, 14.0, 25.0, 36.0]))

  -- 4) GPU matmul（128×128，超過門檻走 MPS）
  let s := 128
  let ma := { shape := #[s, s], data := (Array.range (s * s)).map (fun i => Float.ofNat (i % 7) + 0.1) }
  let mb := { shape := #[s, s], data := (Array.range (s * s)).map (fun i => Float.ofNat (i % 11) + 0.3) }
  let gpuOut ← matmulAccel ma mb
  let cpuOut := (Tensor.matmul ma mb).toOption.getD (Tensor.zeros #[s, s])
  let maxErr := (gpuOut.data.zip cpuOut.data).foldl (fun acc p =>
    let d := Float.abs (p.1 - p.2)
    if d > acc then d else acc) 0.0
  IO.println s!"  GPU matmul {s}×{s} max err: {maxErr}"
  results := results.push (← check "GPU matmul：與 CPU 一致（max err < 1e-3）" (maxErr < 1.0e-3))

  -- 5) 數值梯度檢查（MLP 2→3→1，tanh）
  let X := { shape := #[2, 2], data := #[0.5, -0.2, 1.5, 0.8] }
  let Y := { shape := #[2, 1], data := #[0.3, -0.7] }
  let W1 := randTensor #[2, 3] 0.5 42
  let B1 := randTensor #[1, 3] 0.1 43
  let W2 := randTensor #[3, 1] 0.5 44
  let B2 := randTensor #[1, 1] 0.1 45
  let l1 ← Linear.ofTensors W1 B1
  let l2 ← Linear.ofTensors W2 B2
  let ls := #[l1, l2]
  -- 解析梯度
  let grads ← (do
    let x ← inputV X
    let out ← mlpV ls x tanhV
    let t ← inputV Y
    mse out t).run #[] >>= fun (loss, tape) => backwardTape tape loss.id
  let w1id ← l1.wId.get
  let gW1 := (grads.getD w1id none).getD (Tensor.zeros #[2, 3])
  -- 數值梯度
  let eps := 1.0e-3
  let mut numGrad : Array Float := Array.replicate W1.data.size 0
  for i in [0:W1.data.size] do
    let wp : Tensor := { W1 with data := W1.data.set! i (W1.data.getD i 0 + eps) }
    let wm : Tensor := { W1 with data := W1.data.set! i (W1.data.getD i 0 - eps) }
    let lwp ← Linear.ofTensors wp B1
    let lwm ← Linear.ofTensors wm B1
    let lp := lossOf (← evalLoss #[lwp, l2] tanhV X Y)
    let lm := lossOf (← evalLoss #[lwm, l2] tanhV X Y)
    numGrad := numGrad.set! i ((lp - lm) / (2 * eps))
  let gradOk := (gW1.data.zip numGrad).foldl (fun acc p =>
    acc && Float.abs (p.1 - p.2) < 0.02) true
  results := results.push (← check "數值梯度檢查（∂L/∂W1）" gradOk)

  -- 6) XOR 訓練（MLP 2→8→1，tanh + Adam）
  let xorX : Tensor := { shape := #[4, 2], data := #[0, 0, 0, 1, 1, 0, 1, 1] }
  let xorY : Tensor := { shape := #[4, 1], data := #[0, 1, 1, 0] }
  let xl1 ← Linear.create 2 8 7
  let xl2 ← Linear.create 8 1 8
  let xls := #[xl1, xl2]
  let opt ← Adam.create 0.05
  let mut finalLoss := 1.0e9
  for _ in [0:3000] do
    match ← trainStep xls tanhV xorX xorY (Adam.update opt xls) with
    | .ok l => finalLoss := l
    | .error e => throw (IO.userError s!"訓練失敗：{e}")
  -- 預測檢查
  let (pred, _) ← (do
    let x ← inputV xorX
    mlpV xls x tanhV).run #[]
  let maxPredErr := (pred.value.data.zip xorY.data).foldl (fun acc p =>
    let d := Float.abs (p.1 - p.2)
    if d > acc then d else acc) 0.0
  IO.println s!"  XOR 最終損失: {finalLoss}，最大預測誤差: {maxPredErr}"
  results := results.push (← check "XOR 訓練收斂（loss < 0.05 且預測誤差 < 0.25）"
    (finalLoss < 0.05 && maxPredErr < 0.25))

  -- 7) SGD 線性迴歸：y = 2x，50 步後損失應收斂
  let regX : Tensor := { shape := #[4, 1], data := #[1.0, 2.0, 3.0, 4.0] }
  let regY : Tensor := { shape := #[4, 1], data := #[2.0, 4.0, 6.0, 8.0] }
  let rl ← Linear.create 1 1 99
  let rls := #[rl]
  let mut l0 := 1.0e9
  let mut lEnd := 0.0
  for k in [0:50] do
    match ← trainStep rls tanhV regX regY (sgdStep 0.01 rls) with
    | .ok l => if k == 0 then l0 := l else lEnd := l
    | .error e => throw (IO.userError s!"訓練失敗：{e}")
  IO.println s!"  SGD 線性迴歸損失: {l0} → {lEnd}"
  results := results.push (← check "SGD 訓練（線性迴歸 50 步損失下降且 < 0.1）" (lEnd < l0 && lEnd < 0.1))

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
