import IRNN

/-! # lean-lm：專門學習 Lean 的小型字元級語言模型

仿照 tiny-lm 的作法，引擎用 leanai 的 irnn（小型 GPT + tape 自動微分 +
AdamW，matmul 走 ir 後端：macOS 上是 Cranelift + Metal MPS，Linux 上是
CPU 後備）。兩階段訓練：

1. 預訓練：在 Lean 程式碼語料（data/pretrain.txt）上學 Lean 語法模式，
   存 checkpoint-pretrain.bin。
2. 微調：從預訓練權重出發，在「提示 → Lean 程式碼」語料
   （data/finetune.txt）上學依提示完成程式碼，存 checkpoint.bin。

用法（在 lean-lm 目錄下）：
    lake exe lean-lm                     # 預訓練 + 微調 + 生成範例
    lake exe lean-lm train --pretrain-steps 1500 --finetune-steps 700
    lake exe lean-lm generate            # 載入 checkpoint.bin 用預設提示生成
    lake exe lean-lm generate --prompt "-- Q: prove that n + 0 = n
    " --n 160 --seed 3
    lake exe lean-lm generate --checkpoint checkpoint-pretrain.bin

前置條件：先建好 leanai 的 ir 後端（`sh ../../ir/build.sh`）。 -/

open IRNN IR

