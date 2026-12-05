import NN

open Tensor NN

/-- 把 Except 的錯誤轉為 IO 例外。 -/
def runOrFail {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok a => pure a
  | .error msg => throw (IO.userError msg)

/-- 用法：lake exe gpt [語料路徑] [訓練步數]，預設 input.txt 與 5000 步。 -/
def main (args : List String) : IO Unit := do
  let path := args.headD "input.txt"
  let steps := (args.getD 1 "5000").toNat!
  let text ← IO.FS.readFile path
  let lines := loadLines text
  let vocab := buildVocab lines
  -- 每行後面接上結束符號 '\n'，每行是一個訓練樣本：輸入為前 n-1 個 token，目標為後 n-1 個 token（下一字元預測）
  let examples : Array (Array Nat × Array Nat) :=
    (lines.filter (fun l => decide (l.length ≥ 2))).toArray.map fun l =>
      let ids := vocab.encode (l ++ "\n")
      (ids.extract 0 (ids.size - 1), ids.extract 1 ids.size)
  let maxCtx := examples.foldl (fun m e => max m e.1.size) 1
  let cfg : GPTConfig := { vocab := vocab.size, dim := 16, ctx := maxCtx }
  let adam : AdamCfg := { lr := 0.01 }
  IO.println s!"語料行數 {examples.size}，字彙量 {vocab.size}，上下文長度 {maxCtx}"
  let mut params := cfg.initParams 7
  let mut st := initAdam params
  for t in [1:steps + 1] do
    let (ids, tgt) := examples[(t - 1) % examples.size]!
    let (ps', st', loss) ← runOrFail (gptTrainStep cfg adam t params st ids tgt)
    params := ps'
    st := st'
    if t % 500 == 0 then
      IO.println s!"step {t}  loss {loss}"
  IO.println "--- 生成 ---"
  for prompt in ["小貓", "我", "天上", "今天", "小鳥"] do
    let out ← runOrFail (generate cfg params (vocab.encode prompt) 40 42 vocab.eos)
    IO.println s!"{prompt} → {vocab.decode out}"
