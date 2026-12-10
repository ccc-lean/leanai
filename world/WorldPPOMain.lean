import World.PPO
import World.Cli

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
  --save path       存檔路徑（預設 `<環境>_ppo.bin`，如 cartpole_ppo.bin）
  --episodes N      評估回合數（預設 100）或播放回合數（預設 3）

訓練每分鐘與結束時各存檔一次。 -/

open World.PPO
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

def usage : String :=
  "用法：lake exe world_ppo --env <環境 id> [--mode train|eval|play] [參數]\n" ++
  "       lake exe world_ppo --selftest\n" ++
  "  --mode train（預設）  訓練；--minutes --lr --rollout --epochs --minibatch --hidden --seed\n" ++
  "                        --resume（接續存檔）、--no-obs-norm（關閉觀測正規化）\n" ++
  "  --mode eval           確定性策略評估，不顯示畫面；--episodes（預設 100）\n" ++
  "  --mode play           確定性策略播放，每步顯示畫面；--episodes（預設 3）\n" ++
  "  共用：--env、--save（預設 <環境>_ppo.bin）、--selftest（梯度檢查）"

def main (args : List String) : IO UInt32 :=
  World.Cli.runCli usage args
    ["--env", "--mode", "--minutes", "--lr", "--rollout", "--epochs", "--minibatch",
     "--hidden", "--seed", "--resume", "--no-obs-norm", "--save", "--episodes", "--selftest"] do
    if args.contains "--selftest" then
      return (← selfTest)
    let env := World.Cli.str args "--env" ""
    if env.isEmpty then
      IO.eprintln "錯誤：必須指定 --env <環境 id>"
      return 1
    let logFn := fun (msg : String) => IO.println msg
    let mode := World.Cli.str args "--mode" "train"
    match mode with
    | "eval" | "play" =>
      let render := mode == "play"
      let save := World.Cli.str args "--save" (defaultSave env)
      let episodes ← World.Cli.nat args "--episodes" (if render then 3 else 100)
      let (meanR, meanS) ← evaluate save episodes render logFn
      IO.println s!"平均回報 {meanR}，平均步數 {meanS}（{episodes} 回合）"
      pure 0
    | "train" =>
      let minutes ← World.Cli.float args "--minutes" 10.0
      let lr ← World.Cli.float args "--lr" 3e-4
      let rollout ← World.Cli.nat args "--rollout" 2048
      let epochs ← World.Cli.nat args "--epochs" 10
      let minibatch ← World.Cli.nat args "--minibatch" 64
      let seed ← World.Cli.nat args "--seed" 0
      let hidden ← World.Cli.nat args "--hidden" 64
      let cfg : Cfg :=
        { env := env, minutes := minutes, lr := lr, rollout := rollout,
          epochs := epochs, minibatch := minibatch, seed := seed, hidden := hidden,
          save := World.Cli.str args "--save" "",
          resume := args.contains "--resume",
          normObs := !args.contains "--no-obs-norm" }
      train cfg logFn
      pure 0
    | _ =>
      IO.eprintln s!"錯誤：未知的 --mode {mode}（可用 train、eval、play）"
      pure 1