/-- 把 Except 的錯誤轉為 IO 例外。 -/
def runOrFail {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok a => pure a
  | .error msg => throw (IO.userError msg)

/-! ## 命令列參數（極簡版） -/

def flagVal (args : List String) (flag : String) : Option String :=
  ((args.zip (args.drop 1)).find? (fun p => p.1 == flag)).map Prod.snd

def flagNat (args : List String) (flag : String) (default : Nat) : Nat :=
  (flagVal args flag).bind String.toNat? |>.getD default

def flagFloat (args : List String) (flag : String) (default : Float) : Float :=
  match flagVal args flag with
  | none => default
  | some s =>
    match s.splitOn "." with
    | [whole] => (whole.toNat?.getD 0).toFloat
    | [whole, frac] =>
      let w := (whole.toNat?.getD 0).toFloat
      let f := (frac.toNat?.getD 0).toFloat
      w + f / Float.pow 10 frac.length.toFloat
    | _ => default

/-! ## 可重現亂數與洗牌 -/

def nextU64 (r : IO.Ref UInt64) : IO UInt64 := do
  let x ← r.get
  let y := x * 6364136223846793005 + 1442695040888963407
  r.set y
  return y >>> 33

def shuffleIdx (r : IO.Ref UInt64) (n : Nat) : IO (Array Nat) := do
  let mut a := Array.range n
  for i in [0:n] do
    let j := (← nextU64 r).toNat % n
    let tmp := a[i]!
    a := a.set! i a[j]!
    a := a.set! j tmp
  return a

/-! ## 語料與字彙表 -/

/-- 由兩份語料的全部字元建字彙表（'\n' 放 id 0，未知字元也對應到它）。 -/
def buildVocabFromTexts (texts : List String) : Vocab := Id.run do
  let mut chars : Array Char := #['\n']
  for t in texts do
    for c in t.toList do
      if !chars.contains c then
        chars := chars.push c
  return ⟨chars⟩

/-- 預訓練範例：從整份語料切固定長度視窗（ids 與右移一位的 targets）。 -/
def pretrainExamples (vocab : Vocab) (text : String) (win stride : Nat) :
    Array (Array Nat × Array Nat) := Id.run do
  let ids := vocab.encode text
  let mut out : Array (Array Nat × Array Nat) := #[]
  let mut start := 0
  while start + win + 1 ≤ ids.size do
    out := out.push (ids.extract start (start + win),
                     ids.extract (start + 1) (start + win + 1))
    start := start + stride
  return out

/-- 微調範例：以 § 分隔的每個區塊是一個範例（結尾補上 § 讓模型學會停）。 -/
def finetuneExamples (vocab : Vocab) (text : String) (ctx : Nat) :
    Array (Array Nat × Array Nat) := Id.run do
  let mut out : Array (Array Nat × Array Nat) := #[]
  for block in text.splitOn "§\n" do
    let ex := block ++ "§"
    if ex.length ≥ 10 && ex.length ≤ ctx then
      let ids := vocab.encode ex
      out := out.push (ids.extract 0 (ids.size - 1), ids.extract 1 ids.size)
  return out

/-! ## 訓練 -/

/-- 訓練一個階段：洗牌後依序取範例（用完再洗），每 50 步記錄平均 loss。
    回傳 (新參數, 前 50 步平均 loss, 最後 50 步平均 loss)。 -/
def trainPhase (name : String) (cfg : GPTConfig) (lr : Float) (steps : Nat)
    (examples : Array (Array Nat × Array Nat)) (params : List Tensor)
    (log : IO.FS.Handle) (rng : IO.Ref UInt64) (t0 : Nat) :
    IO (List Tensor × Float × Float) := do
  let mut params := params
  let mut st := initAdam params
  let mut order ← shuffleIdx rng examples.size
  let mut pos := 0
  let mut lossSum : Float := 0
  let mut lossN : Nat := 0
  let mut firstAvg : Float := 0
  let mut lastAvg : Float := 0
  for t in [1:steps + 1] do
    if pos ≥ order.size then
      order ← shuffleIdx rng examples.size
      pos := 0
    let (ids, tgt) := examples[order[pos]!]!
    pos := pos + 1
    -- 學習率線性衰減到起始值的 10%，讓後期 loss 穩定下來
    let lrT := lr * (1.0 - 0.9 * t.toFloat / steps.toFloat)
    let adam : AdamCfg := { lr := lrT }
    let (ps', st', loss) ← runOrFail (← gptTrainStep cfg adam t params st ids tgt)
    params := ps'
    st := st'
    lossSum := lossSum + loss
    lossN := lossN + 1
    if t % 50 == 0 || t == steps then
      let avg := lossSum / lossN.toFloat
      if firstAvg == 0 then firstAvg := avg
      lastAvg := avg
      let elapsed := ((← IO.monoMsNow) - t0).toFloat / 1000.0
      IO.println s!"[{name}] step {t}/{steps}  loss {avg}  ({elapsed}s)"
      log.putStr s!"{name}\t{t}\t{avg}\t{elapsed}\n"
      log.flush
      lossSum := 0
      lossN := 0
  return (params, firstAvg, lastAvg)

/-! ## 生成 -/

/-- § 的 token id（生成結束符號）。 -/
def sepId (vocab : Vocab) : Nat :=
  (vocab.chars.findIdx? (· == '§')).getD 0

/-- 帶溫度的自迴歸生成（irnn 的 `generate` 是溫度 1 抽樣，小模型在溫度 1
    很容易散掉；這裡用 gptLogitsValue 自己實作溫度抽樣，temp ≤ 0 為 greedy）。
    抽到 § 即停止。 -/
def genText (cfg : GPTConfig) (vocab : Vocab) (params : List Tensor)
    (prompt : String) (n seed : Nat) (temp : Float := 0.5) : IO String := do
  let mut ids := vocab.encode prompt
  let mut rng := UInt64.ofNat seed ||| 1
  for _ in [0:n] do
    let start := ids.size - min cfg.ctx ids.size
    let ctxIds := ids.extract start ids.size
    let logits ← runOrFail (← gptLogitsValue cfg params ctxIds)
    let v := cfg.vocab
    let row := logits.data.extract ((ctxIds.size - 1) * v) (ctxIds.size * v)
    let tok ← if temp ≤ 0 then
        pure (Id.run do
          let mut best := 0
          for i in [1:row.size] do
            if row[i]! > row[best]! then best := i
          return best)
      else do
        let probs := softmaxArr (row.map (· / temp))
        let (u, rng') := nextFloat rng
        rng := rng'
        pure (sampleIndex probs u)
    if tok == sepId vocab then
      break
    ids := ids.push tok
  return vocab.decode ids

/-- 微調後的預設提示（格式與 finetune 語料相同）。 -/
def defaultPrompts : List String :=
  ["-- Q: prove that n + 0 = n\n",
   "-- Q: prove that a + b = b + a for natural numbers\n",
   "-- Q: define a function triple that multiplies a natural number by 3\n",
   "-- Q: define factorial recursively\n",
   "-- Q: define an inductive type Shape with constructors circle, square and triangle\n",
   "-- Q: evaluate 6 * 7\n"]

/-! ## 主流程 -/

def paramCount (cfg : GPTConfig) : Nat :=
  cfg.paramShapes.foldl (fun acc shp => acc + shp.foldl (· * ·) 1) 0

def runTrain (args : List String) : IO Unit := do
  let pretrainSteps := flagNat args "--pretrain-steps" 1100
  let finetuneSteps := flagNat args "--finetune-steps" 3000
  let dim := flagNat args "--dim" 40
  let lrPre := flagFloat args "--lr" 0.005
  let lrFt := flagFloat args "--lr-finetune" 0.003
  let seed := flagNat args "--seed" 7
  let ctx := 160
  let t0 ← IO.monoMsNow
  -- 語料路徑集中在這裡（可用參數覆寫）。日後 leanai 重構把語料移到
  -- leanai/data/corpus/ 時，只需改這兩個預設值或傳入參數：
  --   --pretrain-data ../../data/corpus/pretrain.txt
  --   --finetune-data ../../data/corpus/finetune.txt
  let prePath := (flagVal args "--pretrain-data").getD "data/pretrain.txt"
  let ftPath := (flagVal args "--finetune-data").getD "data/finetune.txt"
  let preText ← IO.FS.readFile prePath
  let ftText ← IO.FS.readFile ftPath
  let vocab := buildVocabFromTexts [preText, ftText]
  let cfg : GPTConfig := { vocab := vocab.size, dim := dim, ctx := ctx }
  let preEx := pretrainExamples vocab preText 160 64
  let ftEx := finetuneExamples vocab ftText ctx
  IO.println s!"vocab {vocab.size}, dim {dim}, ctx {ctx}, 參數量 {paramCount cfg}"
  IO.println s!"預訓練視窗 {preEx.size} 個，微調範例 {ftEx.size} 個"
  let log ← IO.FS.Handle.mk "train_log.txt" .write
  log.putStr "phase\tstep\tloss\telapsed_s\n"
  let rng ← IO.mkRef (UInt64.ofNat (seed * 1000003 + 17))
  -- 階段一：預訓練
  let params0 := cfg.initParams seed
  let (params1, preFirst, preLast) ←
    trainPhase "pretrain" cfg lrPre pretrainSteps preEx params0 log rng t0
  saveGpt "checkpoint-pretrain.bin" cfg vocab params1
  IO.println s!"預訓練完成：loss {preFirst} → {preLast}，已存 checkpoint-pretrain.bin"
  -- 預訓練後的自由生成
  let mut samples := "=== 預訓練後自由生成（prompt: \"theorem \"）===\n"
  samples := samples ++ (← genText cfg vocab params1 "theorem " 220 42) ++ "\n\n"
  samples := samples ++ "=== 預訓練後自由生成（prompt: \"def \"）===\n"
  samples := samples ++ (← genText cfg vocab params1 "def " 220 43) ++ "\n\n"
  -- 階段二：微調
  let (params2, ftFirst, ftLast) ←
    trainPhase "finetune" cfg lrFt finetuneSteps ftEx params1 log rng t0
  saveGpt "checkpoint.bin" cfg vocab params2
  IO.println s!"微調完成：loss {ftFirst} → {ftLast}，已存 checkpoint.bin"
  -- 微調後依提示生成
  samples := samples ++ "=== 微調後依提示生成 ===\n"
  let mut seedI := 100
  for prompt in defaultPrompts do
    let out ← genText cfg vocab params2 prompt 200 seedI
    seedI := seedI + 1
    samples := samples ++ out ++ "\n§\n"
  IO.FS.writeFile "samples.txt" samples
  IO.println samples
  let total := ((← IO.monoMsNow) - t0).toFloat / 1000.0
  IO.println s!"總時間 {total}s（預訓練 {pretrainSteps} 步 + 微調 {finetuneSteps} 步）"

def runGenerate (args : List String) : IO Unit := do
  let ckpt := (flagVal args "--checkpoint").getD "checkpoint.bin"
  let n := flagNat args "--n" 200
  let seed := flagNat args "--seed" 42
  let temp := flagFloat args "--temp" 0.5
  let (cfg, vocab, params) ← loadGpt ckpt
  IO.println s!"已載入 {ckpt}：vocab {cfg.vocab}，dim {cfg.dim}，ctx {cfg.ctx}，參數量 {paramCount cfg}"
  match flagVal args "--prompt" with
  | some prompt =>
    IO.println (← genText cfg vocab params prompt n seed temp)
  | none =>
    let mut seedI := seed
    for prompt in defaultPrompts do
      IO.println (← genText cfg vocab params prompt n seedI temp)
      IO.println "§"
      seedI := seedI + 1

def main (args : List String) : IO Unit := do
  match args with
  | "generate" :: rest => runGenerate rest
  | "train" :: rest => runTrain rest
  | [] => runTrain []
  | _ =>
    IO.println "用法："
    IO.println "  lake exe lean-lm [train] [--pretrain-steps N] [--finetune-steps N] [--dim D] [--lr F] [--lr-finetune F] [--seed S] [--pretrain-data PATH] [--finetune-data PATH]"
    IO.println "  lake exe lean-lm generate [--checkpoint PATH] [--prompt \"...\"] [--n N] [--seed S] [--temp F]"
