import IRNN
import Cli

/-! # IRNN 展示程式（對應 `nn/Demo.lean` 的所有範例）

用法：`lake exe irnndemo` -/

open IRNN IR

def runOrFail {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok a => pure a
  | .error msg => throw (IO.userError msg)

def spec : Cli.Command where
  name := "irnndemo"
  help := "IRNN 展示：迴歸、XOR、自動微分、minibatch、正規化、dropout"
  version := some "1.9.0"

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun _ => do
    -- 1. 線性迴歸：y = 2x + 1
    IO.println (Cli.Rich.rule "1. 線性迴歸 y = 2x + 1（SGD 500 步）" 60)
    let xs : Tensor := { shape := #[4, 1], data := #[0.0, 1.0, 2.0, 3.0] }
    let ys : Tensor := { shape := #[4, 1], data := #[1.0, 3.0, 5.0, 7.0] }
    let lin : Sequential := { layers := [linearLayer 1 1 42] }
    let (lm, loss) ← runOrFail (← fit lin 0.05 xs ys 500)
    IO.println s!"最終 loss：{loss}"
    let pred ← runOrFail (← predict lm xs)
    IO.println s!"預測：{pred.data.toList}（應接近 [1, 3, 5, 7]）"

    -- 2. XOR：兩層 MLP（tanh 隱藏層 + sigmoid 輸出）
    IO.println (Cli.Rich.rule "2. XOR：MLP 2→8→1（tanh + sigmoid，SGD 3000 步）" 60)
    let xorX : Tensor := { shape := #[4, 2], data := #[0, 0, 0, 1, 1, 0, 1, 1] }
    let xorY : Tensor := { shape := #[4, 1], data := #[0, 1, 1, 0] }
    let mlp : Sequential :=
      { layers := [linearLayer 2 8 1, .tanh, linearLayer 8 1 7, .sigmoid] }
    let (mm, xloss) ← runOrFail (← fit mlp 0.5 xorX xorY 3000)
    IO.println s!"最終 loss：{xloss}"
    let xpred ← runOrFail (← predict mm xorX)
    IO.println s!"預測：{xpred.data.toList}（應接近 [0, 1, 1, 0]）"

    -- 3. 自動微分：y = sum((x·w)²)，對 w 取梯度
    IO.println (Cli.Rich.rule "3. 自動微分：dL/dw，L = sum((x·w)²)" 60)
    let (loss3, tape) ← runOrFail (← runTape (do
      let x ← inputV ({ shape := #[1, 2], data := #[1.0, 2.0] })
      let w ← paramV ({ shape := #[2, 1], data := #[3.0, 4.0] })
      let y ← matmulV x w
      let sq ← mulV y y
      sumV sq))
    let grads ← backwardTape tape loss3.id
    let gs := paramGrads tape grads
    IO.println s!"loss：{loss3.value.data.toList}（應為 [121]）"
    IO.println s!"梯度：{gs.map (fun g => g.data)}（應為 [#[22.0, 44.0]]：dL/dw = 2·y·x，y = 11）"

    -- 4. minibatch 訓練：XOR 改用 fitMiniBatch（批大小 2、每 epoch 以 randPerm 洗牌）
    IO.println (Cli.Rich.rule "4. Minibatch：XOR，批大小 2、1500 epochs" 60)
    let r ← runOrFail (← fitMiniBatch mlp 0.5 xorX xorY 2 1500 42)
    IO.println s!"前 3 個 epoch 平均 loss：{r.losses.toList.take 3}"
    IO.println s!"後 3 個 epoch 平均 loss：{r.losses.toList.drop (r.losses.size - 3)}"
    let mbPred ← runOrFail (← predict r.model xorX)
    IO.println s!"最終預測：{mbPred.data.toList}（應接近 [0, 1, 1, 0]）"

    -- 5. 正規化與排程
    IO.println (Cli.Rich.rule "5. 學習率排程與 weight decay" 60)
    IO.println s!"StepLR：{stepLR 0.1 100 0.5 1}, {stepLR 0.1 100 0.5 100}, {stepLR 0.1 100 0.5 250}（應為 0.1, 0.05, 0.025）"
    -- weight decay（SGD）：零梯度時參數應向 0 收縮：1 − 0.1·(0 + 0.5·1) = 0.95
    let shrink ← runOrFail (sgdUpdateWd 0.1 0.5 [{ shape := #[1], data := #[1.0] }]
      [{ shape := #[1], data := #[0.0] }])
    IO.println s!"SGD+wd 收縮：{shrink.head!.data.toList}（應為 [0.95]）"
    -- AdamW（decoupled）：零梯度時動量不受 wd 影響、參數收縮：1 − 0.1·0.5·1 = 0.95
    let (pw, (mw, vw)) ← runOrFail (adamParamWd 0.1 0.9 0.999 1.0e-8 0.5 1
      { shape := #[1], data := #[1.0] } { shape := #[1], data := #[0.0] }
      { shape := #[1], data := #[0.0] } { shape := #[1], data := #[0.0] })
    IO.println s!"AdamW 收縮：{pw.data.toList}（應為 [0.95]），動量仍為 [{mw.data.toList}, {vw.data.toList}]"
    -- dropout 梯度檢查：loss = Σ maskᵢ·xᵢ²，dL/dxᵢ = maskᵢ·2xᵢ
    IO.println (Cli.Rich.rule "6. Dropout 梯度檢查" 60)
    let mask : Tensor := { shape := #[2, 2], data := #[2.0, 0.0, 2.0, 2.0] }
    let (dloss, dtape) ← runOrFail (← runTape (do
      let x ← paramV { shape := #[2, 2], data := #[1.0, 2.0, 3.0, 4.0] }
      let d ← dropoutVar x mask
      let e ← mulV d x
      sumV e))
    let dgrads ← backwardTape dtape dloss.id
    let dgs := paramGrads dtape dgrads
    IO.println s!"loss：{dloss.value.data.toList}（應為 [52]）"
    IO.println s!"梯度：{dgs.getD 0 (Tensor.zeros #[]) |>.data.toList}（應為 [4, 0, 12, 16]）"
    let (dm, _) := dropoutMask #[4] 0.5 3
    IO.println s!"dropoutMask（seed 3）：{dm.data.toList}（值只會是 0 或 2）"
    return 0
