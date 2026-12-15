import Lean.Data.Json
import IRNN.Autograd
import IRNN.Func
import IRNN.Base
import IRNN.Layers
import IRNN.Checkpoint
import World.Gym

/-! # PPO（Lean 版，仿 `115a/ml/reinforce/mujoco/mujoco_ppo.py`）

以 IRNN 的自動微分實作 PPO，環境經 `World.Gym` 取得（原生的 CartPole、FrozenLake，
其餘經 Python Gymnasium 橋接）。同時支援離散與連續動作，訓練器依動作空間選擇路徑。

對應參考程式的各部分：

- `RunningNorm`：線上平均與變異數，正規化觀測值與獎勵尺度（可用 `normObs = false` 關閉）。
- 策略-價值網路：策略與價值各自是兩層隱藏層（預設寬 64、tanh）的 MLP。
  - 連續動作：策略輸出平均動作 μ，`logStd` 為可學習參數；取樣 `μ + σ·ε`，存入的 log 機率是未裁切的動作。
  - 離散動作：策略輸出 logits，以 `logSoftmax` 計算被選動作的 log 機率。
- GAE（γ=0.99、λ=0.95）與回報；截斷（時間到）而非跌倒時以價值函數補上未來回報。
- PPO 目標：裁切比率（ε=0.2）的策略損失 + 0.5 × 價值損失；梯度範數裁切為 0.5。
- Adam（eps=1e-5），學習率隨時間線性衰減到 10%。
- 時間預算（`--minutes`）、每分鐘自動存檔、`--resume` 接續訓練。
- 評估與播放：離散取機率最高的動作，連續取平均動作；播放時每步顯示畫面。
  對應的指令列在 `ai/ppo/examples/WorldPPOMain.lean`（`--mode train|eval|play`）。

與參考程式的差異：
- 只用 CPU（IRNN 的矩陣乘法在矩陣夠大時自動走 GPU 路徑，但這裡的網路很小）。
- 沒有鏡頭跟隨（參考程式直接讀 MuJoCo 內部資料，橋接目前不提供）。
- 存檔格式為 IRNN 自訂的二進位檔（`IRNPPO01`），不是 PyTorch `.pt`，兩者不互通。
  預設路徑為 `ai/weights/<環境>_ppo.bin`。 -/

namespace PPO
open IR IRNN

/-! ## 設定 -/

structure Cfg where
  env : String := "Walker2d-v5"
  minutes : Float := 10.0
  lr : Float := 3e-4
  rollout : Nat := 2048
  epochs : Nat := 10
  minibatch : Nat := 64
  seed : Nat := 0
  hidden : Nat := 64
  save : String := ""
  resume : Bool := false
  /-- 是否對觀測做線上正規化（FrozenLake 的 one-hot 觀測建議關閉）。 -/
  normObs : Bool := true
  deriving Inhabited

def defaultSave (env : String) : String :=
  "ai/weights/" ++ (String.ofList (env.toList.takeWhile (· != '-'))).toLower ++ "_ppo.bin"

/-- 小工具：限制在 [lo, hi]。 -/
def clipF (lo hi x : Float) : Float :=
  if x < lo then lo else if x > hi then hi else x

/-! ## 線上正規化 -/

structure RunningNorm where
  mean : Array Float
  var : Array Float
  count : Float

def RunningNorm.create (d : Nat) : RunningNorm :=
  { mean := Array.replicate d 0.0, var := Array.replicate d 1.0, count := 1e-4 }

/-- 用一筆資料更新平均與變異數（與參考程式相同的遞推式）。 -/
def RunningNorm.update (rn : RunningNorm) (x : Array Float) : RunningNorm := Id.run do
  let total := rn.count + 1.0
  let mut mean' := rn.mean
  let mut var' := rn.var
  for i in [0:x.size] do
    let m := rn.mean[i]!
    let delta := x[i]! - m
    let newM := m + delta / total
    mean' := mean'.set! i newM
    var' := var'.set! i ((rn.var[i]! * rn.count + delta * (x[i]! - newM)) / total)
  return { mean := mean', var := var', count := total }

