import Lean.Data.Json
import LLM.SafeTensors

/-! # Llama 架構 forward（roadmap7 #8，SmolLM2-135M）

30 層 / hidden 576 / intermediate 1536 / GQA 9 Q head、3 KV head、head_dim 64 /
RoPE theta 100000（rotate_half）/ RMSNorm eps 1e-5 / SwiGLU / tied embedding。
權重 bf16 儲存（L3b），matvec 內嵌 bf16→f64 轉換；純 Lean（L4a）。
KV cache 逐 token 追加；prefill 亦逐 token（短提示可接受）。 -/

namespace LLM

structure Config where
  hiddenSize : Nat := 576
  intermediateSize : Nat := 1536
  numLayers : Nat := 30
  numHeads : Nat := 9
  numKvHeads : Nat := 3
  vocabSize : Nat := 49152
  rmsNormEps : Float := 1e-5
  ropeTheta : Float := 100000.0
  maxPositions : Nat := 8192
  bosTokenId : Nat := 0
  eosTokenId : Nat := 0
deriving Repr, Inhabited

namespace Config

def headDim (c : Config) : Nat := c.hiddenSize / c.numHeads

def load (path : System.FilePath) : IO Config := do
  let content ← IO.FS.readFile path
  let json ← match Lean.Json.parse content with
    | .ok j => pure j
    | .error e => throw (IO.userError s!"config.json parse: {e}")
  let getNat (k : String) (dflt : Nat) : Nat :=
    match json.getObjVal? k with
    | .ok v => (v.getNat?).toOption.getD dflt
    | .error _ => dflt
  let getFloat (k : String) (dflt : Float) : Float :=
    match json.getObjVal? k with
    | .ok v =>
      match v with
      | .num n => n.toFloat
      | _ => dflt
    | .error _ => dflt
  return {
    hiddenSize := getNat "hidden_size" 576
    intermediateSize := getNat "intermediate_size" 1536
    numLayers := getNat "num_hidden_layers" 30
    numHeads := getNat "num_attention_heads" 9
    numKvHeads := getNat "num_key_value_heads" 3
    vocabSize := getNat "vocab_size" 49152
    rmsNormEps := getFloat "rms_norm_eps" 1e-5
    ropeTheta := getFloat "rope_theta" 100000.0
    maxPositions := getNat "max_position_embeddings" 8192
    bosTokenId := getNat "bos_token_id" 0
    eosTokenId := getNat "eos_token_id" 0
  }

end Config

/-! ## 數值核心 -/

/-- bf16→f64 無分支快速版（matvec 內層用）。
exp=0 的 subnormal 以 normal 公式近似（量級 ~1e-38，權重中可忽略）；
權重不應出現 inf/nan。精確版見 `bf16ToFloat`。 -/
@[inline] def bf16Fast (u : UInt16) : Float :=
  let bits := u.toUInt64
  Float.ofBits (((bits >>> 15) &&& 1) <<< 63 |||
    (((bits >>> 7) &&& 0xFF) + 896) <<< 52 |||
    ((bits &&& 0x7F) <<< 45))

@[inline] def f16Fast (u : UInt16) : Float := f16ToFloat u

/-- y = W x，W 為 [rows × cols] row-major。bf16/f16 儲存內嵌轉換。 -/
def matvec (w : Tensor) (rows cols : Nat) (x : Array Float) : Array Float := Id.run do
  let mut y : Array Float := Array.mkEmpty rows
  match w.storage with
  | .u16 .bf16 d =>
    for r in [:rows] do
      let base := r * cols
      let mut acc : Float := 0.0
      for c in [:cols] do
        acc := acc + bf16Fast d[base + c]! * x[c]!
      y := y.push acc
  | .u16 .f16 d =>
    for r in [:rows] do
      let base := r * cols
      let mut acc : Float := 0.0
      for c in [:cols] do
        acc := acc + f16Fast d[base + c]! * x[c]!
      y := y.push acc
  | .u16 .f32 _ => y := Array.replicate rows 0.0
  | .f32 d =>
    for r in [:rows] do
      let base := r * cols
      let mut acc : Float := 0.0
      for c in [:cols] do
        acc := acc + d[base + c]! * x[c]!
      y := y.push acc
  return y

