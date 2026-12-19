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
roadmap8 #4（維持 0.1B）：int8 量化（per-group 對稱、`Model.quantize`、
`--quant int8`）與批次 prefill（`Model.prefill`/`prefillIO`，
layer-wise matmul 取代逐 token matvec，lm_head 只算最後一個位置）。 -/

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

/-! ## int8 量化（roadmap8 #4）

per-group 對稱量化：每列沿 cols 切 group（64 元素），每 group 一個
f32 scale = max|w| / 127，權重存 int8（ByteArray 兩補數）。
選 per-group 而非 per-row：576/1536 維列內 outlier 會拉大整列 scale，
group 64 把誤差局部化，scale 開銷僅 4B/64 參數（6.25%）。
SmolLM2 全部矩陣 cols（576/1536）皆為 64 倍數。
總量約 134M int8 + 2.1M scales ≈ 143 MB（bf16 269 MB、f32 536 MB）。
計算 dequant-on-the-fly：matvec 內層 int8→f64 乘 activation，
group 結束乘 scale 累加；不物化 f32 權重。 -/

/-- 量化 group 大小（沿 cols）。 -/
def quantGroupSize : Nat := 64

/-- int8 位元組 → f64 查表（`Int8.toInt.toFloat` 逐元素轉換實測比
bf16 解碼慢一個數量級，查表後只剩一次陣列讀取）。 -/
def int8FloatTable : Array Float :=
  (Array.range 256).map fun i => (i.toUInt8.toInt8.toInt).toFloat

@[inline] def int8Float (b : UInt8) : Float := int8FloatTable[b.toNat]!

structure QuantMatrix where
  rows : Nat
  cols : Nat
  /-- int8 權重（row-major，兩補數存 UInt8）。 -/
  data : ByteArray
  /-- per-(row,group) f32 scale，LE 打包，長度 rows × groups × 4。 -/
  scales : ByteArray
deriving Inhabited

namespace QuantMatrix

def groups (qm : QuantMatrix) : Nat :=
  (qm.cols + quantGroupSize - 1) / quantGroupSize

def byteSize (qm : QuantMatrix) : Nat := qm.data.size + qm.scales.size

/-- 讀第 i 個 f32 scale（LE）。 -/
@[inline] def scaleAtBytes (b : ByteArray) (i : Nat) : Float :=
  let bits : UInt32 :=
    b[i*4]!.toUInt32 ||| (b[i*4+1]!.toUInt32 <<< 8) |||
    (b[i*4+2]!.toUInt32 <<< 16) ||| (b[i*4+3]!.toUInt32 <<< 24)
  (Float32.ofBits bits).toFloat

@[inline] def scaleAt (qm : QuantMatrix) (i : Nat) : Float :=
  scaleAtBytes qm.scales i

/-- 反量化單一元素（測試/embedding 列用，熱路徑勿逐元素呼叫）。 -/
def elem (qm : QuantMatrix) (r c : Nat) : Float :=
  let q := int8Float qm.data[r * qm.cols + c]!
  q * qm.scaleAt (r * qm.groups + c / quantGroupSize)

/-- 整個矩陣反量化成 f32 LE ByteArray（ir 後端上傳用）。 -/
def toF32Bytes (qm : QuantMatrix) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity (qm.rows * qm.cols * 4)
  let gs := quantGroupSize
  for r in [:qm.rows] do
    for g in [:qm.groups] do
      let scale := qm.scaleAt (r * qm.groups + g)
      let c0 := g * gs
      let c1 := min (c0 + gs) qm.cols
      for c in [c0:c1] do
        let v := int8Float qm.data[r * qm.cols + c]! * scale
        let bits := v.toFloat32.toBits
        out := out.push bits.toUInt8
        out := out.push (bits >>> 8).toUInt8
        out := out.push (bits >>> 16).toUInt8
        out := out.push (bits >>> 24).toUInt8
  return out

end QuantMatrix

