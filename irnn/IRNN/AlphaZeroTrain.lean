import IRNN.AlphaZero
import IRNN.Checkpoint

/-! # AlphaZero 訓練迴圈、時間預算與存檔（可接續訓練）

每一輪：自我對弈 `gamesPerIter` 盤（目前網路 + MCTS）→ 放入經驗回放緩衝 →
從緩衝隨機抽 minibatch 更新 `stepsPerIter` 步 → 存檔。

- 時間預算：`budgetMs > 0` 時以牆鐘時間為準，自我對弈與訓練的每一手／每一步都會檢查，
  時間到就停（未完成的對局丟棄）並存檔，因此不會明顯超時。
- 接續訓練：存檔（IRNAZ003）包含網路參數、Adam 狀態、亂數狀態、經驗回放緩衝與已完成的輪數，
  `resume` 時從中斷處繼續。只讀網路的 `loadNet` 仍可讀取兩種格式。

存檔格式（小端整數，float 以 IEEE 754 bits 精確保存）：
- IRNAZ002：設定標頭（H、W、通道、動作數、濾波器、塊數、隱藏層）＋張量（各層 W、b）。
- IRNAZ003：IRNAZ002 的內容 ＋ 訓練狀態（輪數、亂數、Adam 步數與動量、回放緩衝）。 -/

namespace IRNN.AZ
open IR

structure TrainCfg where
  /-- 輪數上限（`budgetMs = 0` 時使用）。 -/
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
  /-- 本次執行的時間預算（毫秒，不含先前執行的時間）；0 表示改以 `iters` 為準。 -/
  budgetMs : Nat := 0

/-- 接續訓練所需的狀態。 -/
structure TrainState where
  /-- 已完成的輪數。 -/
  rounds : Nat
  rng : UInt64
  adamT : Nat
  adamM : Array Tensor
  adamV : Array Tensor
  buf : Array Sample
  /-- 累計訓練時間（毫秒，所有執行加總）。 -/
  totalMs : Nat