def rmsNorm (x w : Array Float) (eps : Float) : Array Float := Id.run do
  let n := x.size
  let mut ss : Float := 0.0
  for i in [:n] do ss := ss + x[i]! * x[i]!
  let inv := 1.0 / Float.sqrt (ss / n.toFloat + eps)
  let mut y : Array Float := Array.mkEmpty n
  for i in [:n] do y := y.push (x[i]! * inv * w[i]!)
  return y

@[inline] def silu (x : Float) : Float := x / (1.0 + Float.exp (-x))

/-- RoPE cos/sin 表（單一位置，head_dim/2 個頻率）。 -/
def ropeCosSin (theta : Float) (headDim pos : Nat) : Array Float × Array Float := Id.run do
  let half := headDim / 2
  let mut cos : Array Float := Array.mkEmpty half
  let mut sin : Array Float := Array.mkEmpty half
  for i in [:half] do
    let freq := Float.pow theta (-(2.0 * i.toFloat) / headDim.toFloat)
    let angle := pos.toFloat * freq
    cos := cos.push (Float.cos angle)
    sin := sin.push (Float.sin angle)
  return (cos, sin)

/-- 對 x[offset .. offset+headDim] 原地套用 RoPE（rotate_half）。 -/
def applyRope (x : Array Float) (offset headDim : Nat)
    (cos sin : Array Float) : Array Float := Id.run do
  let half := headDim / 2
  let mut y := x
  for i in [:half] do
    let x1 := x[offset + i]!
    let x2 := x[offset + half + i]!
    y := y.set! (offset + i) (x1 * cos[i]! - x2 * sin[i]!)
    y := y.set! (offset + half + i) (x2 * cos[i]! + x1 * sin[i]!)
  return y

def softmax (xs : Array Float) : Array Float := Id.run do
  let mut m : Float := -1.0/0.0
  for v in xs do if v > m then m := v
  let mut exps : Array Float := Array.mkEmpty xs.size
  let mut sum : Float := 0.0
  for v in xs do
    let e := Float.exp (v - m)
    exps := exps.push e
    sum := sum + e
  return exps.map (· / sum)

/-! ## 模型 -/

structure LayerWeights where
  inputNorm : Array Float
  qProj : Tensor
  kProj : Tensor
  vProj : Tensor
  oProj : Tensor
  postNorm : Array Float
  gateProj : Tensor
  upProj : Tensor
  downProj : Tensor
deriving Inhabited

structure Model where
  config : Config
  embed : Tensor
  layers : Array LayerWeights
  finalNorm : Array Float
deriving Inhabited

namespace Model

def load (dir : System.FilePath) : IO Model := do
  let config ← Config.load (dir / "config.json")
  let st ← SafeTensors.loadFile (dir / "model.safetensors")
  let get (name : String) : IO Tensor :=
    match st.get? name with
    | some t => pure t
    | none => throw (IO.userError s!"missing tensor {name}")
  let embed ← get "model.embed_tokens.weight"
  let finalNorm ← (← get "model.norm.weight").toFloatArray |> pure
  let mut layers : Array LayerWeights := #[]
  for i in [:config.numLayers] do
    let p := s!"model.layers.{i}."
    layers := layers.push {
      inputNorm := (← get (p ++ "input_layernorm.weight")).toFloatArray
      qProj := ← get (p ++ "self_attn.q_proj.weight")
      kProj := ← get (p ++ "self_attn.k_proj.weight")
      vProj := ← get (p ++ "self_attn.v_proj.weight")
      oProj := ← get (p ++ "self_attn.o_proj.weight")
      postNorm := (← get (p ++ "post_attention_layernorm.weight")).toFloatArray
      gateProj := ← get (p ++ "mlp.gate_proj.weight")
      upProj := ← get (p ++ "mlp.up_proj.weight")
      downProj := ← get (p ++ "mlp.down_proj.weight")
    }
  return ⟨config, embed, layers, finalNorm⟩