/-- 把 [rows × cols] Tensor 量化成 int8（per-group 對稱）。
兩趟掃描：先求每 group max|w|，再寫 int8。134M 參數全模型
量化約數秒至十餘秒（CLI 印耗時）。 -/
def quantizeTensor (w : Tensor) (rows cols : Nat) : QuantMatrix := Id.run do
  let gs := quantGroupSize
  let groups := (cols + gs - 1) / gs
  let mut data : ByteArray := ByteArray.emptyWithCapacity (rows * cols)
  let mut scales : ByteArray := ByteArray.emptyWithCapacity (rows * groups * 4)
  -- 元素解碼（bf16 熱路徑；f16/f32 走 Tensor.get）
  let get : Nat → Float := match w.storage with
    | .u16 .bf16 d => fun i => bf16Fast d[i]!
    | _ => fun i => w.get i
  for r in [:rows] do
    let base := r * cols
    for g in [:groups] do
      let c0 := g * gs
      let c1 := min (c0 + gs) cols
      let mut mx : Float := 0.0
      for c in [c0:c1] do
        let a := Float.abs (get (base + c))
        if a > mx then mx := a
      let scale := if mx == 0.0 then 1.0 else mx / 127.0
      let bits := scale.toFloat32.toBits
      scales := scales.push bits.toUInt8
      scales := scales.push (bits >>> 8).toUInt8
      scales := scales.push (bits >>> 16).toUInt8
      scales := scales.push (bits >>> 24).toUInt8
      let inv := 1.0 / scale
      for c in [c0:c1] do
        let q := Float.round (get (base + c) * inv)
        let qi : Int := max (-127) (min 127 q.toInt64.toInt)
        data := data.push qi.toInt8.toUInt8
  return ⟨rows, cols, data, scales⟩

/-- y = W x，W 為 int8 量化矩陣，dequant-on-the-fly。 -/
def matvecQuant (qm : QuantMatrix) (x : Array Float) : Array Float := Id.run do
  let gs := quantGroupSize
  let groups := qm.groups
  let cols := qm.cols
  -- hoist 到 local：逐元素走 qm.data/qm.scales 投影 + 全域查表
  -- 實測比 bf16 matvec 慢一個數量級
  let data := qm.data
  let scales := qm.scales
  let tbl := int8FloatTable
  let mut y : Array Float := Array.mkEmpty qm.rows
  for r in [:qm.rows] do
    let base := r * cols
    let mut acc : Float := 0.0
    for g in [:groups] do
      let c0 := g * gs
      let c1 := min (c0 + gs) cols
      let mut gacc : Float := 0.0
      for c in [c0:c1] do
        gacc := gacc + tbl[data[base + c]!.toNat]! * x[c]!
      acc := acc + QuantMatrix.scaleAtBytes scales (r * groups + g) * gacc
    y := y.push acc
  return y

structure QuantLayerWeights where
  qProj : QuantMatrix
  kProj : QuantMatrix
  vProj : QuantMatrix
  oProj : QuantMatrix
  gateProj : QuantMatrix
  upProj : QuantMatrix
  downProj : QuantMatrix
deriving Inhabited

structure QuantWeights where
  embed : QuantMatrix
  layers : Array QuantLayerWeights
  /-- int8 data + scales 總位元組數（記憶體報告用）。 -/
  byteSize : Nat
deriving Inhabited

/-! ## 批次 matmul（prefill 用，roadmap8 #4）

`xs` 為 [t × cols] flat，輸出 [t × rows] flat：
out[p, r] = Σ_c W[r, c] · xs[p, c]。
迴圈序 r → p 分塊(8) → c：權重元素解碼一次重用 8 次；
每輸出元素仍依 c 遞增累加，與逐 token matvec 的 f64 累加順序相同，
故純路徑批次 prefill 與逐 token logits 逐位元一致（LlmCheck 驗證）。 -/

/-- 批次 kernel 內層：尾遞迴 8 累加器（mut 變數版實測慢約 4 倍，
Lean do 的 mut 狀態執行緒化在多累加器時開銷大）。 -/
def matmulBatchBf16Loop (d : Array UInt16) (base : Nat) (xsT : Array Float)
    (t pb cols c : Nat) (a0 a1 a2 a3 a4 a5 a6 a7 : Float) :
    Float × Float × Float × Float × Float × Float × Float × Float :=
  if c < cols then
    let wv := bf16Fast d[base + c]!
    let xo := c * t + pb
    matmulBatchBf16Loop d base xsT t pb cols (c + 1)
      (a0 + wv * xsT[xo]!) (a1 + wv * xsT[xo + 1]!)
      (a2 + wv * xsT[xo + 2]!) (a3 + wv * xsT[xo + 3]!)
      (a4 + wv * xsT[xo + 4]!) (a5 + wv * xsT[xo + 5]!)
      (a6 + wv * xsT[xo + 6]!) (a7 + wv * xsT[xo + 7]!)
  else (a0, a1, a2, a3, a4, a5, a6, a7)

