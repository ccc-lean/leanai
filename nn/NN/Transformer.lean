import NN.Functional
import NN.Layers

namespace NN
open Tensor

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

/-- 初始化參數：矩陣為 U[−0.1, 0.1) 均勻隨機（`Tensor.Random`，PCG32 可重現），
偏置為零。 -/
def initParams (c : GPTConfig) (seed : Nat) : List (NDArray Float) := Id.run do
  let mut r := Lib.Rng.setSeed (UInt64.ofNat seed)
  let mut out : Array (NDArray Float) := #[]
  for shp in c.paramShapes do
    if shp.size == 1 then
      let z : NDArray Float := NDArray.zeros shp
      out := out.push z
    else
      let (w, r') := uniform shp (-0.1) 0.1 r
      r := r'
      out := out.push w
  return out.toList

end GPTConfig

/-- 把 token id 序列轉為 one-hot 矩陣 [T, V]。 -/
def oneHot (v : Nat) (ids : Array Nat) : NDArray Float :=
  { shape := #[ids.size, v],
    data := (Array.range (ids.size * v)).map fun k =>
      if ids[k / v]! == k % v then 1.0 else 0.0 }

/-- 位置選擇矩陣 [t, ctx]：取出位置編碼表的前 t 列。 -/
def selectRows (t ctx : Nat) : NDArray Float :=
  { shape := #[t, ctx],
    data := (Array.range (t * ctx)).map fun k =>
      if k / ctx == k % ctx then 1.0 else 0.0 }

/-- 因果遮罩 [t, t]：未來位置加上 -1e9，softmax 後趨近於零。 -/
def causalMask (t : Nat) : NDArray Float :=
  { shape := #[t, t],
    data := (Array.range (t * t)).map fun k =>
      if k % t ≤ k / t then 0.0 else -1.0e9 }

/-- GPT 前向：回傳 logits [T, V]。`vs` 必須依 `paramShapes` 的順序給出。 -/
def gptLogits (c : GPTConfig) (vs : List Var) (ids : Array Nat) : M Var :=
  match vs with
  | [e, p, wq, wk, wv, wo, w1, b1, w2, b2, wout, bout] => do
    let t := ids.size
    let x ← input (oneHot c.vocab ids)
    let sel ← input (selectRows t c.ctx)
    let mask ← input (causalMask t)
    -- 嵌入 + 位置編碼
    let emb ← matmul x e
    let pos ← matmul sel p
    let h0 ← add emb pos
    -- 單頭因果自注意力
    let q ← matmul h0 wq
    let k ← matmul h0 wk
    let v ← matmul h0 wv
    let kT ← transpose k
    let s0 ← matmul q kT
    let s1 ← scale s0 (1.0 / Float.sqrt c.dim.toFloat)
    let s2 ← add s1 mask
    let att ← softmax s2
    let o ← matmul att v
    let o2 ← matmul o wo
    let h1 ← add h0 o2
    -- 前饋網路（MLP）
    let f1 ← matmul h1 w1
    let f1b ← add f1 b1
    let fr ← relu f1b
    let f2 ← matmul fr w2
    let f2b ← add f2 b2
    let h2 ← add h1 f2b
    -- 輸出投影
    let lg ← matmul h2 wout
    add lg bout
  | _ => throw "gptLogits: 參數數量與設定不符"

/-- 建立含參數的損失圖：下一字元預測的交叉熵。 -/
def gptLossGraph (c : GPTConfig) (params : List (NDArray Float))
    (ids targets : Array Nat) : M Var := do
  let vs ← params.mapM param
  let logits ← gptLogits c vs ids
  let y ← input (oneHot c.vocab targets)
  crossEntropyLoss logits y

/-- 推論用：只回傳 logits 的數值。 -/
def gptLogitsValue (c : GPTConfig) (params : List (NDArray Float)) (ids : Array Nat) :
    Except String (NDArray Float) := do
  let act : M Var := do
    let vs ← params.mapM param
    gptLogits c vs ids
  let (v, _) ← act.run #[]
  pure v.value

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
上下文超過 `ctx` 時只保留最後 `ctx` 個。抽樣用 `Lib.Rng`（PCG32，可重現）。 -/
def generate (c : GPTConfig) (params : List (NDArray Float)) (prompt : Array Nat)
    (n seed eos : Nat) : Except String (Array Nat) := do
  let mut ids := prompt
  let mut rng := Lib.Rng.setSeed (UInt64.ofNat seed)
  for _ in [0:n] do
    let start := ids.size - min c.ctx ids.size
    let ctxIds := ids.extract start ids.size
    let t := ctxIds.size
    let logits ← gptLogitsValue c params ctxIds
    let v := c.vocab
    let row := logits.data.extract ((t - 1) * v) (t * v)
    let probs := softmaxArr row
    let (u, rng') := rng.nextFloat
    rng := rng'
    let tok := sampleIndex probs u
    if tok == eos then
      break
    ids := ids.push tok
  pure ids

end NN