/-- KV cache：每層 flat K、V（positions × kvHeads*headDim）。 -/
structure KVCache where
  k : Array (Array Float)
  v : Array (Array Float)
  len : Nat
deriving Inhabited

def KVCache.empty (config : Config) : KVCache :=
  ⟨Array.replicate config.numLayers #[], Array.replicate config.numLayers #[], 0⟩

/-- 單 token forward，回傳 logits 與更新後 cache。 -/
def step (m : Model) (cache : KVCache) (token pos : Nat) :
    Array Float × KVCache := Id.run do
  let cfg := m.config
  let h := cfg.hiddenSize
  let hd := cfg.headDim
  let kvDim := cfg.numKvHeads * hd
  let group := cfg.numHeads / cfg.numKvHeads
  -- embedding
  let mut x : Array Float := Array.mkEmpty h
  match m.embed.storage with
  | .u16 .bf16 d =>
    for i in [:h] do x := x.push (bf16Fast d[token * h + i]!)
  | .u16 .f16 d =>
    for i in [:h] do x := x.push (f16Fast d[token * h + i]!)
  | _ =>
    for i in [:h] do x := x.push (m.embed.get (token * h + i))
  let (cos, sin) := ropeCosSin cfg.ropeTheta hd pos
  let mut kCache := cache.k
  let mut vCache := cache.v
  let scale := 1.0 / Float.sqrt hd.toFloat
  for li in [:cfg.numLayers] do
    let lw := m.layers[li]!
    -- attention
    let xn := rmsNorm x lw.inputNorm cfg.rmsNormEps
    let mut q := matvec lw.qProj h h xn
    let mut k := matvec lw.kProj kvDim h xn
    let v := matvec lw.vProj kvDim h xn
    for head in [:cfg.numHeads] do
      q := applyRope q (head * hd) hd cos sin
    for head in [:cfg.numKvHeads] do
      k := applyRope k (head * hd) hd cos sin
    let kAll := kCache[li]! ++ k
    let vAll := vCache[li]! ++ v
    kCache := kCache.set! li kAll
    vCache := vCache.set! li vAll
    let seqLen := pos + 1
    let mut attnOut : Array Float := Array.replicate h 0.0
    for head in [:cfg.numHeads] do
      let kvHead := head / group
      -- scores
      let mut scores : Array Float := Array.mkEmpty seqLen
      for p in [:seqLen] do
        let kBase := p * kvDim + kvHead * hd
        let mut acc : Float := 0.0
        for i in [:hd] do
          acc := acc + q[head * hd + i]! * kAll[kBase + i]!
        scores := scores.push (acc * scale)
      let probs := softmax scores
      for p in [:seqLen] do
        let vBase := p * kvDim + kvHead * hd
        let pr := probs[p]!
        for i in [:hd] do
          attnOut := attnOut.set! (head * hd + i)
            (attnOut[head * hd + i]! + pr * vAll[vBase + i]!)
    let attnProj := matvec lw.oProj h h attnOut
    for i in [:h] do x := x.set! i (x[i]! + attnProj[i]!)
    -- MLP
    let xn2 := rmsNorm x lw.postNorm cfg.rmsNormEps
    let gate := matvec lw.gateProj cfg.intermediateSize h xn2
    let up := matvec lw.upProj cfg.intermediateSize h xn2
    let mut act : Array Float := Array.mkEmpty cfg.intermediateSize
    for i in [:cfg.intermediateSize] do
      act := act.push (silu gate[i]! * up[i]!)
    let down := matvec lw.downProj h cfg.intermediateSize act
    for i in [:h] do x := x.set! i (x[i]! + down[i]!)
  let xf := rmsNorm x m.finalNorm cfg.rmsNormEps
  let logits := matvec m.embed cfg.vocabSize h xf
  return (logits, ⟨kCache, vCache, pos + 1⟩)

end Model

end LLM