def matmulBatchBf16 (d : Array UInt16) (rows cols : Nat)
    (xs : Array Float) (t : Nat) : Array Float := Id.run do
  let mut out : Array Float := Array.replicate (t * rows) 0.0
  let xsT : Array Float := Id.run do
    if t < 8 then return #[]
    let mut tr : Array Float := Array.mkEmpty (cols * t)
    for c in [:cols] do
      for pp in [:t] do tr := tr.push xs[pp * cols + c]!
    return tr
  for r in [:rows] do
    let base := r * cols
    for bi in [:(t + 7) / 8] do
      let pb := bi * 8
      if pb + 8 ≤ t then
        let (a0, a1, a2, a3, a4, a5, a6, a7) :=
          matmulBatchBf16Loop d base xsT t pb cols 0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0
        out := out.set! (pb * rows + r) a0
        out := out.set! ((pb + 1) * rows + r) a1
        out := out.set! ((pb + 2) * rows + r) a2
        out := out.set! ((pb + 3) * rows + r) a3
        out := out.set! ((pb + 4) * rows + r) a4
        out := out.set! ((pb + 5) * rows + r) a5
        out := out.set! ((pb + 6) * rows + r) a6
        out := out.set! ((pb + 7) * rows + r) a7
      else
        for pp in [pb:t] do
          let mut acc : Float := 0.0
          for c in [:cols] do
            acc := acc + bf16Fast d[base + c]! * xs[pp * cols + c]!
          out := out.set! (pp * rows + r) acc
  return out

/-- 批次 kernel 內層：尾遞迴 8 累加器（mut 變數版實測慢約 4 倍，
Lean do 的 mut 狀態執行緒化在多累加器時開銷大）。 -/
def matmulBatchF16Loop (d : Array UInt16) (base : Nat) (xsT : Array Float)
    (t pb cols c : Nat) (a0 a1 a2 a3 a4 a5 a6 a7 : Float) :
    Float × Float × Float × Float × Float × Float × Float × Float :=
  if c < cols then
    let wv := f16Fast d[base + c]!
    let xo := c * t + pb
    matmulBatchF16Loop d base xsT t pb cols (c + 1)
      (a0 + wv * xsT[xo]!) (a1 + wv * xsT[xo + 1]!)
      (a2 + wv * xsT[xo + 2]!) (a3 + wv * xsT[xo + 3]!)
      (a4 + wv * xsT[xo + 4]!) (a5 + wv * xsT[xo + 5]!)
      (a6 + wv * xsT[xo + 6]!) (a7 + wv * xsT[xo + 7]!)
  else (a0, a1, a2, a3, a4, a5, a6, a7)

def matmulBatchF16 (d : Array UInt16) (rows cols : Nat)
    (xs : Array Float) (t : Nat) : Array Float := Id.run do
  let mut out : Array Float := Array.replicate (t * rows) 0.0
  let xsT : Array Float := Id.run do
    if t < 8 then return #[]
    let mut tr : Array Float := Array.mkEmpty (cols * t)
    for c in [:cols] do
      for pp in [:t] do tr := tr.push xs[pp * cols + c]!
    return tr
  for r in [:rows] do
    let base := r * cols
    for bi in [:(t + 7) / 8] do
      let pb := bi * 8
      if pb + 8 ≤ t then
        let (a0, a1, a2, a3, a4, a5, a6, a7) :=
          matmulBatchF16Loop d base xsT t pb cols 0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0
        out := out.set! (pb * rows + r) a0
        out := out.set! ((pb + 1) * rows + r) a1
        out := out.set! ((pb + 2) * rows + r) a2
        out := out.set! ((pb + 3) * rows + r) a3
        out := out.set! ((pb + 4) * rows + r) a4
        out := out.set! ((pb + 5) * rows + r) a5
        out := out.set! ((pb + 6) * rows + r) a6
        out := out.set! ((pb + 7) * rows + r) a7
      else
        for pp in [pb:t] do
          let mut acc : Float := 0.0
          for c in [:cols] do
            acc := acc + f16Fast d[base + c]! * xs[pp * cols + c]!
          out := out.set! (pp * rows + r) acc
  return out

/-- 批次 kernel 內層：尾遞迴 8 累加器（mut 變數版實測慢約 4 倍，
Lean do 的 mut 狀態執行緒化在多累加器時開銷大）。 -/
def matmulBatchF32Loop (d : Array Float) (base : Nat) (xsT : Array Float)
    (t pb cols c : Nat) (a0 a1 a2 a3 a4 a5 a6 a7 : Float) :
    Float × Float × Float × Float × Float × Float × Float × Float :=
  if c < cols then
    let wv := d[base + c]!
    let xo := c * t + pb
    matmulBatchF32Loop d base xsT t pb cols (c + 1)
      (a0 + wv * xsT[xo]!) (a1 + wv * xsT[xo + 1]!)
      (a2 + wv * xsT[xo + 2]!) (a3 + wv * xsT[xo + 3]!)
      (a4 + wv * xsT[xo + 4]!) (a5 + wv * xsT[xo + 5]!)
      (a6 + wv * xsT[xo + 6]!) (a7 + wv * xsT[xo + 7]!)
  else (a0, a1, a2, a3, a4, a5, a6, a7)

