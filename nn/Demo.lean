import NN

open Tensor NN

-- 1. 線性迴歸：y = 2x + 1
def xs : NDArray Float := { shape := #[4, 1], data := #[0.0, 1.0, 2.0, 3.0] }
def ys : NDArray Float := { shape := #[4, 1], data := #[1.0, 3.0, 5.0, 7.0] }

def linModel : Sequential := { layers := [linearLayer 1 1 42] }

#eval (fit linModel 0.05 xs ys 500).toOption.map (·.2)
#eval (fit linModel 0.05 xs ys 500).toOption.map (·.1.params)

-- 2. XOR：兩層 MLP（tanh 隱藏層 + sigmoid 輸出）
def xorX : NDArray Float := { shape := #[4, 2], data := #[0, 0, 0, 1, 1, 0, 1, 1] }
def xorY : NDArray Float := { shape := #[4, 1], data := #[0, 1, 1, 0] }

def mlp : Sequential :=
  { layers := [linearLayer 2 8 1, .tanh, linearLayer 8 1 7, .sigmoid] }

#eval (fit mlp 0.5 xorX xorY 3000).toOption.map (·.2)
#eval ((fit mlp 0.5 xorX xorY 3000).toOption.bind fun r => (predict r.1 xorX).toOption)

-- 3. 自動微分：y = sum((x·w)²)，對 x 取梯度
def gradDemo : Except String (List (Array Float)) := do
  let act : M Var := do
    let x ← input (NDArray.ofList2D [[1.0, 2.0]] |>.toOption.get!)
    let w ← param (NDArray.ofList2D [[3.0], [4.0]] |>.toOption.get!)
    let y ← matmul x w
    let sq ← mul y y
    sum sq
  let (loss, tape) ← act.run #[]
  let grads ← backward tape loss
  pure (paramGrads tape grads |>.map (fun g => g.data))
-- 預期輸出 [#[22.0, 44.0]]：dL/dw = 2·y·x，y = 11
#eval gradDemo

-- 4. minibatch 訓練：XOR 改用 fitMiniBatch（批大小 2、每 epoch 以 randPerm 洗牌）
def fitMb : Except String FitResult := fitMiniBatch mlp 0.5 xorX xorY 2 1500 42
def fitMb' : Except String FitResult := fitMiniBatch mlp 0.5 xorX xorY 2 1500 42

-- 每 epoch 平均 loss 的前 3 與後 3 值（應遞減收斂）
#eval fitMb.toOption.map fun r =>
  (r.losses.toList.take 3, r.losses.toList.drop (r.losses.size - 3))
-- 同 seed 完全可重現
#eval fitMb.toOption.map (·.losses) == fitMb'.toOption.map (·.losses)
-- 最終預測應接近 [0, 1, 1, 0]
#eval fitMb.toOption.bind fun r => (predict r.model xorX).toOption

-- 5. 正規化與排程（第三階段）
-- 5a. 學習率排程（StepLR）：每 100 步乘 0.5
#eval (stepLR 0.1 100 0.5 1, stepLR 0.1 100 0.5 100, stepLR 0.1 100 0.5 250)
-- 預期 (0.1, 0.05, 0.025)

-- 5b. weight decay（SGD）：零梯度時參數應向 0 收縮：1 − 0.1·(0 + 0.5·1) = 0.95
#eval ((sgdUpdateWd 0.1 0.5 [{ shape := #[1], data := #[1.0] }]
         [{ shape := #[1], data := #[0.0] }]).toOption.map (fun ps => ps.head!.data.toList))

-- 5c. AdamW（decoupled）：零梯度時動量不受 wd 影響、參數收縮：1 − 0.1·0.5·1 = 0.95
#eval ((adamParamWd 0.1 0.9 0.999 1e-8 0.5 1
         { shape := #[1], data := #[1.0] } { shape := #[1], data := #[0.0] }
         { shape := #[1], data := #[0.0] } { shape := #[1], data := #[0.0] }).toOption.map
         fun r => (r.1.data.toList, r.2.1.data.toList, r.2.2.data.toList))
-- 預期 ([0.95], 動量仍為 [0, 0])

-- 5d. dropout 梯度檢查：loss = Σ maskᵢ·xᵢ²，dL/dxᵢ = maskᵢ·2xᵢ
--     遮罩 [2,0,2,2]（pDrop=0.5 的 inverted 遮罩，一個位置丟掉）
def dropoutGradDemo : Except String (List (Array Float)) := do
  let mask : NDArray Float := { shape := #[2, 2], data := #[2.0, 0.0, 2.0, 2.0] }
  let act : M Var := do
    let x ← param { shape := #[2, 2], data := #[1.0, 2.0, 3.0, 4.0] }
    let d ← dropoutVar x mask
    let e ← mul d x
    sum e
  let (loss, tape) ← act.run #[]
  let grads ← backward tape loss
  pure (paramGrads tape grads |>.map (fun g => g.data))
-- 前向 loss = 2·(1+9+16) = 52；梯度 = [2·2·1, 0, 2·2·3, 2·2·4] = [4, 0, 12, 16]
#eval dropoutGradDemo
#eval dropoutGradDemo.toOption.bind (fun gs => gs.head?.map (fun g => g.toList))

-- 5e. dropoutMask：值只會是 0 或 1/(1-pDrop)
#eval (dropoutMask #[4] 0.5 (Lib.Rng.setSeed 3)).1.data.toList
