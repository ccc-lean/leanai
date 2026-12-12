import Lean.Data.Json
import LLM.SafeTensors
import IR.Mps

/-! # Llama 架構 forward（roadmap7 #8，SmolLM2-135M）

30 層 / hidden 576 / intermediate 1536 / GQA 9 Q head、3 KV head、head_dim 64 /
RoPE theta 100000（rotate_half）/ RMSNorm eps 1e-5 / SwiGLU / tied embedding。
權重 bf16 儲存（L3b），純 Lean matvec 內嵌 bf16→f64 轉換（L4a）。
L4 後階段（ir 加速）：`Model.toIrIO` 把權重矩陣一次性 dequantize 成
f32 並上傳為 persistent buffer handle（roadmap8 #1：macOS 常駐
MTLBuffer、Linux CPU shim malloc 複本），`Model.stepIO` 的 matvec
走 `IR.Mps.Buffer.matmul`，每 token 只傳 activation 向量，
不再複製整個權重矩陣。
attention / RMSNorm / RoPE / KV cache 仍在 Lean 端。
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

/-- 推論後端：`pure` 純 Lean bf16 matvec；`ir` 走 ir matmul FFI
（macOS MPS GPU / Linux CPU shim）。 -/
inductive Backend where
  | pure | ir
deriving Repr, BEq, Inhabited

/-- ir 後端權重：各矩陣 dequantize 成 f32 後上傳的 persistent buffer
handle（roadmap8 #1）。總量約 134M 參數 × 4B ≈ 536 MB 常駐 native 端
（macOS MTLBuffer / Linux malloc；bf16 原始儲存的兩倍）。 -/
structure IrLayerWeights where
  qProj : UInt64
  kProj : UInt64
  vProj : UInt64
  oProj : UInt64
  gateProj : UInt64
  upProj : UInt64
  downProj : UInt64
deriving Inhabited

structure IrWeights where
  /-- embedding f32 bytes（Lean 端保留，供 embedding 列擷取）。 -/
  embed : ByteArray
  /-- embedding 矩陣的 persistent handle（lm_head matvec 用）。
  與 `embed` 內容相同、常駐 native 端，故 embedding 佔兩份。 -/
  embedBuf : UInt64
  layers : Array IrLayerWeights
  /-- 常駐 buffer 總位元組數（記憶體報告用）。 -/
  byteSize : Nat
deriving Inhabited

structure Model where
  config : Config
  embed : Tensor
  layers : Array LayerWeights
  finalNorm : Array Float
  /-- ir 後端權重（`Model.toIrIO` 填入；`none` = 純 Lean 路徑）。 -/
  ir : Option IrWeights := none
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
  return ⟨config, embed, layers, finalNorm, none⟩

/-- 轉成 ir 後端：權重矩陣一次性 dequantize 成 f32 並上傳為
persistent buffer handle（roadmap8 #1），清空 bf16 Tensor 儲存
釋放記憶體（norm 向量與 embedding bytes 保留）。
轉換後只能走 `stepIO`（ir 路徑）；純 Lean `step` 會讀到空儲存。
dequant + 上傳約數秒（134M 元素）；用完呼叫 `freeIr` 釋放 handle
（程序結束亦會釋放）。建立中途失敗會拋錯，已建 handle 不回收
（程序即將結束的情境可接受）。 -/
def toIrIO (m : Model) : IO Model := do
  let clear (t : Tensor) : Tensor := ⟨t.shape, .u16 .bf16 #[]⟩
  let upload (t : Tensor) : IO (UInt64 × Nat) := do
    let bytes := t.toF32Bytes
    let buf ← IR.Mps.Buffer.create bytes
    return (buf.id, bytes.size)
  let embedBytes := m.embed.toF32Bytes
  let embedBuf ← IR.Mps.Buffer.create embedBytes
  let mut byteSize := embedBytes.size
  let mut irLayers : Array IrLayerWeights := #[]
  for lw in m.layers do
    let (q, qs) ← upload lw.qProj
    let (k, ks) ← upload lw.kProj
    let (v, vs) ← upload lw.vProj
    let (o, os) ← upload lw.oProj
    let (g, gs) ← upload lw.gateProj
    let (u, us) ← upload lw.upProj
    let (d, ds) ← upload lw.downProj
    byteSize := byteSize + qs + ks + vs + os + gs + us + ds
    irLayers := irLayers.push
      ⟨q, k, v, o, g, u, d⟩
  let ir : IrWeights := ⟨embedBytes, embedBuf.id, irLayers, byteSize⟩
  return { m with
    embed := clear m.embed
    layers := m.layers.map fun lw => { lw with
      qProj := clear lw.qProj, kProj := clear lw.kProj
      vProj := clear lw.vProj, oProj := clear lw.oProj
      gateProj := clear lw.gateProj, upProj := clear lw.upProj
      downProj := clear lw.downProj }
    ir := some ir }