def matmulBatchF32 (d : Array Float) (rows cols : Nat)
    (xs : Array Float) (t : Nat) : Array Float := Id.run do
  let mut out : Array Float := Array.replicate (t * rows) 0.0
  let xsT : Array Float := Id.run do
    if t < 8 then return #[]
    let mut tr : Array Float := Array.mkEmpty (cols * t)
    for c in [:cols] do
      for pp in [:t] do tr := tr.push xs[pp * cols + c]!
    return tr
  for r in [:rows] do
    let base := r * cols
    for bi in [:(t + 7) / 8] do
      let pb := bi * 8
      if pb + 8 ≤ t then
        let (a0, a1, a2, a3, a4, a5, a6, a7) :=
          matmulBatchF32Loop d base xsT t pb cols 0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0
        out := out.set! (pb * rows + r) a0
        out := out.set! ((pb + 1) * rows + r) a1
        out := out.set! ((pb + 2) * rows + r) a2
        out := out.set! ((pb + 3) * rows + r) a3
        out := out.set! ((pb + 4) * rows + r) a4
        out := out.set! ((pb + 5) * rows + r) a5
        out := out.set! ((pb + 6) * rows + r) a6
        out := out.set! ((pb + 7) * rows + r) a7
      else
        for pp in [pb:t] do
          let mut acc : Float := 0.0
          for c in [:cols] do
            acc := acc + d[base + c]! * xs[pp * cols + c]!
          out := out.set! (pp * rows + r) acc
  return out

/-- 批次 y = W X（bf16/f16/f32 儲存）。 -/
def matmulBatch (w : Tensor) (rows cols : Nat)
    (xs : Array Float) (t : Nat) : Array Float :=
  match w.storage with
  | .u16 .bf16 d => matmulBatchBf16 d rows cols xs t
  | .u16 .f16 d => matmulBatchF16 d rows cols xs t
  | .u16 .f32 _ => Array.replicate (t * rows) 0.0
  | .f32 d => matmulBatchF32 d rows cols xs t

/-- int8 批次 kernel 內層（尾遞迴；scale 每 group 邊界刷新）。 -/
def matmulBatchQuantLoop (data scales : ByteArray) (tbl : Array Float)
    (base scaleBase : Nat) (xsT : Array Float)
    (t pb cols c left : Nat) (scale : Float)
    (a0 a1 a2 a3 a4 a5 a6 a7 : Float) :
    Float × Float × Float × Float × Float × Float × Float × Float :=
  if c < cols then
    let (scale, left) :=
      if left == 0 then
        (QuantMatrix.scaleAtBytes scales
          (scaleBase + c / quantGroupSize), quantGroupSize)
      else (scale, left)
    let wv := tbl[data[base + c]!.toNat]! * scale
    let xo := c * t + pb
    matmulBatchQuantLoop data scales tbl base scaleBase xsT t pb cols
      (c + 1) (left - 1) scale
      (a0 + wv * xsT[xo]!) (a1 + wv * xsT[xo + 1]!)
      (a2 + wv * xsT[xo + 2]!) (a3 + wv * xsT[xo + 3]!)
      (a4 + wv * xsT[xo + 4]!) (a5 + wv * xsT[xo + 5]!)
      (a6 + wv * xsT[xo + 6]!) (a7 + wv * xsT[xo + 7]!)
  else (a0, a1, a2, a3, a4, a5, a6, a7)

