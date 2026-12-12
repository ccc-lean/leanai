import IRNN.Connect4
import IRNN.AlphaZeroTrain

/-! # connect4az：以 AlphaZero 方法訓練的重力四子棋 AI（IRNN 殘差 CNN 版）

用法（在儲存庫根目錄執行）：

- `lake exe irnnconnect4 train [--minutes M | --iters N] [--resume] [--games G]
     [--sims S] [--steps K] [--filters F] [--blocks B] [--out 路徑]`
- `lake exe irnnconnect4 eval 路徑 [--games G] [--sims S]`    對隨機玩家的勝率
- `lake exe irnnconnect4 play 路徑 [--sims S]`               你（X，先手）對 AI（O）
- `lake exe irnnconnect4 selftest`                           離線自我檢查 -/

open IRNN
open IR

def usage : String :=
  "用法：\n" ++
  "  irnnconnect4 train [--minutes M | --iters N] [--resume] [--games G] [--sims S] [--steps K]\n" ++
  "                     [--filters F] [--blocks B] [--out 路徑]\n" ++
  "     --minutes M  本次訓練最多跑 M 分鐘（以牆鐘時間計，到時會存檔並停止）\n" ++
  "     --iters N    改為跑 N 輪（未指定 --minutes 時的預設為 10 輪）\n" ++
  "     --resume     從 --out 指定的檔案接續上次的進度（網路、優化器、回放緩衝都會接著用）\n" ++
  "                  不加 --resume 時，若 --out 已存在會拒絕覆蓋\n" ++
  "     預設 --games 20 --sims 50 --steps 50 --filters 32 --blocks 2 --out model/weights/c4_az.bin\n" ++
  "  irnnconnect4 eval 路徑 [--games G] [--sims S]\n" ++
  "  irnnconnect4 play 路徑 [--sims S]\n" ++
  "  irnnconnect4 selftest"

def optNat (args : List String) (flag : String) (dflt : Nat) : Nat :=
  match args.dropWhile (· != flag) with
  | _ :: v :: _ => v.toNat?.getD dflt
  | _ => dflt

def optStr (args : List String) (flag : String) (dflt : String) : String :=
  match args.dropWhile (· != flag) with
  | _ :: v :: _ => v
  | _ => dflt

/-- 四子棋的網路設定：6×7 棋盤、2 個輸入通道、7 個動作。 -/
def c4Cfg (filters blocks : Nat) : AZ.NetCfg :=
  { height := Connect4.rows, width := Connect4.cols, inCh := 2,
    numActions := Connect4.cols, filters := filters, blocks := blocks, hidden := 64 }

/-- 去掉字串前後的空白。 -/
def trimLine (s : String) : String :=
  String.ofList ((((s.toList.dropWhile Char.isWhitespace).reverse).dropWhile Char.isWhitespace).reverse)

/-- 你（X）與 AI（O）對弈。 -/
partial def playLoop (cfg : AZ.NetCfg) (ls : Array Linear) (sims : Nat) (s : Connect4.State)
    (rng : UInt64) : IO Unit := do
  match Connect4.terminal s with
  | some v =>
    IO.println (Connect4.render s)
    let lastMover := 3 - s.mover
    if v == 0 then IO.println "和局"
    else if lastMover == 1 then IO.println "你贏了！"
    else IO.println "AI 獲勝"
  | none =>
    if s.mover == 1 then
      IO.println (Connect4.render s)
      IO.print "你的選擇 (0-6，q 離開): "
      let line := trimLine (← (← IO.getStdin).getLine)
      if line == "q" || line.isEmpty then return
      match line.toNat? with
      | some c =>
        if c < Connect4.cols && (Connect4.legalMoves s).contains c then
          playLoop cfg ls sims (Connect4.play s c) rng
        else
          IO.println "不合法的選擇"
          playLoop cfg ls sims s rng
      | none =>
        IO.println "請輸入 0-6 的數字"
        playLoop cfg ls sims s rng
    else
      let eval := AZ.netEval cfg ls
      let (t, r) ← AZ.search (S := Connect4.State) eval { sims := sims } s rng false
      let (a, r2) := AZ.chooseMove t r false
      IO.println s!"AI 下在第 {a} 欄"
      playLoop cfg ls sims (Connect4.play s a) r2