/-- 釋放 ir persistent buffer handle（之後不可再走 ir 路徑）。 -/
def freeIr (m : Model) : IO Unit := do
  match m.ir with
  | none => return
  | some ir =>
    IR.Mps.bufferFreeFF ir.embedBuf
    for lw in ir.layers do
      IR.Mps.bufferFreeFF lw.qProj
      IR.Mps.bufferFreeFF lw.kProj
      IR.Mps.bufferFreeFF lw.vProj
      IR.Mps.bufferFreeFF lw.oProj
      IR.Mps.bufferFreeFF lw.gateProj
      IR.Mps.bufferFreeFF lw.upProj
      IR.Mps.bufferFreeFF lw.downProj

/-- ir 後端常駐 buffer 總位元組數（記憶體報告用）。 -/
def irByteSize (ir : IrWeights) : Nat := ir.byteSize

/-- Array Float（f64）→ f32 LE ByteArray。 -/
def f32BytesOfVec (x : Array Float) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  for v in x do
    let bits := v.toFloat32.toBits
    out := out.push bits.toUInt8
    out := out.push (bits >>> 8).toUInt8
    out := out.push (bits >>> 16).toUInt8
    out := out.push (bits >>> 24).toUInt8
  return out

/-- f32 LE ByteArray → Array Float（f64）。 -/
def vecOfF32Bytes (b : ByteArray) : Array Float :=
  (Array.range (b.size / 4)).map fun i =>
    let bits : UInt32 :=
      b[i*4]!.toUInt32 ||| (b[i*4+1]!.toUInt32 <<< 8) |||
      (b[i*4+2]!.toUInt32 <<< 16) ||| (b[i*4+3]!.toUInt32 <<< 24)
    (Float32.ofBits bits).toFloat

/-- ir 後端 matvec：y = W x 以 matmul（rows×cols）·（cols×1）走 FFI，
W 為 persistent buffer handle（只傳 activation）。
f32 運算（純 Lean 路徑是 f64 累加，logits 有 ~1e-5 級差異）。 -/
def matvecIr (w : UInt64) (rows cols : Nat) (x : Array Float) :
    IO (Array Float) := do
  let out ← IR.Mps.matmulBufFF w (f32BytesOfVec x)
    (UInt64.ofNat rows) 1 (UInt64.ofNat cols)
  return vecOfF32Bytes out

/-- KV cache：每層 flat K、V（positions × kvHeads*headDim）。 -/
structure KVCache where
  k : Array (Array Float)
  v : Array (Array Float)
  len : Nat
deriving Inhabited

def KVCache.empty (config : Config) : KVCache :=
  ⟨Array.replicate config.numLayers #[], Array.replicate config.numLayers #[], 0⟩

/-- embedding 列（純 Lean bf16/f16 儲存）。 -/
def embedRowPure (m : Model) (token : Nat) : Array Float := Id.run do
  let h := m.config.hiddenSize
  let mut x : Array Float := Array.mkEmpty h
  match m.embed.storage with
  | .u16 .bf16 d =>
    for i in [:h] do x := x.push (bf16Fast d[token * h + i]!)
  | .u16 .f16 d =>
    for i in [:h] do x := x.push (f16Fast d[token * h + i]!)
  | _ =>
    for i in [:h] do x := x.push (m.embed.get (token * h + i))
  return x

