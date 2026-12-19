import Tensor.Verified

/-! ## Verifiable ML 測試（roadmap8 #9）

三層驗證：
1. 定理本身編譯通過（`Tensor.Verified`，零 sorry）。
2. 數值 sanity：精確算術版與動態 Float 版對照、界的實例檢查。
3. Axiom audit：`#print axioms` 僅標準公理。

執行：`lake env lean --run sci/tensor/tests/VerifiedCheck.lean`
-/

open Tensor Tensor.Verified

-- Axiom audit（應僅 propext / Classical.choice / Quot.sound 子集）
#print axioms transpose_matmul
#print axioms matmul_eyeI
#print axioms vecSum_normalize
#print axioms mlp2_abs_le
#print axioms mlp2_perturb_le
#print axioms quadLoss_gd_descent
#print axioms linRegLoss_expand
#print axioms quantizeRound_error

def check (name : String) (cond : Bool) : IO Unit :=
  if cond then IO.println s!"PASS {name}"
  else throw (IO.userError s!"FAIL {name}")

def main : IO Unit := do
  -- Int matmul 數值（與 Float 動態版對照）
  let a : Mat 2 3 Int := STensor.ofFn fun k => [1, 2, 3, 4, 5, 6][k.val]!
  let b : Mat 3 2 Int := STensor.ofFn fun k => [7, 8, 9, 10, 11, 12][k.val]!
  check "int matmul" ((a.matmul b).val.data == #[58, 64, 139, 154])
  check "transpose_matmul 實例"
    ((a.matmul b).transpose.val.data
      == (b.transpose.matmul a.transpose).val.data)
  check "matmul_eyeI 實例" ((a.matmul (eyeI 3)).val.data == a.val.data)
  check "eyeI_matmul 實例" (((eyeI 2).matmul a).val.data == a.val.data)
  -- relu 性質實例
  check "reluI" (reluI (-3) == 0 && reluI 5 == 5
    && reluI 5 + reluI (-5) == absI 5)
  -- softmax 正規化：權重 [1,2,3] → 和為 1、每項在 (0,1]
  let w : Vec 3 Rat := Vec.ofFn fun i => [1, 2, 3][i.val]!
  let p := normalize w
  check "normalize 和為 1" (vecSum p == 1)
  check "normalize 值" (p.getVec 0 == 1/6 && p.getVec 2 == 1/2)
  -- 與 Float softmaxRows 對照（logits [0, ln2, ln3] 的權重比 1:2:3）
  let logits : Mat 1 3 Float :=
    STensor.ofFn fun k => [0.0, 0.6931471805599453, 1.0986122886681098][k.val]!
  let sf := logits.softmaxRows
  check "softmaxRows ≈ normalize"
    (Float.abs (sf.val.data[0]! - 1.0/6.0) < 1e-9
      && Float.abs (sf.val.data[2]! - 0.5) < 1e-9)
  -- MLP 界實例：W 元素 ≤1、x ≤2 ⇒ 輸出 ≤ m·1·(n·1·2)
  let w1 : Mat 2 2 Rat := STensor.ofFn fun k => [1, -1, 1/2, 1][k.val]!
  let w2 : Mat 1 2 Rat := STensor.ofFn fun k => [1, -1][k.val]!
  let x : Vec 2 Rat := Vec.ofFn fun i => [2, -2][i.val]!
  let y : Vec 2 Rat := Vec.ofFn fun i => [2, -19/10][i.val]!
  let out := mlp2 w1 w2 x
  let outY := mlp2 w1 w2 y
  check "mlp2 輸出界" (absR (out.getVec 0) ≤ 2 * 1 * (2 * 1 * 2))
  check "mlp2 魯棒界（ε=1/10）"
    (absR (out.getVec 0 - outY.getVec 0) ≤ 2 * 1 * (2 * 1 * (1/10)))
  -- 梯度下降收縮實例
  check "quadLoss GD 一步 = 1/4"
    (quadLoss 3 (5 - (1/4) * (2 * (5 - 3))) == (1/4) * quadLoss 3 5)
  -- 量化誤差實例
  check "quantizeRound 誤差 ≤ s/2"
    (absR (37/10 - quantizeRound (1/2) (37/10)) ≤ 1/4)
  check "quantizeFloor 誤差 < s"
    (37/10 - quantizeFloor (1/2) (37/10) < 1/2)
  IO.println "VerifiedCheck 全部通過"