/-- 批次 y = W X，W 為 int8 量化矩陣。
累加依 c 遞增，與 `matvecQuant` 的 group 部分和順序略有 f64 捨入差。 -/
def matmulBatchQuant (qm : QuantMatrix)
    (xs : Array Float) (t : Nat) : Array Float := Id.run do
  let gs := quantGroupSize
  let groups := qm.groups
  let cols := qm.cols
  let data := qm.data
  let scales := qm.scales
  let tbl := int8FloatTable
  let xsT : Array Float := Id.run do
    if t < 8 then return #[]
    let mut tr : Array Float := Array.mkEmpty (cols * t)
    for c in [:cols] do
      for pp in [:t] do tr := tr.push xs[pp * cols + c]!
    return tr
  let mut out : Array Float := Array.replicate (t * qm.rows) 0.0
  for r in [:qm.rows] do
    let base := r * cols
    for bi in [:(t + 7) / 8] do
      let pb := bi * 8
      if pb + 8 ≤ t then
        let (a0, a1, a2, a3, a4, a5, a6, a7) :=
          matmulBatchQuantLoop data scales tbl base (r * groups) xsT
            t pb cols 0 0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0
        out := out.set! (pb * qm.rows + r) a0
        out := out.set! ((pb + 1) * qm.rows + r) a1
        out := out.set! ((pb + 2) * qm.rows + r) a2
        out := out.set! ((pb + 3) * qm.rows + r) a3
        out := out.set! ((pb + 4) * qm.rows + r) a4
        out := out.set! ((pb + 5) * qm.rows + r) a5
        out := out.set! ((pb + 6) * qm.rows + r) a6
        out := out.set! ((pb + 7) * qm.rows + r) a7
      else
        for pp in [pb:t] do
          let mut acc : Float := 0.0
          for g in [:groups] do
            let scale := QuantMatrix.scaleAtBytes scales (r * groups + g)
            let c0 := g * gs
            let c1 := min (c0 + gs) cols
            let mut gacc : Float := 0.0
            for c in [c0:c1] do
              gacc := gacc + tbl[data[base + c]!.toNat]! *
                xs[pp * cols + c]!
            acc := acc + scale * gacc
          out := out.set! (pp * qm.rows + r) acc
  return out

structure Model where
  config : Config
  embed : Tensor
  layers : Array LayerWeights
  finalNorm : Array Float
  /-- ir 後端權重（`Model.toIrIO` 填入；`none` = 純 Lean 路徑）。 -/
  ir : Option IrWeights := none
  /-- int8 量化權重（`Model.quantize` 填入並清空 bf16 Tensor；
  與 ir 並存時 ir 路徑優先，`toIrIO` 會清掉 quant）。 -/
  quant : Option QuantWeights := none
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
  return ⟨config, embed, layers, finalNorm, none, none⟩

/-- 轉成 int8 量化模型：全部矩陣（含 embedding/lm_head）per-group
對稱量化，清空 bf16 Tensor 釋放記憶體（norm 向量保留）。
量化後純路徑走 dequant-on-the-fly matvec；greedy 與 bf16 不再保證
逐 token 一致（品質量測見 LlmCheck / CLI --quant int8）。 -/
def quantize (m : Model) : Model :=
  let cfg := m.config
  let h := cfg.hiddenSize
  let kvDim := cfg.numKvHeads * cfg.headDim
  let clear (t : Tensor) : Tensor := ⟨t.shape, .u16 .bf16 #[]⟩
  let embed := quantizeTensor m.embed cfg.vocabSize h
  let layers := m.layers.map fun lw => ({
    qProj := quantizeTensor lw.qProj h h
    kProj := quantizeTensor lw.kProj kvDim h
    vProj := quantizeTensor lw.vProj kvDim h
    oProj := quantizeTensor lw.oProj h h
    gateProj := quantizeTensor lw.gateProj cfg.intermediateSize h
    upProj := quantizeTensor lw.upProj cfg.intermediateSize h
    downProj := quantizeTensor lw.downProj h cfg.intermediateSize
  } : QuantLayerWeights)
  let byteSize := embed.byteSize + layers.foldl (fun acc lw =>
    acc + lw.qProj.byteSize + lw.kProj.byteSize + lw.vProj.byteSize +
      lw.oProj.byteSize + lw.gateProj.byteSize + lw.upProj.byteSize +
      lw.downProj.byteSize) 0
  { m with
    embed := clear m.embed
    layers := m.layers.map fun lw => { lw with
      qProj := clear lw.qProj, kProj := clear lw.kProj
      vProj := clear lw.vProj, oProj := clear lw.oProj
      gateProj := clear lw.gateProj, upProj := clear lw.upProj
      downProj := clear lw.downProj }
    quant := some ⟨embed, layers, byteSize⟩ }

/-- int8 量化權重總位元組數（記憶體報告用）。 -/
def quantByteSize (m : Model) : Nat :=
  m.quant.map (·.byteSize) |>.getD 0

