import PPO
import Cli

/-! # world_ppo：Lean 版 PPO（離散與連續動作）

用法（在儲存庫根目錄執行）：

  lake exe world_ppo --env <環境 id> [--mode train] [訓練參數]    # 訓練（預設）
  lake exe world_ppo --env <環境 id> --mode eval [--episodes N]  # 評估：確定性策略，不顯示畫面
  lake exe world_ppo --env <環境 id> --mode play [--episodes N]  # 播放：每一步顯示畫面
  lake exe world_ppo --selftest                                  # 梯度檢查（連續與離散）

訓練參數（皆可省略，括號內為預設值）：
  --minutes 10      時間預算（分鐘）
  --lr 3e-4         初始學習率（線性衰減到 10%）
  --rollout 2048    每次更新取樣的步數
  --epochs 10       每次更新的 PPO 迭代次數
  --minibatch 64    小批次大小
  --hidden 64       隱藏層寬度
  --seed 0          隨機種子
  --resume          從存檔接續訓練（環境與隱藏層寬度須與存檔相符）
  --no-obs-norm     關閉觀測正規化（例如 FrozenLake 的 one-hot 觀測）

共用參數：
  --env id          環境（CartPole-v1、FrozenLake-v1 為原生實作；其餘經 Python 橋接）
  --save path       存檔路徑（預設 `ai/weights/<環境>_ppo.bin`）
  --episodes N      評估回合數（預設 100）或播放回合數（預設 3）

訓練每分鐘與結束時各存檔一次。 -/

open PPO
open IR IRNN

/-- PPO 損失的梯度檢查：解析梯度與有限差分比較（數個參數的前幾個元素）。
    `discrete = true` 時動作為 one-hot，網路輸出 logits。 -/