def RunningNorm.normalize (rn : RunningNorm) (x : Array Float) : Array Float :=
  (Array.range x.size).map fun i =>
    clipF (-10.0) 10.0 ((x[i]! - rn.mean[i]!) / Float.sqrt (rn.var[i]! + 1e-8))

/-! ## 網路參數與前向 -/

/-- 參數佈局（與 `paramVars` 的索引一致）：
  0–5：策略 W1 b1 W2 b2 W3 b3；6–11：價值 W1 b1 W2 b2 W3 b3；12：logStd [1, A]。
  連續動作：策略輸出為平均 μ，logStd 為可學習參數。
  離散動作：策略輸出為各動作的 logits，logStd 不參與計算（其梯度為零）。 -/
def nParams : Nat := 13
def logStdIdx : Nat := 12

structure Net where
  obsDim : Nat
  actDim : Nat
  discrete : Bool
  /-- 所有可學習參數（依上方的佈局排列）。 -/
  ref : IO.Ref (Array Tensor)

/-- 初始化參數（Glorot 均勻；logStd = -0.5）。 -/
def initTensors (D A H : Nat) (seed : UInt64) : Array Tensor :=
  let g (i o : Nat) (s : UInt64) : Tensor :=
    randTensor #[i, o] (Float.sqrt (6.0 / Float.ofNat (i + o))) s
  let z (o : Nat) : Tensor := Tensor.zeros #[1, o]
  #[g D H seed, z H, g H H (seed + 1), z H, g H A (seed + 2), z A,
    g D H (seed + 3), z H, g H H (seed + 4), z H, g H 1 (seed + 5), z 1,
    { shape := #[1, A], data := Array.replicate A (-0.5) }]

def Net.create (D A H : Nat) (seed : UInt64) (discrete : Bool) : IO Net := do
  let ref ← IO.mkRef (initTensors D A H seed)
  return { obsDim := D, actDim := A, discrete := discrete, ref := ref }

def Net.tensors (net : Net) : IO (Array Tensor) :=
  net.ref.get

def Net.setTensors (net : Net) (ts : Array Tensor) : IO Unit :=
  net.ref.set ts

/-- 把所有參數推入 tape（每次建圖都照同樣順序），回傳各參數的節點。 -/
def paramVars (net : Net) : M (Array Var) := do
  let mut vs : Array Var := #[]
  for t in (← net.ref.get) do
    vs := vs.push (← paramV t)
  return vs

def affine (w b x : Var) : M Var := do
  let z ← matmulV x w
  addV z b

/-- 前向：回傳 (策略輸出 [B, A]，價值 [B, 1])。策略輸出為 μ（連續）或 logits（離散）。 -/
def policyValue (ps : Array Var) (x : Var) : M (Var × Var) := do
  let h1 ← tanhV (← affine ps[0]! ps[1]! x)
  let h2 ← tanhV (← affine ps[2]! ps[3]! h1)
  let out ← affine ps[4]! ps[5]! h2
  let c1 ← tanhV (← affine ps[6]! ps[7]! x)
  let c2 ← tanhV (← affine ps[8]! ps[9]! c1)
  let v ← affine ps[10]! ps[11]! c2
  return (out, v)

/-- 單筆觀測的推論（不需梯度）：回傳 (策略輸出, 價值)。 -/
def actOnce (net : Net) (obs : Array Float) : IO (Array Float × Float) := do
  let act : M (Var × Var) := do
    let ps ← paramVars net
    let x ← inputV { shape := #[1, net.obsDim], data := obs }
    policyValue ps x
  let ((out, v), _) ← act.run #[]
  pure (out.value.data, v.value.data.getD 0 0.0)

def logStdOf (net : Net) : IO (Array Float) := do
  return ((← net.ref.get)[logStdIdx]!).data

/-! ## PPO 損失（建圖） -/

/-- PPO 目標：裁切比率的策略損失 + 0.5 × 價值損失（與參考程式相同）。
    `newLp` 為新策略下每筆樣本的 log 機率 [B, 1]。 -/
def ppoObjective (newLp v : Var) (B : Nat) (clipEps : Float)
    (oldLp adv ret : Tensor) : M Var := do
  let oldL ← inputV oldLp
  let ratio ← expV (← subV newLp oldL)             -- [B, 1]
  let advV ← inputV adv
  let retV ← inputV ret
  let loV ← inputV { shape := #[B, 1], data := Array.replicate B (1.0 - clipEps) }
  let hiV ← inputV { shape := #[B, 1], data := Array.replicate B (1.0 + clipEps) }
  let s1 ← mulV ratio advV
  -- clip(r, lo, hi) = min(max(r, lo), hi)，max/min 以 relu 表示
  let c1 ← addV loV (← reluV (← subV ratio loV))
  let c2 ← subV c1 (← reluV (← subV c1 hiV))
  let s2 ← mulV c2 advV
  -- min(s1, s2) = s1 − relu(s1 − s2)
  let mn ← subV s1 (← reluV (← subV s1 s2))
  let pg ← negV (← meanV mn)
  let vl ← scaleV (← mse v retV) 0.5
  addV pg (← scaleV vl 0.5)

/-- 小批次的 PPO 損失。回傳 (損失節點, 各參數的節點 id)。
    連續動作：logπ(a) = Σ_i (-½ z_i² − logStd_i)，z = (a − μ)/σ（省略與參數無關的常數）。
    離散動作：logπ(a) = log_softmax(logits)[a]；`act` 為 one-hot 編碼的動作。 -/
def ppoLoss (net : Net) (B : Nat) (clipEps : Float)
    (obs act oldLp adv ret : Tensor) : M (Var × Array Nat) := do
  let ps ← paramVars net
  let x ← inputV obs
  let (out, v) ← policyValue ps x
  let a ← inputV act
  let ones ← inputV { shape := #[net.actDim, 1], data := Array.replicate net.actDim 1.0 }
  let newLp ← if net.discrete then do
      let lsm ← logSoftmax out                       -- [B, A]
      let picked ← mulV lsm a                        -- 只保留被選動作的 log 機率
      matmulV picked ones                            -- [B, 1]
    else do
      let logStd := ps[logStdIdx]!
      let z ← divV (← subV a out) (← expV logStd)
      let zz ← scaleV (← mulV z z) (-0.5)
      let perElem ← subV zz logStd                   -- [B, A]
      matmulV perElem ones                           -- [B, 1]
  let loss ← ppoObjective newLp v B clipEps oldLp adv ret
  return (loss, ps.map (·.id))

/-! ## Adam（逐參數，含梯度範數裁切） -/

structure Adam where
  m : IO.Ref (Array Tensor)
  v : IO.Ref (Array Tensor)
  t : IO.Ref Nat

def Adam.create (net : Net) : IO Adam := do
  let ps ← net.tensors
  let zeros := ps.map fun p => Tensor.zeros p.shape
  return { m := ← IO.mkRef zeros, v := ← IO.mkRef zeros, t := ← IO.mkRef 0 }

/-- 梯度範數裁切（與 `clip_grad_norm_` 相同）。 -/
def clipGrads (gs : Array (Option Tensor)) (maxNorm : Float) : Array (Option Tensor) :=
  let sq := gs.foldl (fun acc g => match g with
    | some t => acc + t.data.foldl (fun s x => s + x * x) 0.0
    | none => acc) 0.0
  let total := Float.sqrt sq
  if total > maxNorm then
    let c := maxNorm / (total + 1e-6)
    gs.map fun g => g.map fun t => Tensor.map1 (fun x => x * c) t
  else gs

def Adam.step (opt : Adam) (net : Net) (lr : Float) (gs : Array (Option Tensor)) : IO Unit := do
  let t := (← opt.t.get) + 1
  opt.t.set t
  let tF := Float.ofNat t
  let bc1 := 1.0 - Float.pow 0.9 tF
  let bc2 := 1.0 - Float.pow 0.999 tF
  let mut ms ← opt.m.get
  let mut vs ← opt.v.get
  let mut ps ← net.ref.get
  for i in [0:ps.size] do
    if let some g := gs.getD i none then
      let p := ps[i]!
      let m1 ← liftEO (Tensor.map2 (fun m gi => 0.9 * m + 0.1 * gi) ms[i]! g)
      let v1 ← liftEO (Tensor.map2 (fun v gi => 0.999 * v + 0.001 * gi * gi) vs[i]! g)
      let upd ← liftEO (Tensor.map2 (fun mm vv => (mm / bc1) / (Float.sqrt (vv / bc2) + 1e-5)) m1 v1)
      let p' ← liftEO (Tensor.map2 (fun pp u => pp - lr * u) p upd)
      ps := ps.set! i p'
      ms := ms.set! i m1
      vs := vs.set! i v1
  net.ref.set ps
  opt.m.set ms
  opt.v.set vs

/-! ## 存檔（IRNPPO01） -/

private def magic : ByteArray := "IRNPPO01".toUTF8

private def putU64' (b : ByteArray) (v : UInt64) : ByteArray := putU64 b v

private def putTensor (b : ByteArray) (t : Tensor) : ByteArray := Id.run do
  let mut b := putU64' b (UInt64.ofNat t.shape.size)
  for d in t.shape do
    b := putU64' b (UInt64.ofNat d)
  b := putU64' b (UInt64.ofNat t.data.size)
  for x in t.data do
    b := putU64' b x.toBits
  return b

private def putTensors (b : ByteArray) (ts : Array Tensor) : ByteArray := Id.run do
  let mut b := putU64' b (UInt64.ofNat ts.size)
  for t in ts do
    b := putTensor b t
  return b

private def getTensor (b : ByteArray) (off : Nat) : Except String (Tensor × Nat) := do
  let some rank := getU64 b off | throw "PPO 檔案：rank 讀取失敗"
  let mut o := off + 8
  let mut shape : Array Nat := #[]
  for _ in [0:rank.toNat] do
    let some d := getU64 b o | throw "PPO 檔案：維度讀取失敗"
    shape := shape.push d.toNat
    o := o + 8
  let some n := getU64 b o | throw "PPO 檔案：元素數讀取失敗"
  o := o + 8
  let mut data : Array Float := #[]
  for _ in [0:n.toNat] do
    let some v := getU64 b o | throw "PPO 檔案：元素讀取失敗"
    data := data.push (Float.ofBits v)
    o := o + 8
  return ({ shape := shape, data := data }, o)

private def getTensors (b : ByteArray) (off : Nat) : Except String (Array Tensor × Nat) := do
  let some cnt := getU64 b off | throw "PPO 檔案：張量數讀取失敗"
  let mut o := off + 8
  let mut out : Array Tensor := #[]
  for _ in [0:cnt.toNat] do
    let (t, o') ← getTensor b o
    out := out.push t
    o := o'
  return (out, o)

/-- 存檔內容。張量順序：參數(13)、Adam m(13)、Adam v(13)、觀測正規化(mean, var, count)、
    回報正規化(mean, var, count)、純量(total_steps, updates, elapsed_ms, adam_t)。 -/
structure Ckpt where
  env : String
  params : Array Tensor
  adamM : Array Tensor
  adamV : Array Tensor
  obsNorm : RunningNorm
  retNorm : RunningNorm
  totalSteps : Nat
  updates : Nat
  elapsedMs : Nat
  adamT : Nat
  /-- 訓練時是否使用觀測正規化（評估時必須一致）。 -/
  normObs : Bool

private def normTensors (rn : RunningNorm) : Array Tensor :=
  let d := rn.mean.size
  #[{ shape := #[d], data := rn.mean }, { shape := #[d], data := rn.var },
    { shape := #[1], data := #[rn.count] }]

private def normOf (ts : Array Tensor) (i : Nat) : Except String RunningNorm := do
  let some m := ts[i]? | throw "PPO 檔案：正規化欄位缺失"
  let some v := ts[i + 1]? | throw "PPO 檔案：正規化欄位缺失"
  let some c := ts[i + 2]? | throw "PPO 檔案：正規化欄位缺失"
  return { mean := m.data, var := v.data, count := c.data.getD 0 1e-4 }

def saveCkpt (path : System.FilePath) (c : Ckpt) : IO Unit := do
  let envBytes := c.env.toUTF8
  let mut b := magic
  b := putU64' b (UInt64.ofNat envBytes.size)
  b := b ++ envBytes
  let metaData : Array Float := #[Float.ofNat c.totalSteps, Float.ofNat c.updates,
    Float.ofNat c.elapsedMs, Float.ofNat c.adamT, if c.normObs then 1.0 else 0.0]
  let metaT : Tensor := { shape := #[metaData.size], data := metaData }
  let ts := c.params ++ c.adamM ++ c.adamV ++ normTensors c.obsNorm ++ normTensors c.retNorm
    |>.push metaT
  b := putTensors b ts
  -- 寫到暫存檔再改名，避免寫到一半中斷而毀損舊檔
  let tmp := path.toString ++ ".tmp"
  IO.FS.writeBinFile tmp b
  IO.FS.rename tmp path

def loadCkpt (path : System.FilePath) : IO Ckpt := do
  let bytes ← IO.FS.readBinFile path
  unless bytes.extract 0 8 == magic do
    throw (IO.userError s!"PPO 檔案格式錯誤（需要 IRNPPO01）：{path}")
  let some elen := getU64 bytes 8 | throw (IO.userError "PPO 檔案：環境名稱讀取失敗")
  let env := String.fromUTF8! (bytes.extract 16 (16 + elen.toNat))
  let (ts, _) ← liftEO (getTensors bytes (16 + elen.toNat))
  let n := nParams
  let params := ts.extract 0 n
  let adamM := ts.extract n (2 * n)
  let adamV := ts.extract (2 * n) (3 * n)
  let obsNorm ← liftEO (normOf ts (3 * n))
  let retNorm ← liftEO (normOf ts (3 * n + 3))
  let some metaT := ts[3 * n + 6]? | throw (IO.userError "PPO 檔案：純量欄位缺失")
  let f (i : Nat) : Nat := (metaT.data.getD i 0.0).toUInt64.toNat
  pure { env := env, params := params, adamM := adamM, adamV := adamV,
         obsNorm := obsNorm, retNorm := retNorm,
         totalSteps := f 0, updates := f 1, elapsedMs := f 2, adamT := f 3,
         normObs := (metaT.data.getD 4 1.0) != 0.0 }

/-! ## 訓練 -/

/-- 動作空間資訊：(動作數 A, 是否離散, 連續動作的下界, 上界)。 -/
def actionInfo (env : World.Gym.Env) : IO (Nat × Bool × Array Float × Array Float) :=
  match env.actionSpace with
  | .discrete n => pure (n, true, #[], #[])
  | .box _ lo hi => pure (lo.size, false, lo, hi)

def softmaxF (xs : Array Float) : Array Float :=
  let m := xs.foldl max (-1.0e30)
  let es := xs.map fun v => Float.exp (v - m)
  let s := es.foldl (· + ·) 0.0
  es.map (· / s)

def argmaxF (xs : Array Float) : Nat := Id.run do
  let mut best := 0
  for i in [0:xs.size] do
    if xs[i]! > xs[best]! then best := i
  return best

/-- 依機率分布抽樣一個類別。 -/
def sampleCategorical (probs : Array Float) : IO Nat := do
  let u := (← IO.rand 0 1000000).toFloat / 1000000.0
  let mut acc := 0.0
  let mut pick := probs.size - 1
  let mut found := false
  for i in [0:probs.size] do
    acc := acc + probs[i]!
    if !found && u < acc then
      pick := i
      found := true
  return pick

/-- 依參數 `net` 從環境取樣，GAE 後做 PPO 更新；存檔會每分鐘與結束時寫入。 -/
def train (cfg : Cfg) (log : String → IO Unit) : IO Unit := do
  IO.setRandSeed cfg.seed
  let savePath := if cfg.save.isEmpty then defaultSave cfg.env else cfg.save
  let env ← World.Gym.make cfg.env
  let D := env.obsShape.foldl (· * ·) 1
  let (A, discrete, low, high) ← actionInfo env
  let net ← Net.create D A cfg.hidden cfg.seed.toUInt64 discrete
  let opt ← Adam.create net
  let mut obsN := RunningNorm.create D
  let mut retN := RunningNorm.create 1
  let mut totalSteps := 0
  let mut updates := 0
  let mut priorMs := 0
  let mut normObs := cfg.normObs
  if cfg.resume then
    let ck ← loadCkpt savePath
    unless ck.env == cfg.env do
      throw (IO.userError s!"存檔 {savePath} 是 {ck.env} 訓練的，和 --env {cfg.env} 不符")
    unless (ck.params[0]!.shape[1]? == some cfg.hidden) do
      throw (IO.userError s!"存檔的隱藏層寬度與 --hidden {cfg.hidden} 不符")
    net.setTensors ck.params
    opt.m.set ck.adamM
    opt.v.set ck.adamV
    opt.t.set ck.adamT
    obsN := ck.obsNorm
    retN := ck.retNorm
    totalSteps := ck.totalSteps
    updates := ck.updates
    priorMs := ck.elapsedMs
    normObs := ck.normObs
    log s!"已從 {savePath} 載入，接續訓練（先前累計 {totalSteps} 步、{updates} 次更新）"
  let nrm (rn : RunningNorm) (x : Array Float) : Array Float :=
    if normObs then rn.normalize x else x
  let budgetMs := (cfg.minutes * 60000.0).toUInt64.toNat
  let t0 ← IO.monoMsNow
  -- 存檔：狀態以參數傳入（閉包不會捕捉到迴圈中後來改變的變數）
  let saveAt (steps upd : Nat) (onrm rnrm : RunningNorm) : IO Unit := do
    let ps ← net.tensors
    let ms ← opt.m.get
    let vs ← opt.v.get
    let t ← opt.t.get
    let nowMs ← IO.monoMsNow
    let elapsed := priorMs + (nowMs - t0)
    saveCkpt savePath (Ckpt.mk cfg.env ps ms vs onrm rnrm steps upd elapsed t normObs)
  log s!"環境 {cfg.env}：觀測 {D} 維、動作 {A} 個（{if discrete then "離散" else "連續"}）| 存檔 {savePath} | 時間預算 {cfg.minutes} 分鐘"
  let T := cfg.rollout
  let gamma := 0.99
  let lam := 0.95
  let mut lastSave ← IO.monoMsNow
  let mut epReturns : Array Float := #[]
  let mut epRet := 0.0
  let mut runningRet := 0.0
  let mut raw ← env.reset none
  obsN := obsN.update raw
  let mut obs := nrm obsN raw
  while (← IO.monoMsNow) - t0 < budgetMs do
    let frac := clipF 0.0 1.0 (Float.ofNat ((← IO.monoMsNow) - t0) / Float.ofNat budgetMs)
    let lrNow := cfg.lr * (1.0 - 0.9 * frac)
    -- 1. 取樣 T 步
    let mut bObs : Array Float := Array.mkEmpty (T * D)
    let mut bAct : Array Float := Array.mkEmpty (T * A)
    let mut bLogp : Array Float := Array.mkEmpty T
    let mut bRew : Array Float := Array.mkEmpty T
    let mut bVal : Array Float := Array.mkEmpty (T + 1)
    let mut bDone : Array Float := Array.mkEmpty T
    for _ in [0:T] do
      let (out, v) ← actOnce net obs
      -- 取樣動作：記錄給訓練用的表示（離散為 one-hot、連續為實數向量）、log 機率、送進環境的動作
      let (recAct, logp, envAct) ← if discrete then do
          let p := softmaxF out
          let a ← sampleCategorical p
          let oneHot := (Array.range A).map fun i => if i == a then 1.0 else 0.0
          pure (oneHot, Float.log (p[a]! + 1e-12), World.Gym.Action.discrete a)
        else do
          let logStd ← logStdOf net
          let mut act : Array Float := Array.mkEmpty A
          let mut lp := 0.0
          for i in [0:A] do
            let (u1, u2) := ((← IO.rand 1 1000000).toFloat / 1000001.0, (← IO.rand 1 1000000).toFloat / 1000001.0)
            -- Box–Muller 取標準常態
            let eps := Float.sqrt (-2.0 * Float.log u1) * Float.cos (6.283185307179586 * u2)
            let sigma := Float.exp logStd[i]!
            act := act.push (out[i]! + sigma * eps)
            lp := lp + (-0.5 * eps * eps - logStd[i]!)
          let clipped := (Array.range A).map fun i => clipF low[i]! high[i]! act[i]!
          pure (act, lp, World.Gym.Action.continuous clipped)
      let res ← env.step envAct
      epRet := epRet + res.reward
      totalSteps := totalSteps + 1
      runningRet := runningRet * gamma + res.reward
      retN := retN.update #[runningRet]
      let mut rew := clipF (-10.0) 10.0 (res.reward / Float.sqrt (retN.var[0]! + 1e-8))
      bObs := bObs ++ obs
      bAct := bAct ++ recAct
      bLogp := bLogp.push logp
      bVal := bVal.push v
      let mut nextRaw := res.obs
      let mut done := 0.0
      if res.terminated || res.truncated then
        done := 1.0
        if res.truncated && !res.terminated then
          -- 時間到而非跌倒：用價值函數補上未來回報
          let (_, fv) ← actOnce net (nrm obsN res.obs)
          rew := rew + gamma * fv
        epReturns := epReturns.push epRet
        epRet := 0.0
        runningRet := 0.0
        nextRaw ← env.reset none
      bRew := bRew.push rew
      bDone := bDone.push done
      obsN := obsN.update nextRaw
      raw := nextRaw
      obs := nrm obsN nextRaw
    let (_, vLast) ← actOnce net obs
    bVal := bVal.push vLast
    -- 2. GAE 與回報
    let mut adv : Array Float := Array.replicate T 0.0
    let mut last := 0.0
    for k in (List.range T).reverse do
      let nonterm := 1.0 - bDone[k]!
      let delta := bRew[k]! + gamma * bVal[k + 1]! * nonterm - bVal[k]!
      last := delta + gamma * lam * nonterm * last
      adv := adv.set! k last
    let ret := (Array.range T).map fun k => adv[k]! + bVal[k]!
    -- 3. PPO 更新
    for _ in [0:cfg.epochs] do
      let mut idx : Array Nat := Array.range T
      for i in (List.range T).reverse do
        let j ← IO.rand 0 i
        let tmp := idx[i]!
        idx := (idx.set! i idx[j]!).set! j tmp
      let mut start := 0
      while start < T do
        let stop := min (start + cfg.minibatch) T
        let bi := idx.extract start stop
        let B := bi.size
        let mut ob : Array Float := Array.mkEmpty (B * D)
        let mut ab : Array Float := Array.mkEmpty (B * A)
        let mut lb : Array Float := Array.mkEmpty B
        let mut ad : Array Float := Array.mkEmpty B
        let mut rt : Array Float := Array.mkEmpty B
        for k in bi do
          ob := ob ++ bObs.extract (k * D) ((k + 1) * D)
          ab := ab ++ bAct.extract (k * A) ((k + 1) * A)
          lb := lb.push bLogp[k]!
          ad := ad.push adv[k]!
          rt := rt.push ret[k]!
        -- 小批次內將優勢標準化（無偏標準差，與 torch 的 .std() 相同）
        let mean := ad.foldl (· + ·) 0.0 / B.toFloat
        let varS := (ad.foldl (fun s x => s + (x - mean) * (x - mean)) 0.0) / max (B.toFloat - 1.0) 1.0
        let ad' := ad.map fun x => (x - mean) / (Float.sqrt varS + 1e-8)
        let gs ← do
          let act' : M (Var × Array Nat) := ppoLoss net B 0.2
            { shape := #[B, D], data := ob } { shape := #[B, A], data := ab }
            { shape := #[B, 1], data := lb } { shape := #[B, 1], data := ad' }
            { shape := #[B, 1], data := rt }
          let ((loss, ids), tape) ← act'.run #[]
          let grads ← backwardTape tape loss.id
          pure (clipGrads (ids.map fun id => grads.getD id none) 0.5)
        opt.step net lrNow gs
        start := stop
    updates := updates + 1
    -- 4. 紀錄與存檔
    if updates % 5 == 0 && !epReturns.isEmpty then
      let recent := epReturns.extract (epReturns.size - (min 10 epReturns.size)) epReturns.size
      let avg := recent.foldl (· + ·) 0.0 / recent.size.toFloat
      log s!"update {updates} | {((← IO.monoMsNow) - t0) / 1000}s | 步數 {totalSteps} | 近 10 回合平均 reward {avg}"
    if (← IO.monoMsNow) - lastSave > 60000 then
      saveAt totalSteps updates obsN retN
      lastSave ← IO.monoMsNow
  saveAt totalSteps updates obsN retN
  log s!"訓練完成，已儲存到 {savePath}"
  env.close

/-! ## 評估與播放 -/

/-- 載入存檔，以確定性策略（離散取 argmax、連續取平均動作）跑 `episodes` 回合。
    `render = true` 時每一步都顯示畫面。回傳 (平均回報, 平均步數)。 -/
def evaluate (savePath : System.FilePath) (episodes : Nat) (render : Bool)
    (log : String → IO Unit) : IO (Float × Float) := do
  let ck ← loadCkpt savePath
  let opts := if render then Lean.Json.mkObj [("render_mode", Lean.toJson "human")]
    else Lean.Json.mkObj []
  let env ← World.Gym.make ck.env opts
  let D := env.obsShape.foldl (· * ·) 1
  let (A, discrete, low, high) ← actionInfo env
  let net ← Net.create D A (ck.params[0]!.shape[1]!) 0 discrete
  net.setTensors ck.params
  let nrm (x : Array Float) : Array Float :=
    if ck.normObs then ck.obsNorm.normalize x else x
  let mut sumR := 0.0
  let mut sumS := 0.0
  for ep in [0:episodes] do
    let mut obs := nrm (← env.reset none)
    let mut ret := 0.0
    let mut steps := 0
    let mut done := false
    while !done do
      let (out, _) ← actOnce net obs
      let act : World.Gym.Action :=
        if discrete then .discrete (argmaxF out)
        else .continuous ((Array.range A).map fun i => clipF low[i]! high[i]! out[i]!)
      let res ← env.step act
      if render then env.render
      ret := ret + res.reward
      steps := steps + 1
      done := res.terminated || res.truncated
      obs := nrm res.obs
    log s!"回合 {ep + 1}: 回報 {ret}, 步數 {steps}"
    sumR := sumR + ret
    sumS := sumS + steps.toFloat
  env.close
  let n := episodes.toFloat
  pure (sumR / n, sumS / n)

end PPO