/-- 轉成 ir 後端：權重矩陣一次性 dequantize 成 f32 並上傳為
persistent buffer handle（roadmap8 #1），清空 bf16 Tensor 儲存
釋放記憶體（norm 向量與 embedding bytes 保留）。
轉換後只能走 `stepIO`（ir 路徑）；純 Lean `step` 會讀到空儲存。
dequant + 上傳約數秒（134M 元素）；用完呼叫 `freeIr` 釋放 handle
（程序結束亦會釋放）。建立中途失敗會拋錯，已建 handle 不回收
（程序即將結束的情境可接受）。 -/
def toIrIO (m : Model) : IO Model := do
  let clear (t : Tensor) : Tensor := ⟨t.shape, .u16 .bf16 #[]⟩
  -- 量化模型走 ir：int8 反量化成 f32 上傳（品質同 int8、常駐量同 f32；
  -- native int8 matmul 未實作，MPS/CPU shim 無 int8 路徑）
  let upload (t : Tensor) (qm : Option QuantMatrix) : IO (UInt64 × Nat) := do
    let bytes := match qm with
      | some q => q.toF32Bytes
      | none => t.toF32Bytes
    let buf ← IR.Mps.Buffer.create bytes
    return (buf.id, bytes.size)
  let embedBytes := match m.quant with
    | some q => q.embed.toF32Bytes
    | none => m.embed.toF32Bytes
  let embedBuf ← IR.Mps.Buffer.create embedBytes
  let mut byteSize := embedBytes.size
  let mut irLayers : Array IrLayerWeights := #[]
  for li in [:m.layers.size] do
    let lw := m.layers[li]!
    let qw := m.quant.map (·.layers[li]!)
    let (q, qs) ← upload lw.qProj (qw.map (·.qProj))
    let (k, ks) ← upload lw.kProj (qw.map (·.kProj))
    let (v, vs) ← upload lw.vProj (qw.map (·.vProj))
    let (o, os) ← upload lw.oProj (qw.map (·.oProj))
    let (g, gs) ← upload lw.gateProj (qw.map (·.gateProj))
    let (u, us) ← upload lw.upProj (qw.map (·.upProj))
    let (d, ds) ← upload lw.downProj (qw.map (·.downProj))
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
    ir := some ir
    quant := none }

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

/-- embedding 列（純 Lean bf16/f16 儲存；量化模型走 int8 反量化）。 -/
def embedRowPure (m : Model) (token : Nat) : Array Float := Id.run do
  let h := m.config.hiddenSize
  let mut x : Array Float := Array.mkEmpty h
  if let some q := m.quant then
    for i in [:h] do x := x.push (q.embed.elem token i)
    return x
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
    (mv : Tensor → Option UInt64 → Option QuantMatrix → Nat → Nat →
      Array Float → M (Array Float))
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
    let qw : Option QuantLayerWeights := m.quant.map (·.layers[li]!)
    -- attention
    let xn := rmsNorm x lw.inputNorm cfg.rmsNormEps
    let mut q ← mv lw.qProj (irw.map (·.qProj)) (qw.map (·.qProj)) h h xn
    let mut k ← mv lw.kProj (irw.map (·.kProj)) (qw.map (·.kProj)) kvDim h xn
    let v ← mv lw.vProj (irw.map (·.vProj)) (qw.map (·.vProj)) kvDim h xn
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
    let attnProj ← mv lw.oProj (irw.map (·.oProj)) (qw.map (·.oProj)) h h attnOut
    for i in [:h] do x := x.set! i (x[i]! + attnProj[i]!)
    -- MLP
    let xn2 := rmsNorm x lw.postNorm cfg.rmsNormEps
    let gate ← mv lw.gateProj (irw.map (·.gateProj)) (qw.map (·.gateProj)) cfg.intermediateSize h xn2
    let up ← mv lw.upProj (irw.map (·.upProj)) (qw.map (·.upProj)) cfg.intermediateSize h xn2
    let mut act : Array Float := Array.mkEmpty cfg.intermediateSize
    for i in [:cfg.intermediateSize] do
      act := act.push (silu gate[i]! * up[i]!)
    let down ← mv lw.downProj (irw.map (·.downProj)) (qw.map (·.downProj)) h cfg.intermediateSize act
    for i in [:h] do x := x.set! i (x[i]! + down[i]!)
  let xf := rmsNorm x m.finalNorm cfg.rmsNormEps
  let logits ← mv m.embed (m.ir.map (·.embedBuf)) (m.quant.map (·.embed)) cfg.vocabSize h xf
  return (logits, ⟨kCache, vCache, pos + 1⟩)

