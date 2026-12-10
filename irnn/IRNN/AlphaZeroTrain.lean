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

private def magic : ByteArray := "IRNAZ002".toUTF8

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

/-- 存網路：設定（H、W、通道、動作數、濾波器、塊數、隱藏層）與各層的 W、b 依序。 -/
def saveNet (path : System.FilePath) (c : NetCfg) (ls : Array Linear) : IO Unit := do
  let mut ts : Array Tensor := #[]
  for l in ls do
    ts := ts.push (← l.wRef.get)
    ts := ts.push (← l.bRef.get)
  let mut b := magic
  for v in [c.height, c.width, c.inCh, c.numActions, c.filters, c.blocks, c.hidden] do
    b := putU64 b (UInt64.ofNat v)
  b := putU64 b (UInt64.ofNat ts.size)
  for t in ts do
    b := putTensor b t
  IO.FS.writeBinFile path b

/-- 讀回 `saveNet` 存的網路與設定。 -/
def loadNet (path : System.FilePath) : IO (NetCfg × Array Linear) := do
  let bytes ← IO.FS.readBinFile path
  unless bytes.extract 0 8 == magic do
    throw (IO.userError s!"AZ 檔案格式錯誤（需要 IRNAZ002）：{path}")
  let field (off : Nat) : IO Nat := do
    let some v := getU64 bytes off | throw (IO.userError "AZ 檔案：標頭讀取失敗")
    pure v.toNat
  let h ← field 8
  let w ← field 16
  let ic ← field 24
  let na ← field 32
  let f ← field 40
  let bl ← field 48
  let hid ← field 56
  let cfg : NetCfg := { height := h, width := w, inCh := ic, numActions := na,
                        filters := f, blocks := bl, hidden := hid }
  let some cnt := getU64 bytes 64 | throw (IO.userError "AZ 檔案：張量數讀取失敗")
  let mut off := 72
  let mut ts : Array Tensor := #[]
  for _ in [0:cnt.toNat] do
    let (t, o) ← liftEO (getTensor bytes off)
    ts := ts.push t
    off := o
  let mut ls : Array Linear := #[]
  for i in [0:ts.size / 2] do
    ls := ls.push (← Linear.ofTensors ts[2 * i]! ts[2 * i + 1]!)
  pure (cfg, ls)

/-- 訓練。`log` 用來輸出每輪的進度；每輪結束都會覆寫 `savePath`。回傳最終網路。 -/
def train {S : Type} [Game S] [Inhabited S] (ncfg : NetCfg) (tcfg : TrainCfg) (savePath : System.FilePath)
    (log : String → IO Unit) : IO (Array Linear) := do
  let D := ncfg.inputSize
  let A := ncfg.numActions
  let ls ← newNet ncfg
  let opt ← Adam.create tcfg.lr
  let mut rng := tcfg.seed
  let mut buf : Array Sample := #[]
  for it in [1:tcfg.iters + 1] do
    let t0 ← IO.monoMsNow
        let mut added := 0
    let onMove (step active : Nat) : IO Unit := do
      IO.println s!"  [輪 {it}] 第 {step + 1} 手，進行中 {active} 盤"
      (← IO.getStdout).flush
    let (samples, r) ← selfPlay (S := S) (netEvalBatch ncfg ls) tcfg.search tcfg.tempMoves
      tcfg.gamesPerIter rng onMove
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
      let loss ← trainStep ncfg ls opt tcfg.valW xb pb zb
      lossSum := lossSum + loss
    let t2 ← IO.monoMsNow
    let avg := lossSum / tcfg.stepsPerIter.toFloat
    (← IO.getStdout).flush
    log s!"[輪 {it}] 自我對弈 {tcfg.gamesPerIter} 盤（新增 {added} 筆，緩衝 {buf.size}，{(t1 - t0) / 1000}s）| 訓練 loss {avg}（{(t2 - t1) / 1000}s）"
    saveNet savePath ncfg ls
  pure ls

end IRNN.AZ