/-- 以 SplitMix 狀態抽 `batch` 個 `[0, n)` 的索引（有放回）。 -/
def drawIdx (n batch : Nat) (rng0 : UInt64) : Array Nat × UInt64 := Id.run do
  let mut r := rng0
  let mut out : Array Nat := #[]
  for _ in [0:batch] do
    let (i, r') := nextBounded r n
    r := r'
    out := out.push i
  return (out, r)

private def magic2 : ByteArray := "IRNAZ002".toUTF8
private def magic3 : ByteArray := "IRNAZ003".toUTF8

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

/-- 讀取一組張量（先寫數量，再依序寫入）。 -/
private def getTensors (b : ByteArray) (off : Nat) : Except String (Array Tensor × Nat) := do
  let some cnt := getU64 b off | throw "AZ 檔案：張量數讀取失敗"
  let mut o := off + 8
  let mut out : Array Tensor := #[]
  for _ in [0:cnt.toNat] do
    let (t, o') ← getTensor b o
    out := out.push t
    o := o'
  return (out, o)

private def putTensors (b : ByteArray) (ts : Array Tensor) : ByteArray := Id.run do
  let mut b := putU64 b (UInt64.ofNat ts.size)
  for t in ts do
    b := putTensor b t
  return b

/-- 把回放緩衝打包成三個張量：X [n, D]、π [n, A]、z [n, 1]。 -/
private def packBuf (buf : Array Sample) (D A : Nat) : Array Tensor :=
  let n := buf.size
  #[{ shape := #[n, D], data := buf.foldl (fun acc s => acc ++ s.x) #[] },
    { shape := #[n, A], data := buf.foldl (fun acc s => acc ++ s.pi) #[] },
    { shape := #[n, 1], data := buf.map (·.z) }]

private def unpackBuf (ts : Array Tensor) : Except String (Array Sample) := do
  let some xs := ts[0]? | throw "AZ 檔案：缺少緩衝 X"
  let some ps := ts[1]? | throw "AZ 檔案：缺少緩衝 π"
  let some zs := ts[2]? | throw "AZ 檔案：缺少緩衝 z"
  let n := zs.data.size
  let D := if n == 0 then 0 else xs.data.size / n
  let A := if n == 0 then 0 else ps.data.size / n
  return (Array.range n).map fun i =>
    { x := xs.data.extract (i * D) ((i + 1) * D),
      pi := ps.data.extract (i * A) ((i + 1) * A),
      z := zs.data[i]! }

/-- 存檔：網路設定、各層 W、b；若有 `st` 則另存訓練狀態（IRNAZ003）。 -/
def saveCkpt (path : System.FilePath) (c : NetCfg) (ls : Array Linear) (st : Option TrainState) :
    IO Unit := do
  let mut ts : Array Tensor := #[]
  for l in ls do
    ts := ts.push (← l.wRef.get)
    ts := ts.push (← l.bRef.get)
  let mut b := if st.isSome then magic3 else magic2
  for v in [c.height, c.width, c.inCh, c.numActions, c.filters, c.blocks, c.hidden] do
    b := putU64 b (UInt64.ofNat v)
  b := putTensors b ts
  if let some s := st then
    b := putU64 b (UInt64.ofNat s.rounds)
    b := putU64 b s.rng
    b := putU64 b (UInt64.ofNat s.adamT)
    b := putU64 b (UInt64.ofNat s.totalMs)
    b := putTensors b s.adamM
    b := putTensors b s.adamV
    b := putTensors b (packBuf s.buf c.inputSize c.numActions)
  -- 寫到暫存檔再改名，避免寫到一半被中斷而毀損舊檔
  let tmp := path.toString ++ ".tmp"
  IO.FS.writeBinFile tmp b
  IO.FS.rename tmp path

/-- 讀取存檔：回傳 (設定, 網路層, 訓練狀態（若有））。兩種格式皆可讀。 -/
def loadCkpt (path : System.FilePath) : IO (NetCfg × Array Linear × Option TrainState) := do
  let bytes ← IO.FS.readBinFile path
  let isV3 := bytes.extract 0 8 == magic3
  unless isV3 || bytes.extract 0 8 == magic2 do
    throw (IO.userError s!"AZ 檔案格式錯誤（需要 IRNAZ002／IRNAZ003）：{path}")
  let field (off : Nat) : IO Nat := do
    let some v := getU64 bytes off | throw (IO.userError "AZ 檔案：標頭讀取失敗")
    pure v.toNat
  let cfg : NetCfg := { height := ← field 8, width := ← field 16, inCh := ← field 24,
                        numActions := ← field 32, filters := ← field 40,
                        blocks := ← field 48, hidden := ← field 56 }
  let (ts, off) ← liftEO (getTensors bytes 64)
  let mut ls : Array Linear := #[]
  for i in [0:ts.size / 2] do
    ls := ls.push (← Linear.ofTensors ts[2 * i]! ts[2 * i + 1]!)
  if !isV3 then
    return (cfg, ls, none)
  let rounds ← field off
  let rng ← field (off + 8)
  let adamT ← field (off + 16)
  let totalMs ← field (off + 24)
  let (adamM, o1) ← liftEO (getTensors bytes (off + 32))
  let (adamV, o2) ← liftEO (getTensors bytes o1)
  let (bufTs, _) ← liftEO (getTensors bytes o2)
  let buf ← liftEO (unpackBuf bufTs)
  let st : TrainState := { rounds := rounds, rng := rng.toUInt64, adamT := adamT,
                           adamM := adamM, adamV := adamV, buf := buf, totalMs := totalMs }
  pure (cfg, ls, some st)

/-- 只讀網路（`eval`、`play` 用）。 -/
def loadNet (path : System.FilePath) : IO (NetCfg × Array Linear) := do
  let (cfg, ls, _) ← loadCkpt path
  pure (cfg, ls)

/-- 訓練。`init` 為 `some (網路層, 訓練狀態)` 時從該處接續；每輪結束與時間到時都會存到 `savePath`。
    回傳最終網路。`log` 用來輸出進度。

    停止條件：`budgetMs > 0` 時以「本次執行」經過的時間為準；否則以累計輪數 `iters` 為準。
    每輪 = 自我對弈 + 訓練步。時間到時自我對弈提早結束（未完成的對局不產生樣本），
    但仍會完成該輪的訓練並計入輪數。 -/
def train {S : Type} [Game S] [Inhabited S] (ncfg : NetCfg) (tcfg : TrainCfg)
    (savePath : System.FilePath) (init : Option (Array Linear × TrainState))
    (log : String → IO Unit) : IO (Array Linear) := do
  let D := ncfg.inputSize
  let A := ncfg.numActions
  let mut ls : Array Linear ← match init with
    | some (l, _) => pure l
    | none => newNet ncfg
  let opt ← Adam.create tcfg.lr
  let mut rng := tcfg.seed
  let mut buf : Array Sample := #[]
  let mut rounds := 0
  let baseMs : Nat := match init with
    | some (_, st) => st.totalMs
    | none => 0
  if let some (_, st) := init then
    opt.tRef.set st.adamT
    opt.mRef.set st.adamM
    opt.vRef.set st.adamV
    rng := st.rng
    buf := st.buf
    rounds := st.rounds
  let startMs ← IO.monoMsNow
  -- 本次執行經過的毫秒（不含先前執行的時間）
  let runMs : IO Nat := do pure ((← IO.monoMsNow) - startMs)
  -- 以參數 `r`（目前已完成的輪數）判斷是否該停止
  let timeUp (r : Nat) : IO Bool := do
    if tcfg.budgetMs > 0 then pure ((← runMs) ≥ tcfg.budgetMs)
    else pure (r ≥ tcfg.iters)
  let mut stopping := false
  while !stopping do
    if ← timeUp rounds then break
    let it := rounds + 1
    let t0 ← IO.monoMsNow
    let onMove (step active : Nat) : IO Unit := do
      IO.println s!"  [輪 {it}] 第 {step + 1} 手，進行中 {active} 盤"
      (← IO.getStdout).flush
    let (samples, r) ← selfPlay (S := S) (netEvalBatch ncfg ls) tcfg.search tcfg.tempMoves
      tcfg.gamesPerIter rng onMove (timeUp rounds)
    rng := r
    buf := buf ++ samples
    if buf.size > tcfg.bufferMax then
      buf := buf.extract (buf.size - tcfg.bufferMax) buf.size
    let t1 ← IO.monoMsNow
    let mut lossSum := 0.0
    let mut steps := 0
    -- 即使自我對弈因時間到而提早結束，仍完成本輪的訓練步並計入輪數，
    -- 因此每次執行至少會推進一輪（訓練步的時間很短，超出預算的部分有限）
    for _ in [0:tcfg.stepsPerIter] do
      let (idxs, r') := drawIdx buf.size tcfg.batch rng
      rng := r'
      let (xb, pb, zb) := makeBatch buf idxs D A
      let loss ← trainStep ncfg ls opt tcfg.valW xb pb zb
      lossSum := lossSum + loss
      steps := steps + 1
    let t2 ← IO.monoMsNow
    rounds := rounds + 1
    let total := baseMs + (← runMs)
    let avg := if steps == 0 then 0.0 else lossSum / steps.toFloat
    (← IO.getStdout).flush
    log s!"[輪 {it}] 自我對弈 {samples.size} 筆新資料（緩衝 {buf.size}，{(t1 - t0) / 1000}s）| 訓練 {steps} 步，loss {avg}（{(t2 - t1) / 1000}s）| 累計 {total / 60000} 分"
    let st : TrainState := { rounds := rounds, rng := rng, adamT := ← opt.tRef.get,
                             adamM := ← opt.mRef.get, adamV := ← opt.vRef.get,
                             buf := buf, totalMs := total }
    saveCkpt savePath ncfg ls (some st)
    if ← timeUp rounds then stopping := true
  pure ls

end IRNN.AZ