/-- 單 token forward（純 Lean bf16 matvec，f64 累加）。 -/
def step (m : Model) (cache : KVCache) (token pos : Nat) :
    Array Float × KVCache :=
  stepWith (M := Id) (fun w _ qm rows cols x => pure (match qm with
      | some q => matvecQuant q x
      | none => matvec w rows cols x))
    embedRowPure m cache token pos

/-- 單 token forward（IO 版）：模型已 `toIrIO` 時 matvec 走 ir FFI
（macOS MPS / Linux CPU shim，f32 運算）；未轉 ir 時退回純 Lean。
注意 ir 路徑的 f32 累加與純路徑 f64 有 ~1e-5 級 logits 差異，
greedy 近乎平手時可能選到不同 token（實測見 LlmCheck）。 -/
def stepIO (m : Model) (cache : KVCache) (token pos : Nat) :
    IO (Array Float × KVCache) :=
  match m.ir with
  | some _ =>
    stepWith (fun _ iw _ rows cols x =>
      match iw with
      | some w => matvecIr w rows cols x
      | none => throw (IO.userError "stepIO: ir weights missing"))
      embedRowIr m cache token pos
  | none => pure (step m cache token pos)

/-! ## 批次 prefill（roadmap8 #4）

整段 ids 一次 layer-wise 處理：投影走 matmul（權重解碼一次重用 t 次），
attention 對每位置 causal 讀 cache + 本批 K/V，lm_head 只算最後位置
（逐 token prefill 每 token 都算 49152×576 的 logits，佔約 21% MAC）。
回傳最後位置 logits 與更新後 KV cache（len 增加 ids.size）。
呼叫端保證 cache.len + ids.size ≤ maxPositions、ids 非空。 -/

/-- 批次 prefill 核心（matmul 與 embedding 列由呼叫端注入）。
`mm w iw qm rows cols xs t`：xs [t × cols] → [t × rows]。 -/
def prefillWith {M : Type → Type} [Monad M]
    (mm : Tensor → Option UInt64 → Option QuantMatrix → Nat → Nat →
      Array Float → Nat → M (Array Float))
    (embedRow : Model → Nat → Array Float)
    (m : Model) (cache : KVCache) (ids : Array Nat) :
    M (Array Float × KVCache) := do
  let cfg := m.config
  let h := cfg.hiddenSize
  let hd := cfg.headDim
  let kvDim := cfg.numKvHeads * hd
  let group := cfg.numHeads / cfg.numKvHeads
  let t := ids.size
  let startPos := cache.len
  -- X [t × h] = embedding 列
  let mut xs : Array Float := Array.mkEmpty (t * h)
  for id in ids do xs := xs ++ embedRow m id
  -- 每位置 RoPE 表
  let mut rope : Array (Array Float × Array Float) := #[]
  for p in [:t] do
    rope := rope.push (ropeCosSin cfg.ropeTheta hd (startPos + p))
  let mut kCache := cache.k
  let mut vCache := cache.v
  let scale := 1.0 / Float.sqrt hd.toFloat
  for li in [:cfg.numLayers] do
    let lw := m.layers[li]!
    let irw : Option IrLayerWeights := m.ir.map (·.layers[li]!)
    let qw : Option QuantLayerWeights := m.quant.map (·.layers[li]!)
    -- attention 投影（批次 matmul）
    let mut xn : Array Float := Array.mkEmpty (t * h)
    for p in [:t] do
      xn := xn ++ rmsNorm (xs.extract (p * h) ((p + 1) * h))
        lw.inputNorm cfg.rmsNormEps
    let mut q ← mm lw.qProj (irw.map (·.qProj)) (qw.map (·.qProj)) h h xn t
    let mut k ← mm lw.kProj (irw.map (·.kProj)) (qw.map (·.kProj)) kvDim h xn t
    let v ← mm lw.vProj (irw.map (·.vProj)) (qw.map (·.vProj)) kvDim h xn t
    for p in [:t] do
      let (cos, sin) := rope[p]!
      for head in [:cfg.numHeads] do
        let off := p * h + head * hd
        let row := applyRope (q.extract off (off + hd)) 0 hd cos sin
        for i in [:hd] do q := q.set! (off + i) row[i]!
      for head in [:cfg.numKvHeads] do
        let off := p * kvDim + head * hd
        let row := applyRope (k.extract off (off + hd)) 0 hd cos sin
        for i in [:hd] do k := k.set! (off + i) row[i]!
    let kAll := kCache[li]! ++ k
    let vAll := vCache[li]! ++ v
    kCache := kCache.set! li kAll
    vCache := vCache.set! li vAll
    -- causal attention（每位置讀 startPos + p + 1 個 K/V）
    let mut attnOut : Array Float := Array.replicate (t * h) 0.0
    for p in [:t] do
      let seqLen := startPos + p + 1
      for head in [:cfg.numHeads] do
        let kvHead := head / group
        let qBase := p * h + head * hd
        let mut scores : Array Float := Array.mkEmpty seqLen
        for sp in [:seqLen] do
          let kBase := sp * kvDim + kvHead * hd
          let mut acc : Float := 0.0
          for i in [:hd] do
            acc := acc + q[qBase + i]! * kAll[kBase + i]!
          scores := scores.push (acc * scale)
        let probs := softmax scores
        for sp in [:seqLen] do
          let vBase := sp * kvDim + kvHead * hd
          let pr := probs[sp]!
          for i in [:hd] do
            attnOut := attnOut.set! (qBase + i)
              (attnOut[qBase + i]! + pr * vAll[vBase + i]!)
    let attnProj ← mm lw.oProj (irw.map (·.oProj)) (qw.map (·.oProj)) h h attnOut t
    for i in [:t * h] do xs := xs.set! i (xs[i]! + attnProj[i]!)
    -- MLP（批次）
    let mut xn2 : Array Float := Array.mkEmpty (t * h)
    for p in [:t] do
      xn2 := xn2 ++ rmsNorm (xs.extract (p * h) ((p + 1) * h))
        lw.postNorm cfg.rmsNormEps
    let gate ← mm lw.gateProj (irw.map (·.gateProj)) (qw.map (·.gateProj))
      cfg.intermediateSize h xn2 t
    let up ← mm lw.upProj (irw.map (·.upProj)) (qw.map (·.upProj))
      cfg.intermediateSize h xn2 t
    let mut act : Array Float := Array.mkEmpty (t * cfg.intermediateSize)
    for i in [:t * cfg.intermediateSize] do
      act := act.push (silu gate[i]! * up[i]!)
    let down ← mm lw.downProj (irw.map (·.downProj)) (qw.map (·.downProj))
      h cfg.intermediateSize act t
    for i in [:t * h] do xs := xs.set! i (xs[i]! + down[i]!)
  -- lm_head 只算最後位置
  let xf := rmsNorm (xs.extract ((t - 1) * h) (t * h)) m.finalNorm cfg.rmsNormEps
  let logits ← mm m.embed (m.ir.map (·.embedBuf)) (m.quant.map (·.embed))
    cfg.vocabSize h xf 1
  return (logits, ⟨kCache, vCache, startPos + t⟩)

