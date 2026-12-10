import IRNN.AlphaZero
import IRNN.Checkpoint

/-! # AlphaZero 訓練迴圈與模型存取

每一輪：自我對弈 `gamesPerIter` 盤（目前網路 + MCTS）→ 放入經驗回放緩衝 →
從緩衝隨機抽 minibatch 更新 `stepsPerIter` 步 → 把參數存成二進位檔。

存檔格式（小端整數，float 以 IEEE 754 bits 精確保存）：
magic `IRNAZ001`、張量數、每個張量的 rank、各維度、元素數、元素（f64 bits）。 -/

namespace IRNN.AZ
open IR

structure TrainCfg where
  iters : Nat := 10
  gamesPerIter : Nat := 20
  search : SearchCfg := { sims := 50 }
  tempMoves : Nat := 8
  batch : Nat := 64
  stepsPerIter : Nat := 50
  bufferMax : Nat := 4000
  lr : Float := 0.001
  valW : Float := 1.0
  seed : UInt64 := 1

/-- 以 PCG-free 的 SplitMix 狀態抽 `batch` 個 `[0, n)` 的索引（有放回）。 -/
def drawIdx (n batch : Nat) (rng0 : UInt64) : Array Nat × UInt64 := Id.run do
  let mut r := rng0
  let mut out : Array Nat := #[]
  for _ in [0:batch] do
    let (i, r') := nextBounded r n
    r := r'
    out := out.push i
  return (out, r)

private def magic : ByteArray := "IRNAZ001".toUTF8

private def putTensor (b : ByteArray) (t : Tensor) : ByteArray := Id.run do
  let mut b := putU64 b (UInt64.ofNat t.shape.size)
  for d in t.shape do
    b := putU64 b (UInt64.ofNat d)
  b := putU64 b (UInt64.ofNat t.data.size)
  for x in t.data do
    b := putU64 b x.toBits
  return b

/-- 讀取一個張量，回傳 (張量, 新偏移量)。 -/
private def getTensor (b : ByteArray) (off : Nat) : Except String (Tensor × Nat) := do
  let some rank := getU64 b off | throw "AZ 檔案：rank 讀取失敗"
  let mut o := off + 8
  let mut shape : Array Nat := #[]
  for _ in [0:rank.toNat] do
    let some d := getU64 b o | throw "AZ 檔案：維度讀取失敗"
    shape := shape.push d.toNat
    o := o + 8
  let some n := getU64 b o | throw "AZ 檔案：元素數讀取失敗"
  o := o + 8
  let mut data : Array Float := #[]
  for _ in [0:n.toNat] do
    let some v := getU64 b o | throw "AZ 檔案：元素讀取失敗"
    data := data.push (Float.ofBits v)
    o := o + 8
  return ({ shape := shape, data := data }, o)

/-- 存網路（各層的 W、b 依序）。 -/
def saveNet (path : System.FilePath) (ls : Array Linear) : IO Unit := do
  let mut ts : Array Tensor := #[]
  for l in ls do
    ts := ts.push (← l.wRef.get)
    ts := ts.push (← l.bRef.get)
  let mut b := magic
  b := putU64 b (UInt64.ofNat ts.size)
  for t in ts do
    b := putTensor b t
  IO.FS.writeBinFile path b

/-- 讀回 `saveNet` 存的網路。 -/
def loadNet (path : System.FilePath) : IO (Array Linear) := do
  let bytes ← IO.FS.readBinFile path
  unless bytes.extract 0 8 == magic do
    throw (IO.userError s!"AZ 檔案格式錯誤：{path}")
  let some cnt := getU64 bytes 8 | throw (IO.userError "AZ 檔案：張量數讀取失敗")
  let mut off := 16
  let mut ts : Array Tensor := #[]
  for _ in [0:cnt.toNat] do
    let (t, o) ← liftEO (getTensor bytes off)
    ts := ts.push t
    off := o
  let mut ls : Array Linear := #[]
  for i in [0:ts.size / 2] do
    ls := ls.push (← Linear.ofTensors ts[2 * i]! ts[2 * i + 1]!)
  pure ls

/-- 訓練。`log` 用來輸出每輪的進度；每輪結束都會覆寫 `savePath`。回傳最終網路。 -/
def train {S : Type} [Game S] (ncfg : NetCfg) (tcfg : TrainCfg) (savePath : System.FilePath)
    (log : String → IO Unit) : IO (Array Linear) := do
  let D := Game.inputSize (S := S)
  let A := Game.numActions (S := S)
  let ls ← newNet ncfg
  let opt ← Adam.create tcfg.lr
  let mut rng := tcfg.seed
  let mut buf : Array Sample := #[]
  for it in [1:tcfg.iters + 1] do
    let t0 ← IO.monoMsNow
    let eval := netEval ls D
    let mut added := 0
    for _ in [0:tcfg.gamesPerIter] do
      let (samples, r) ← selfPlayGame (S := S) eval tcfg.search tcfg.tempMoves rng
      rng := r
      added := added + samples.size
      buf := buf ++ samples
      if buf.size > tcfg.bufferMax then
        buf := buf.extract (buf.size - tcfg.bufferMax) buf.size
    let t1 ← IO.monoMsNow
    let mut lossSum := 0.0
    for _ in [0:tcfg.stepsPerIter] do
      let (idxs, r) := drawIdx buf.size tcfg.batch rng
      rng := r
      let (xb, pb, zb) := makeBatch buf idxs D A
      let loss ← trainStep ls opt tcfg.valW xb pb zb
      lossSum := lossSum + loss
    let t2 ← IO.monoMsNow
    let avg := lossSum / tcfg.stepsPerIter.toFloat
    log s!"[輪 {it}] 自我對弈 {tcfg.gamesPerIter} 盤（新增 {added} 筆，緩衝 {buf.size}，{(t1 - t0) / 1000}s）| 訓練 loss {avg}（{(t2 - t1) / 1000}s）"
    saveNet savePath ls
  pure ls

end IRNN.AZ
