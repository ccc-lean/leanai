import IRNN.Connect4
import IRNN.AlphaZeroTrain

/-! # connect4az：以 AlphaZero 方法訓練的重力四子棋 AI（IRNN 版）

用法（在儲存庫根目錄執行）：

- `lake exe irnnconnect4 train [--iters N] [--games G] [--sims S] [--steps K] [--hidden H] [--out 路徑]`
- `lake exe irnnconnect4 eval 路徑 [--games G] [--sims S]`    對隨機玩家的勝率
- `lake exe irnnconnect4 play 路徑 [--sims S]`               你（X，先手）對 AI（O） -/

open IRNN

def usage : String :=
  "用法：\n" ++
  "  irnnconnect4 train [--iters N] [--games G] [--sims S] [--steps K] [--hidden H] [--out 路徑]\n" ++
  "  irnnconnect4 eval 路徑 [--games G] [--sims S]\n" ++
  "  irnnconnect4 play 路徑 [--sims S]"

def optNat (args : List String) (flag : String) (dflt : Nat) : Nat :=
  match args.dropWhile (· != flag) with
  | _ :: v :: _ => v.toNat?.getD dflt
  | _ => dflt

def optStr (args : List String) (flag : String) (dflt : String) : String :=
  match args.dropWhile (· != flag) with
  | _ :: v :: _ => v
  | _ => dflt

def inputSize : Nat := Connect4.cellCount * 2
def numCols : Nat := Connect4.cols

/-- 去掉字串前後的空白。 -/
def trimLine (s : String) : String :=
  String.ofList ((((s.toList.dropWhile Char.isWhitespace).reverse).dropWhile Char.isWhitespace).reverse)

/-- 你（X）與 AI（O）對弈。 -/
partial def playLoop (ls : Array Linear) (sims : Nat) (s : Connect4.State) (rng : UInt64) :
    IO Unit := do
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
        if c < numCols && (Connect4.legalMoves s).contains c then
          playLoop ls sims (Connect4.play s c) rng
        else
          IO.println "不合法的選擇"
          playLoop ls sims s rng
      | none =>
        IO.println "請輸入 0-6 的數字"
        playLoop ls sims s rng
    else
      let eval := AZ.netEval ls inputSize
      let (t, r) ← AZ.search (S := Connect4.State) eval { sims := sims } s rng false
      let (a, r2) := AZ.chooseMove t r false
      IO.println s!"AI 下在第 {a} 欄"
      playLoop ls sims (Connect4.play s a) r2

/-- 離線自我檢查：規則、MCTS 找得到立即勝著、訓練步能降低損失。 -/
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
  -- MCTS：X 在欄 0 已有三子，應找到第 0 欄的立即勝著（均勻先驗、價值 0）
  let s3 := [0, 1, 0, 1, 0, 2].foldl Connect4.play Connect4.empty
  let uniform : AZ.Evaluator := fun _ => pure (Array.replicate Connect4.cols 1.0, 0.0)
  let (t, _) ← AZ.search (S := Connect4.State) uniform { sims := 300 } s3 5 false
  let (a, _) := AZ.chooseMove t 5 false
  ok := (← report s!"MCTS 找到立即勝著（選第 {a} 欄，應為 0）" (a == 0)) && ok
  -- 訓練：固定 batch 上，損失應下降
  let ncfg : AZ.NetCfg := { inputSize := inputSize, numActions := numCols, hidden := 32, seed := 3 }
  let ls ← AZ.newNet ncfg
  let opt ← Adam.create 0.01
  let mut buf : Array AZ.Sample := #[]
  for i in [0:16] do
    buf := buf.push { x := (Array.range inputSize).map (fun j => if (i + j) % 3 == 0 then 1.0 else 0.0),
                      pi := (Array.range numCols).map (fun j => if j == i % numCols then 1.0 else 0.0),
                      z := if i % 2 == 0 then 1.0 else -1.0 }
  let (xb, pb, zb) := AZ.makeBatch buf (Array.range 16) inputSize numCols
  let l0 ← AZ.trainStep ls opt 1.0 xb pb zb
  let mut lN := l0
  for _ in [0:30] do
    lN ← AZ.trainStep ls opt 1.0 xb pb zb
  ok := (← report s!"訓練步降低損失（{l0} → {lN}）" (lN < l0)) && ok
  IO.println (if ok then "全部通過" else "有測試失敗")
  pure (if ok then 0 else 1)

def main (args : List String) : IO UInt32 := do
  match args with
  | ["selftest"] => selfTest
  | "train" :: rest => do
    let tcfg : AZ.TrainCfg :=
      { iters := optNat rest "--iters" 10
        gamesPerIter := optNat rest "--games" 20
        search := { sims := optNat rest "--sims" 50 }
        stepsPerIter := optNat rest "--steps" 50 }
    let ncfg : AZ.NetCfg :=
      { inputSize := inputSize, numActions := numCols, hidden := optNat rest "--hidden" 128 }
    let out := optStr rest "--out" "irnn/c4_az.bin"
    let _ ← AZ.train (S := Connect4.State) ncfg tcfg out (fun msg => IO.println msg)
    IO.println s!"已儲存 {out}"
    pure 0
  | "eval" :: ckpt :: rest => do
    let ls ← AZ.loadNet ckpt
    let (w, d, l, _) ← AZ.vsRandom (S := Connect4.State) (AZ.netEval ls inputSize)
      { sims := optNat rest "--sims" 50 } (optNat rest "--games" 20) 7
    IO.println s!"對隨機玩家：{w} 勝 {d} 和 {l} 負"
    pure 0
  | "play" :: ckpt :: rest => do
    let ls ← AZ.loadNet ckpt
    IO.println "你先手（X）。"
    playLoop ls (optNat rest "--sims" 200) Connect4.empty 11
    pure 0
  | _ => do
    IO.println usage
    pure 1
