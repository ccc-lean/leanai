import World.PPO

/-! # mujocoppo：Lean 版 PPO（MuJoCo 連續控制）

用法（在儲存庫根目錄執行；Python 套件需求見 `World/Gym.lean`）：

  lake exe mujocoppo --env Walker2d-v5                       # 預設限時 10 分鐘
  lake exe mujocoppo --env Humanoid-v5 --minutes 60
  lake exe mujocoppo --env Humanoid-v5 --resume --minutes 30 # 從存檔接續
  lake exe mujocoppo --env Humanoid-v5 --play                # 開視窗播放（平均動作）
  lake exe mujocoppo selftest                                 # 梯度檢查（有限差分）

其他參數：--lr 3e-4 --rollout 2048 --epochs 10 --minibatch 64 --seed 0 --hidden 64
          --save 路徑（預設依環境命名，如 walker2d_ppo.bin）--episodes 5（播放回合數）-/

open World.PPO
open IR IRNN

def usage : String :=
  "用法：lake exe mujocoppo --env <id> [--minutes M] [--resume] [--play] [其他參數]\n" ++
  "       lake exe mujocoppo selftest"

/-- 解析十進位浮點數（如 `3e-4`、`0.5`、`10`）。 -/
def parseFloat? (s : String) : Option Float :=
  let s := String.ofList s.toList
  let (neg, body) := if s.startsWith "-" then (true, String.ofList (s.toList.drop 1)) else (false, s)
  let (mant, expoStr) := match body.splitOn "e" with
    | [m] => (m, "0")
    | [m, e] => (m, e)
    | _ => ("", "")
  let parts := mant.splitOn "."
  let ip := parts.headD ""
  let fp := if parts.length == 2 then parts[1]! else ""
  if mant.isEmpty || parts.length > 2 then none
  else
    match (if ip.isEmpty then some 0 else ip.toNat?), (if fp.isEmpty then some 0 else fp.toNat?),
          expoStr.toInt? with
    | some iv, some fv, some ev =>
      let v := (Float.ofNat iv + Float.ofNat fv / Float.pow 10.0 fp.length.toFloat)
        * Float.pow 10.0 (Float.ofInt ev)
      some (if neg then -v else v)
    | _, _, _ => none

def optStr (args : List String) (flag : String) (dflt : String) : String :=
  match args.dropWhile (· != flag) with
  | _ :: v :: _ => v
  | _ => dflt

def optNat (args : List String) (flag : String) (dflt : Nat) : Nat :=
  (optStr args flag "").toNat?.getD dflt

def optFloat (args : List String) (flag : String) (dflt : Float) : Float :=
  (parseFloat? (optStr args flag "")).getD dflt

/-- PPO 損失的梯度檢查：解析梯度與有限差分比較（數個參數的前幾個元素）。 -/
def gradCheck : IO Bool := do
  -- 前向經 Cranelift JIT 為 float32，有限差分的步長不能太小（否則被捨入誤差淹沒）：
  -- 步長 1e-3、相對容許誤差 1e-2（與卷積梯度檢查相同的理由）
  let D := 3
  let A := 2
  let H := 8
  let B := 5
  let net ← Net.create D A H 7
  let obs : Tensor := { shape := #[B, D], data := (Array.range (B * D)).map fun i => Float.sin (i.toFloat * 0.7) }
  let act : Tensor := { shape := #[B, A], data := (Array.range (B * A)).map fun i => Float.cos (i.toFloat) * 0.8 }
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
  IO.println s!"  梯度最大誤差 {maxErr}"
  pure ok



def selfTest : IO UInt32 := do
  let ok ← gradCheck
  IO.println s!"{if ok then "PASS" else "FAIL"}  PPO 損失的梯度與有限差分一致"
  pure (if ok then 0 else 1)

def main (args : List String) : IO UInt32 := do
  match args with
  | ["selftest"] => selfTest
  | _ =>
    if args.contains "--play" then
      let env := optStr args "--env" ""
      let save := optStr args "--save" (if env.isEmpty then "" else defaultSave env)
      if save.isEmpty then
        IO.println usage; return 1
      play save (optNat args "--episodes" 5) (fun msg => IO.println msg)
      pure 0
    else
      let env := optStr args "--env" ""
      if env.isEmpty then
        IO.println usage; return 1
      let cfg : Cfg :=
        { env := env
          minutes := optFloat args "--minutes" 10.0
          lr := optFloat args "--lr" 3e-4
          rollout := optNat args "--rollout" 2048
          epochs := optNat args "--epochs" 10
          minibatch := optNat args "--minibatch" 64
          seed := optNat args "--seed" 0
          hidden := optNat args "--hidden" 64
          save := optStr args "--save" ""
          resume := args.contains "--resume" }
      train cfg (fun msg => IO.println msg)
      pure 0
