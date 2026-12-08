import IRNN.Optim
import IRNN.Func

/-! # IRNN MNIST：MLP 與 CNN 訓練（對應 `NN.MNIST`）

模型以「參數形狀列表 + 前向圖函式」描述；前向的 matmul 走 MPS GPU 加速。
CNN 的卷積以 im2col + gather 實現。 -/

namespace IRNN
open IR

/-- 模型：參數形狀列表，以及以參數 Var 列表與輸入 Var 建立前向圖的函式。 -/
structure Model where
  name : String
  shapes : List (Array Nat)
  forward : List Var → Var → M Var

/-! ## MLP：784 → H → 10 -/

def mlpModel (h : Nat) : Model :=
  { name := s!"MLP(隱藏層 {h})",
    shapes := [#[784, h], #[h], #[h, 10], #[10]],
    forward := fun vs x =>
      match vs with
      | [w1, b1, w2, b2] => do
        let a ← matmulV x w1
        let a1 ← addV a b1
        let r ← reluV a1
        let o ← matmulV r w2
        addV o b2
      | _ => throw (IO.userError "mlp: 參數數量不符") }

/-! ## CNN：卷積(3×3, f 個濾波器) → ReLU → 平均池化(2×2) → 線性層 -/

/-- 28×28 輸入、3×3 valid 卷積後為 26×26；im2col 索引，產生形狀 [b·676, 9]。 -/
def im2colIdx (b : Nat) : Array Nat :=
  (Array.range (b * 676 * 9)).map fun k =>
    let q := k / 9
    let kk := k % 9
    let n := q / 676
    let r := q % 676
    n * 784 + (r / 26 + kk / 3) * 28 + (r % 26 + kk % 3)

/-- 2×2 池化索引（步幅 2，26×26 → 13×13），產生形狀 [b·169·4, f]。 -/
def poolIdx (b f : Nat) : Array Nat :=
  (Array.range (b * 169 * 4 * f)).map fun k =>
    let fi := k % f
    let t := k / f
    let m := t % 4
    let q := t / 4
    let n := q / 169
    let pix := q % 169
    let ph := pix / 13
    let pw := pix % 13
    let p := n * 676 + (2 * ph + m / 2) * 26 + (2 * pw + m % 2)
    p * f + fi

def cnnModel (f : Nat) : Model :=
  { name := s!"CNN(濾波器 {f})",
    shapes := [#[9, f], #[f], #[169 * f, 10], #[10]],
    forward := fun vs x =>
      match vs with
      | [wc, bc, wf, bf] => do
        let b := x.value.shape[0]!
        let patches ← gatherV x (im2colIdx b) #[b * 676, 9]
        let c ← matmulV patches wc
        let c1 ← addV c bc
        let r ← reluV c1
        let pooled ← gatherV r (poolIdx b f) #[b * 169 * 4, f]
        let p3 ← reshapeV pooled #[b * 169, 4, f]
        let ps ← sumAxisV p3 1
        let p4 ← scaleV ps 0.25
        let flat ← reshapeV p4 #[b, 169 * f]
        let o ← matmulV flat wf
        addV o bf
      | _ => throw (IO.userError "cnn: 參數數量不符") }

/-! ## 參數初始化 -/

/-- 矩陣以 1/√fan_in 為界均勻初始化（xorshift 可重現），偏置為零。 -/
def initModel (m : Model) (seed : Nat) : List Tensor := Id.run do
  let mut r := UInt64.ofNat seed ||| 1
  let mut out : Array Tensor := #[]
  for shp in m.shapes do
    if shp.size == 1 then
      let z : Tensor := Tensor.zeros shp
      out := out.push z
    else
      let bound := 1.0 / Float.sqrt shp[0]!.toFloat
      let (w, r') := uniform shp (-bound) bound r
      r := r'
      out := out.push w
  return out.toList

/-! ## 資料 -/

/-- 已載入的 MNIST：圖片為原始 bytes（每張 784 個），標籤為原始 bytes。 -/
structure MnistData where
  images : ByteArray
  labels : ByteArray
  count : Nat

def readU32 (b : ByteArray) (off : Nat) : Nat :=
  (b[off]!).toNat * 16777216 + (b[off + 1]!).toNat * 65536
    + (b[off + 2]!).toNat * 256 + (b[off + 3]!).toNat

/-- 讀取 IDX 格式的圖片與標籤檔（未壓縮）。 -/
def loadMnist (imgPath lblPath : String) : IO MnistData := do
  let ib ← IO.FS.readBinFile imgPath
  let lb ← IO.FS.readBinFile lblPath
  pure { images := ib.extract 16 ib.size, labels := lb.extract 8 lb.size,
         count := readU32 ib 4 }

/-- 依樣本索引建立批次：x 為 [B, 784]（0~1），y 為 one-hot [B, 10]。 -/
def makeBatch (d : MnistData) (idxs : Array Nat) : Tensor × Tensor :=
  let xs := (Array.range (idxs.size * 784)).map fun k =>
    let i := idxs[k / 784]!
    (d.images[i * 784 + k % 784]!).toNat.toFloat / 255.0
  let ys := (Array.range (idxs.size * 10)).map fun k =>
    let i := idxs[k / 10]!
    if (d.labels[i]!).toNat == k % 10 then 1.0 else 0.0
  ({ shape := #[idxs.size, 784], data := xs }, { shape := #[idxs.size, 10], data := ys })

/-! ## 訓練與評估 -/

def mnistLoss (m : Model) (params : List Tensor) (xb yb : Tensor) : M Var := do
  let vs ← params.mapM paramV
  let x ← inputV xb
  let y ← inputV yb
  let logits ← m.forward vs x
  crossEntropyLoss logits y

/-- 單一批次的訓練步：建圖 → 反向傳播 → Adam 更新。 -/
def trainBatch (m : Model) (acfg : AdamCfg) (t : Nat)
    (params : List Tensor) (st : List (Tensor × Tensor))
    (xb yb : Tensor) :
    IO (Except String (List Tensor × List (Tensor × Tensor) × Float)) := do
  match ← runTape (mnistLoss m params xb yb) with
  | .error e => return .error e
  | .ok (loss, tape) =>
    let grads ← backwardTape tape loss.id
    let (ps', st') ← liftEO
      (adamStep acfg.lr acfg.beta1 acfg.beta2 acfg.eps t params (paramGrads tape grads).toList st)
    return .ok (ps', st', loss.value.data.getD 0 0)

/-- 推論：回傳 logits [B, 10]。 -/
def forwardValue (m : Model) (params : List Tensor) (xb : Tensor) :
    IO (Except String Tensor) := do
  match ← runTape (do
    let vs ← params.mapM paramV
    let x ← inputV xb
    m.forward vs x) with
  | .error e => return .error e
  | .ok (v, _) => return .ok v.value

/-- 第 `row` 列中最大值的類別。 -/
def argmaxRow (data : Array Float) (row classes : Nat) : Nat := Id.run do
  let mut best := 0
  let mut bv := data.getD (row * classes) (-1.0e30)
  for c in [1:classes] do
    let v := data.getD (row * classes + c) 0
    if v > bv then
      bv := v
      best := c
  return best

/-- 測試集前 `n` 筆的準確率（分批計算以節省記憶體）。 -/
def accuracy (m : Model) (params : List Tensor) (d : MnistData) (n : Nat) :
    IO (Except String Float) := do
  let chunk := 100
  let mut correct := 0
  let mut total := 0
  for c in [0:(n + chunk - 1) / chunk] do
    let start := c * chunk
    let stop := min n (start + chunk)
    if stop > start then
      let idxs := (Array.range (stop - start)).map fun j => start + j
      let (xb, _) := makeBatch d idxs
      match ← forwardValue m params xb with
      | .error e => return .error e
      | .ok logits =>
        for r in [0:idxs.size] do
          let label := (d.labels[idxs[r]!]!).toNat
          if argmaxRow logits.data r 10 == label then
            correct := correct + 1
          total := total + 1
  return .ok (correct.toFloat / total.toFloat)

end IRNN