/-- embedding 列（ir f32 ByteArray）。 -/
def embedRowIr (m : Model) (token : Nat) : Array Float :=
  match m.ir with
  | some ir =>
    let h := m.config.hiddenSize
    vecOfF32Bytes (ir.embed.extract (token * h * 4) ((token + 1) * h * 4))
  | none => embedRowPure m token

/-- 單 token forward（matvec 與 embedding 列由呼叫端注入，
純 Lean / ir 兩路徑共用同一份 forward 邏輯）。
`mv w iw rows cols x`：`w` 是 bf16 Tensor，`iw` 是對應的
ir persistent buffer handle（模型未轉 ir 時為 none）。 -/
def stepWith {M : Type → Type} [Monad M]
    (mv : Tensor → Option UInt64 → Nat → Nat → Array Float →
      M (Array Float))
    (embedRow : Model → Nat → Array Float)
    (m : Model) (cache : KVCache) (token pos : Nat) :
    M (Array Float × KVCache) := do
  let cfg := m.config
  let h := cfg.hiddenSize
  let hd := cfg.headDim
  let kvDim := cfg.numKvHeads * hd
  let group := cfg.numHeads / cfg.numKvHeads
  let mut x : Array Float := embedRow m token
  let (cos, sin) := ropeCosSin cfg.ropeTheta hd pos
  let mut kCache := cache.k
  let mut vCache := cache.v
  let scale := 1.0 / Float.sqrt hd.toFloat
  for li in [:cfg.numLayers] do
    let lw := m.layers[li]!
    let irw : Option IrLayerWeights := m.ir.map (·.layers[li]!)
    -- attention
    let xn := rmsNorm x lw.inputNorm cfg.rmsNormEps
    let mut q ← mv lw.qProj (irw.map (·.qProj)) h h xn
    let mut k ← mv lw.kProj (irw.map (·.kProj)) kvDim h xn
    let v ← mv lw.vProj (irw.map (·.vProj)) kvDim h xn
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
    let attnProj ← mv lw.oProj (irw.map (·.oProj)) h h attnOut
    for i in [:h] do x := x.set! i (x[i]! + attnProj[i]!)
    -- MLP
    let xn2 := rmsNorm x lw.postNorm cfg.rmsNormEps
    let gate ← mv lw.gateProj (irw.map (·.gateProj)) cfg.intermediateSize h xn2
    let up ← mv lw.upProj (irw.map (·.upProj)) cfg.intermediateSize h xn2
    let mut act : Array Float := Array.mkEmpty cfg.intermediateSize
    for i in [:cfg.intermediateSize] do
      act := act.push (silu gate[i]! * up[i]!)
    let down ← mv lw.downProj (irw.map (·.downProj)) h cfg.intermediateSize act
    for i in [:h] do x := x.set! i (x[i]! + down[i]!)
  let xf := rmsNorm x m.finalNorm cfg.rmsNormEps
  let logits ← mv m.embed (m.ir.map (·.embedBuf)) cfg.vocabSize h xf
  return (logits, ⟨kCache, vCache, pos + 1⟩)

/-- 單 token forward（純 Lean bf16 matvec，f64 累加）。 -/
def step (m : Model) (cache : KVCache) (token pos : Nat) :
    Array Float × KVCache :=
  stepWith (M := Id) (fun w _ rows cols x => pure (matvec w rows cols x))
    embedRowPure m cache token pos

/-- 單 token forward（IO 版）：模型已 `toIrIO` 時 matvec 走 ir FFI
（macOS MPS / Linux CPU shim，f32 運算）；未轉 ir 時退回純 Lean。
注意 ir 路徑的 f32 累加與純路徑 f64 有 ~1e-5 級 logits 差異，
greedy 近乎平手時可能選到不同 token（實測見 LlmCheck）。 -/
def stepIO (m : Model) (cache : KVCache) (token pos : Nat) :
    IO (Array Float × KVCache) :=
  match m.ir with
  | some _ =>
    stepWith (fun _ iw rows cols x =>
      match iw with
      | some w => matvecIr w rows cols x
      | none => throw (IO.userError "stepIO: ir weights missing"))
      embedRowIr m cache token pos
  | none => pure (step m cache token pos)

end Model

end LLM
