import IRNN.Func
import IRNN.Optim

/-! # IRNN 小型 GPT（對應 `NN.Transformer`）

單頭因果自注意力 + 前饋網路的小型 transformer 語言模型；
嵌入與位置編碼以矩陣乘法實現。前向的 matmul 走 MPS GPU 加速。 -/

namespace IRNN
open IR

/-- 小型 GPT 的超參數。 -/
structure GPTConfig where
  vocab : Nat   -- 字彙量
  dim : Nat     -- 嵌入維度 d
  ctx : Nat     -- 最大上下文長度
  deriving Inhabited

namespace GPTConfig

def hidden (c : GPTConfig) : Nat := 2 * c.dim

/-- 參數形狀，順序固定：
    0 E[V,d] 嵌入  1 P[ctx,d] 位置  2-5 Wq,Wk,Wv,Wo[d,d]
    6 W1[d,4d]  7 b1[4d]  8 W2[4d,d]  9 b2[d]  10 Wout[d,V]  11 bout[V] -/
def paramShapes (c : GPTConfig) : List (Array Nat) :=
  let d := c.dim
  let v := c.vocab
  let h := c.hidden
  [#[v, d], #[c.ctx, d],
   #[d, d], #[d, d], #[d, d], #[d, d],
   #[d, h], #[h], #[h, d], #[d], #[d, v], #[v]]

/-- 初始化參數：矩陣為 U[−0.1, 0.1) 均勻隨機（xorshift 可重現），偏置為零。 -/
def initParams (c : GPTConfig) (seed : Nat) : List Tensor := Id.run do
  let mut r := UInt64.ofNat seed ||| 1
  let mut out : Array Tensor := #[]
  for shp in c.paramShapes do
    if shp.size == 1 then
      let z : Tensor := Tensor.zeros shp
      out := out.push z
    else
      let (w, r') := uniform shp (-0.1) 0.1 r
      r := r'
      out := out.push w
  return out.toList

end GPTConfig

/-- 把 token id 序列轉為 one-hot 矩陣 [T, V]。 -/
def oneHot (v : Nat) (ids : Array Nat) : Tensor :=
  { shape := #[ids.size, v],
    data := (Array.range (ids.size * v)).map fun k =>
      if ids[k / v]! == k % v then 1.0 else 0.0 }

/-- 位置選擇矩陣 [t, ctx]：取出位置編碼表的前 t 列。 -/
def selectRows (t ctx : Nat) : Tensor :=
  { shape := #[t, ctx],
    data := (Array.range (t * ctx)).map fun k =>
      if k / ctx == k % ctx then 1.0 else 0.0 }

/-- 因果遮罩 [t, t]：未來位置加上 -1e9，softmax 後趨近於零。 -/
def causalMask (t : Nat) : Tensor :=
  { shape := #[t, t],
    data := (Array.range (t * t)).map fun k =>
      if k % t ≤ k / t then 0.0 else -1.0e9 }

/-- GPT 前向：回傳 logits [T, V]。`vs` 必須依 `paramShapes` 的順序給出。 -/
def gptLogits (c : GPTConfig) (vs : List Var) (ids : Array Nat) : M Var :=
  match vs with
  | [e, p, wq, wk, wv, wo, w1, b1, w2, b2, wout, bout] => do
    let t := ids.size
    let x ← inputV (oneHot c.vocab ids)
    let sel ← inputV (selectRows t c.ctx)
    let mask ← inputV (causalMask t)
    -- 嵌入 + 位置編碼
    let emb ← matmulV x e
    let pos ← matmulV sel p
    let h0 ← addV emb pos
    -- 單頭因果自注意力
    let q ← matmulV h0 wq
    let k ← matmulV h0 wk
    let v ← matmulV h0 wv
    let kT ← transposeV k
    let s0 ← matmulV q kT
    let s1 ← scaleV s0 (1.0 / Float.sqrt c.dim.toFloat)
    let s2 ← addV s1 mask
    let att ← softmaxV s2
    let o ← matmulV att v
    let o2 ← matmulV o wo
    let h1 ← addV h0 o2
    -- 前饋網路（MLP）
    let f1 ← matmulV h1 w1
    let f1b ← addV f1 b1
    let fr ← reluV f1b
    let f2 ← matmulV fr w2
    let f2b ← addV f2 b2
    let h2 ← addV h1 f2b
    -- 輸出投影
    let lg ← matmulV h2 wout
    addV lg bout
  | _ => throw (IO.userError "gptLogits: 參數數量與設定不符")

/-- 建立含參數的損失圖：下一字元預測的交叉熵。 -/
def gptLossGraph (c : GPTConfig) (params : List Tensor)
    (ids targets : Array Nat) : M Var := do
  let vs ← params.mapM paramV
  let logits ← gptLogits c vs ids
  let y ← inputV (oneHot c.vocab targets)
  crossEntropyLoss logits y

/-- 推論用：只回傳 logits 的數值。 -/
def gptLogitsValue (c : GPTConfig) (params : List Tensor) (ids : Array Nat) :
    IO (Except String Tensor) := do
  match ← runTape (do
    let vs ← params.mapM paramV
    gptLogits c vs ids) with
  | .error e => return .error e
  | .ok (v, _) => return .ok v.value

/-- GPT 的單步訓練：建圖 → 反向傳播 → AdamW 更新（`cfg.wd = 0` 時即一般 Adam）。
    回傳新參數、新狀態與損失。 -/
def gptTrainStep (c : GPTConfig) (cfg : AdamCfg) (t : Nat)
    (params : List Tensor) (st : List (Tensor × Tensor))
    (ids targets : Array Nat) :
    IO (Except String (List Tensor × List (Tensor × Tensor) × Float)) := do
  match ← runTape (gptLossGraph c params ids targets) with
  | .error e => return .error e
  | .ok (loss, tape) =>
    let grads ← backwardTape tape loss.id
    let (ps', st') ←
      liftEO (adamStepWd cfg.lr cfg.beta1 cfg.beta2 cfg.eps cfg.wd t params
        (paramGrads tape grads).toList st)
    return .ok (ps', st', loss.value.data.getD 0 0)

/-- 數值穩定的 softmax（一維陣列）。 -/
def softmaxArr (xs : Array Float) : Array Float :=
  let m := xs.foldl max (xs.getD 0 0)
  let es := xs.map (fun x => Float.exp (x - m))
  let s := es.foldl (· + ·) 0
  es.map (· / s)

/-- 依機率分布抽樣，`u` 為 [0,1) 的均勻亂數。 -/
def sampleIndex (probs : Array Float) (u : Float) : Nat := Id.run do
  let mut acc : Float := 0
  for i in [0:probs.size] do
    acc := acc + probs[i]!
    if u < acc then
      return i
  return probs.size - 1

/-- 自迴歸生成，最多 `n` 個 token；抽到 `eos` 即停止（不輸出 `eos`）。
上下文超過 `ctx` 時只保留最後 `ctx` 個。抽樣用 xorshift（可重現）。 -/
def generate (c : GPTConfig) (params : List Tensor) (prompt : Array Nat)
    (n seed eos : Nat) : IO (Except String (Array Nat)) := do
  let mut ids := prompt
  let mut rng := UInt64.ofNat seed ||| 1
  for _ in [0:n] do
    let start := ids.size - min c.ctx ids.size
    let ctxIds := ids.extract start ids.size
    let t := ctxIds.size
    match ← gptLogitsValue c params ctxIds with
    | .error e => return .error e
    | .ok logits =>
      let v := c.vocab
      let row := logits.data.extract ((t - 1) * v) (t * v)
      let probs := softmaxArr row
      let (u, rng') := nextFloat rng
      rng := rng'
      let tok := sampleIndex probs u
      if tok == eos then
        break
      ids := ids.push tok
  return .ok ids

end IRNN