def gradCheck (discrete : Bool) : IO Bool := do
  -- 前向經 Cranelift JIT 為 float32，有限差分的步長不能太小（否則被捨入誤差淹沒）：
  -- 步長 1e-3、相對容許誤差 1e-2（與卷積梯度檢查相同的理由）
  let D := 3
  let A := if discrete then 3 else 2
  let H := 8
  let B := 5
  let net ← Net.create D A H 7 discrete
  let obs : Tensor := { shape := #[B, D], data := (Array.range (B * D)).map fun i => Float.sin (i.toFloat * 0.7) }
  let act : Tensor :=
    if discrete then
      { shape := #[B, A], data := (Array.range (B * A)).map fun i => if i % A == (i / A) % A then 1.0 else 0.0 }
    else
      { shape := #[B, A], data := (Array.range (B * A)).map fun i => Float.cos (i.toFloat) * 0.8 }
  let oldLp : Tensor := { shape := #[B, 1], data := Array.replicate B 0.0 }
  let adv : Tensor := { shape := #[B, 1], data := (Array.range B).map fun i => Float.sin (i.toFloat + 1.0) }
  let ret : Tensor := { shape := #[B, 1], data := (Array.range B).map fun i => Float.cos (i.toFloat * 0.3) }
  let lossAt : IO Float := do
    let ((l, _), _) ← (ppoLoss net B 0.2 obs act oldLp adv ret).run #[]
    pure (l.value.data.getD 0 0.0)
  let ((loss, ids), tape) ← (ppoLoss net B 0.2 obs act oldLp adv ret).run #[]
  let grads ← backwardTape tape loss.id
  let gs := ids.map fun id => grads.getD id none
  let mut ok := true
  let mut maxErr := 0.0
  for i in [0, 1, 4, 6, 12] do
    let t0 := (← net.ref.get)[i]!
    for j in [0:min 3 t0.data.size] do
      let eps := 1e-3
      let bump (d : Float) : Tensor := { t0 with data := t0.data.set! j (t0.data[j]! + d) }
      let setP (t : Tensor) : IO Unit := do
        net.ref.modify fun ps => ps.set! i t
      setP (bump eps)
      let lp ← lossAt
      setP (bump (-eps))
      let lm ← lossAt
      setP t0
      let num := (lp - lm) / (2 * eps)
      let ana := match gs[i]! with
        | some g => g.data.getD j 0.0
        | none => 0.0
      let err := Float.abs (num - ana)
      maxErr := max maxErr err
      if err > 1e-2 * (1.0 + Float.abs num) then ok := false
  IO.println s!"  {if discrete then "離散" else "連續"}：梯度最大誤差 {maxErr}"
  pure ok

def selfTest : IO UInt32 := do
  let okC ← gradCheck false
  IO.println s!"{if okC then "PASS" else "FAIL"}  PPO 連續動作損失的梯度與有限差分一致"
  let okD ← gradCheck true
  IO.println s!"{if okD then "PASS" else "FAIL"}  PPO 離散動作損失的梯度與有限差分一致"
  pure (if okC && okD then 0 else 1)

def spec : Cli.Command where
  name := "world_ppo"
  help := "Lean 版 PPO 訓練／評估／播放（離散與連續動作）"
  version := some "1.9.0"
  options := [
    { name := "env", type := .string, metavar := some "ID",
      help := "環境 id（--selftest 時可省略）" },
    { name := "mode", type := .enum ["train", "eval", "play"],
      default := some "train", help := "train 訓練；eval 評估；play 播放" },
    { name := "minutes", type := .float, default := some "10",
      help := "訓練時間預算（分鐘）" },
    { name := "lr", type := .float, default := some "3e-4",
      help := "初始學習率（線性衰減到 10%）" },
    { name := "rollout", type := .int, default := some "2048",
      help := "每次更新取樣的步數" },
    { name := "epochs", type := .int, default := some "10",
      help := "每次更新的 PPO 迭代次數" },
    { name := "minibatch", type := .int, default := some "64",
      help := "小批次大小" },
    { name := "hidden", type := .int, default := some "64",
      help := "隱藏層寬度" },
    { name := "seed", type := .int, default := some "0", help := "隨機種子" },
    { name := "resume", type := .flag, help := "從存檔接續訓練" },
    { name := "no-obs-norm", type := .flag,
      help := "關閉觀測正規化" },
    { name := "save", type := .string, metavar := some "PATH",
      help := "存檔路徑（預設 ai/weights/<環境>_ppo.bin）" },
    { name := "episodes", type := .int,
      help := "評估回合數（預設 100）或播放回合數（預設 3）" },
    { name := "selftest", type := .flag, help := "梯度檢查（連續與離散）" }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    if p.getFlag "selftest" then
      return (← selfTest)
    let env := p.getString "env"
    if env.isEmpty then
      IO.eprintln "錯誤：必須指定 --env <環境 id>"
      return 2
    let logFn := fun (msg : String) => IO.println msg
    let mode := p.getString "mode" "train"
    match mode with
    | "eval" | "play" =>
      let render := mode == "play"
      let save := match p.getString? "save" with
        | some s => s
        | none => defaultSave env
      let episodes := p.getInt "episodes" (if render then 3 else 100)
      if episodes < 0 then
        IO.eprintln "錯誤：--episodes 需為非負整數"
        return 2
      let (meanR, meanS) ← evaluate save episodes.toNat render logFn
      IO.println s!"平均回報 {meanR}，平均步數 {meanS}（{episodes} 回合）"
      pure 0
    | "train" =>
      let minutes := p.getFloat "minutes" 10.0
      let lr := p.getFloat "lr" 3e-4
      let rollout := p.getInt "rollout" 2048
      let epochs := p.getInt "epochs" 10
      let minibatch := p.getInt "minibatch" 64
      let seed := p.getInt "seed" 0
      let hidden := p.getInt "hidden" 64
      if rollout < 0 || epochs < 0 || minibatch < 0 || seed < 0 || hidden < 0 then
        IO.eprintln "錯誤：--rollout/--epochs/--minibatch/--seed/--hidden 需為非負整數"
        return 2
      let cfg : Cfg :=
        { env := env, minutes := minutes, lr := lr, rollout := rollout.toNat,
          epochs := epochs.toNat, minibatch := minibatch.toNat,
          seed := seed.toNat, hidden := hidden.toNat,
          save := p.getString "save" "",
          resume := p.getFlag "resume",
          normObs := !p.getFlag "no-obs-norm" }
      train cfg logFn
      pure 0
    | _ =>
      IO.eprintln s!"錯誤：未知的 --mode {mode}（可用 train、eval、play）"
      pure 2