/-- 卷積層的梯度檢查：反向傳播的權重梯度與有限差分比較（損失為平方和）。 -/
def convGradCheck : IO Bool := do
  let B := 2
  let H := 3
  let W := 3
  let C := 2
  let F := 2
  let l ← Linear.create (9 * C) F 9
  let xs : Array Float := (Array.range (B * H * W * C)).map fun i => Float.sin (i.toFloat * 0.37)
  let lossOf (xv : Array Float) : IO Float := do
    let act : M Var := do
      let x ← inputV { shape := #[B * H * W, C], data := xv }
      let h ← conv3x3 l x B H W C
      let sq ← mulV h h
      sumV sq
    let (v, _) ← act.run #[]
    pure (v.value.data.getD 0 0.0)
  -- 解析梯度（對權重）
  let act : M Var := do
    let x ← inputV { shape := #[B * H * W, C], data := xs }
    let h ← conv3x3 l x B H W C
    let sq ← mulV h h
    sumV sq
  let (loss, tape) ← act.run #[]
  let grads ← backwardTape tape loss.id
  let gw := (paramGrads tape grads)[0]!
  -- 有限差分（對權重的前 6 個元素）
  let w0 ← l.wRef.get
  let mut ok := true
  let mut maxErr := 0.0
  for i in [0:6] do
    let eps := 1e-2
    let bump (d : Float) : Tensor := { w0 with data := w0.data.set! i (w0.data[i]! + d) }
    l.wRef.set (bump eps)
    let lp ← lossOf xs
    l.wRef.set (bump (-eps))
    let lm ← lossOf xs
    l.wRef.set w0
    let num := (lp - lm) / (2 * eps)
    let err := Float.abs (num - gw.data[i]!)
    maxErr := max maxErr err
    if err > 1e-2 * (1.0 + Float.abs num) then ok := false
  IO.println s!"  卷積梯度最大誤差 {maxErr}"
  pure ok

/-- 離線自我檢查：規則、卷積梯度、MCTS 找得到立即勝著、訓練步能降低損失。 -/
def selfTest : IO UInt32 := do
  let mut ok := true
  let report (name : String) (pass : Bool) : IO Bool := do
    IO.println s!"{if pass then "PASS" else "FAIL"}  {name}"
    pure pass
  -- 規則：開局 7 個合法著；連續四子時先手勝
  let s0 := Connect4.empty
  ok := (← report "開局有 7 個合法著" ((Connect4.legalMoves s0).size == 7)) && ok
  let seq := [0, 1, 0, 1, 0, 1, 0]   -- X 直立連成四子
  let sWin := seq.foldl Connect4.play Connect4.empty
  ok := (← report "直立四子判定勝負" (Connect4.terminal sWin == some (-1.0))) && ok
  -- 對稱：鏡射兩次回到原特徵
  let x := Connect4.encode sWin
  ok := (← report "鏡射為對合（兩次回到原樣）" (Connect4.mirrorFeatures (Connect4.mirrorFeatures x) == x)) && ok
  -- 卷積：梯度與有限差分一致
  let gc ← convGradCheck
  ok := (← report "卷積層梯度與有限差分一致" gc) && ok
  -- MCTS：X 在欄 0 已有三子，應找到第 0 欄的立即勝著（均勻先驗、價值 0）
  let s3 := [0, 1, 0, 1, 0, 2].foldl Connect4.play Connect4.empty
  let uniform : AZ.Evaluator := fun _ => pure (Array.replicate Connect4.cols 1.0, 0.0)
  let (t, _) ← AZ.search (S := Connect4.State) uniform { sims := 300 } s3 5 false
  let (a, _) := AZ.chooseMove t 5 false
  ok := (← report s!"MCTS 找到立即勝著（選第 {a} 欄，應為 0）" (a == 0)) && ok
  -- 訓練：固定 batch 上，損失應下降（小型 CNN）
  let cfg := c4Cfg 8 1
  let ls ← AZ.newNet cfg
  let opt ← Adam.create 0.01
  let mut buf : Array AZ.Sample := #[]
  for i in [0:16] do
    buf := buf.push { x := (Array.range cfg.inputSize).map (fun j => if (i + j) % 3 == 0 then 1.0 else 0.0),
                      pi := (Array.range cfg.numActions).map (fun j => if j == i % cfg.numActions then 1.0 else 0.0),
                      z := if i % 2 == 0 then 1.0 else -1.0 }
  let (xb, pb, zb) := AZ.makeBatch buf (Array.range 16) cfg.inputSize cfg.numActions
  let l0 ← AZ.trainStep cfg ls opt 1.0 xb pb zb
  let mut lN := l0
  for _ in [0:30] do
    lN ← AZ.trainStep cfg ls opt 1.0 xb pb zb
  ok := (← report s!"訓練步降低損失（{l0} → {lN}）" (lN < l0)) && ok
  IO.println (if ok then "全部通過" else "有測試失敗")
  pure (if ok then 0 else 1)

def main (args : List String) : IO UInt32 := do
  match args with
  | ["selftest"] => selfTest
  | "train" :: rest => do
    let out := optStr rest "--out" "model/weights/c4_az.bin"
    let minutes := optNat rest "--minutes" 0
    let tcfg : AZ.TrainCfg :=
      { iters := optNat rest "--iters" 10
        gamesPerIter := optNat rest "--games" 20
        search := { sims := optNat rest "--sims" 50 }
        stepsPerIter := optNat rest "--steps" 50
        budgetMs := minutes * 60000 }
    let outExists ← System.FilePath.pathExists out
    let pair : AZ.NetCfg × Option (Array Linear × AZ.TrainState) ←
      if rest.contains "--resume" then do
        unless outExists do throw (IO.userError s!"找不到 {out}，無法接續")
        let (cfg, ls, st?) ← AZ.loadCkpt out
        match st? with
        | some st => pure (cfg, some (ls, st))
        | none => throw (IO.userError s!"{out} 是 IRNAZ002（沒有訓練狀態），無法接續")
      else do
        if outExists then
          throw (IO.userError s!"{out} 已存在；要接續請加 --resume，或用 --out 指定新檔")
        pure (c4Cfg (optNat rest "--filters" 32) (optNat rest "--blocks" 2), none)
    let (ncfg, init) := pair
    if minutes > 0 then IO.println s!"時間預算：本次 {minutes} 分鐘"
    let _ ← AZ.train (S := Connect4.State) ncfg tcfg out init (fun msg => IO.println msg)
    IO.println s!"已儲存 {out}"
    pure 0
  | "bench" :: rest => do
    if rest.contains "--cpu" then IRNN.setGpuThreshold 1000000000
    let cfg := c4Cfg (optNat rest "--filters" 32) (optNat rest "--blocks" 2)
    let ls ← AZ.newNet cfg
    let x := Connect4.encode Connect4.empty
    let t00 ← IO.monoMsNow
    let idxs := IRNN.im2colIdx3 40 6 7 64
    let t01 ← IO.monoMsNow
    IO.println s!"im2col 索引（B=40, C=64）{t01 - t00} ms，長度 {idxs.size}"
    let xs := Array.replicate 40 x
    let t0 ← IO.monoMsNow
    let _ ← AZ.netEvalBatch cfg ls xs
    let t1 ← IO.monoMsNow
    IO.println s!"批次 40 推論 {t1 - t0} ms"
    let t0b ← IO.monoMsNow
    let _ ← AZ.netEvalBatch cfg ls #[x]
    let t1b ← IO.monoMsNow
    IO.println s!"批次 1 推論 {t1b - t0b} ms"
    let opt ← Adam.create 0.001
    let B := 64
    let xb : Tensor := { shape := #[B, cfg.inputSize], data := Array.replicate (B * cfg.inputSize) 0.5 }
    let pb : Tensor := { shape := #[B, cfg.numActions], data := Array.replicate (B * cfg.numActions) (1.0 / 7.0) }
    let zb : Tensor := { shape := #[B, 1], data := Array.replicate B 0.0 }
    let t2 ← IO.monoMsNow
    let _ ← AZ.trainStep cfg ls opt 1.0 xb pb zb
    let t3 ← IO.monoMsNow
    IO.println s!"訓練步（批次 64）{t3 - t2} ms"
    pure 0
  | "eval" :: ckpt :: rest => do
    let (cfg, ls) ← AZ.loadNet ckpt
    let (w, d, l, _) ← AZ.vsRandom (S := Connect4.State) (AZ.netEvalBatch cfg ls)
      { sims := optNat rest "--sims" 50 } (optNat rest "--games" 20) 7
    IO.println s!"對隨機玩家：{w} 勝 {d} 和 {l} 負"
    pure 0
  | "play" :: ckpt :: rest => do
    let (cfg, ls) ← AZ.loadNet ckpt
    IO.println "你先手（X）。"
    playLoop cfg ls (optNat rest "--sims" 200) Connect4.empty 11
    pure 0
  | _ => do
    IO.println usage
    pure 1