/-- 批次 prefill（純 Lean；量化模型走 int8 批次 matmul）。 -/
def prefill (m : Model) (cache : KVCache) (ids : Array Nat) :
    Array Float × KVCache :=
  prefillWith (M := Id) (fun w _ qm rows cols xs t => pure (match qm with
      | some q => matmulBatchQuant q xs t
      | none => matmulBatch w rows cols xs t))
    embedRowPure m cache ids

/-- ir 後端批次 matmul：W[rows×cols] · Xᵀ[cols×t] 走 handle matmul，
結果 [rows×t] 轉置回 [t×rows]。 -/
def matmulBatchIr (w : UInt64) (rows cols : Nat)
    (xs : Array Float) (t : Nat) : IO (Array Float) := do
  -- Xᵀ flat [cols × t]
  let mut xt : Array Float := Array.mkEmpty (cols * t)
  for c in [:cols] do
    for p in [:t] do
      xt := xt.push xs[p * cols + c]!
  let out ← IR.Mps.matmulBufFF w (f32BytesOfVec xt)
    (UInt64.ofNat rows) (UInt64.ofNat t) (UInt64.ofNat cols)
  let flat := vecOfF32Bytes out  -- [rows × t]
  let mut ys : Array Float := Array.mkEmpty (t * rows)
  for p in [:t] do
    for r in [:rows] do
      ys := ys.push flat[r * t + p]!
  return ys

/-- 批次 prefill（IO 版）：已 `toIrIO` 時投影走 ir handle matmul
（macOS MPS / Linux CPU shim，f32）；未轉 ir 時退回純 Lean 批次。 -/
def prefillIO (m : Model) (cache : KVCache) (ids : Array Nat) :
    IO (Array Float × KVCache) :=
  match m.ir with
  | some _ =>
    prefillWith (fun _ iw _ rows cols xs t =>
      match iw with
      | some w => matmulBatchIr w rows cols xs t
      | none => throw (IO.userError "prefillIO: ir weights missing"))
      embedRowIr m cache ids
  | none => pure (prefill m cache ids)

end Model

end LLM
