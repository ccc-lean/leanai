import IRNN
import Cli

open IRNN IR Data

/-- 把 Except 的錯誤轉為 IO 例外。 -/
def runOrFail {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok a => pure a
  | .error msg => throw (IO.userError msg)

def prompts : List String := ["小貓", "我", "天上", "今天", "小鳥"]

/-- 用固定的 prompts 與 seed 生成，回傳「prompt → 文字」的列表（供存／載比對）。 -/
def generateAll (cfg : GPTConfig) (vocab : Vocab) (params : List Tensor) :
    IO (List (String × String)) := do
  let mut outs := []
  for prompt in prompts do
    let out ← runOrFail (← generate cfg params (vocab.encode prompt) 40 42 vocab.eos)
    outs := outs ++ [(prompt, vocab.decode out)]
  return outs

/-- 用法：
    `lake exe irnngpt [語料路徑] [訓練步數] [模型路徑]`：訓練後存檔（預設 ai/weights/irnn-gpt.bin）、
    重新載入驗證逐位元一致，再用載入的模型生成。
    `lake exe irnngpt --load [模型路徑]`：載入已訓練的模型直接生成。 -/
def spec : Cli.Command where
  name := "irnngpt"
  help := "字元級 GPT 訓練與生成（irnn 加速版）"
  version := some "1.9.0"
  options := [
    { name := "load", type := .flag,
      help := "載入已訓練模型直接生成（位置參數改為模型路徑）" }
  ]
  positionals := [
    { name := "corpus", required := false,
      help := "語料路徑（--load 時為模型路徑）" },
    { name := "steps", required := false, help := "訓練步數" },
    { name := "model", required := false,
      default := some "ai/weights/irnn-gpt.bin", help := "模型路徑" }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    if p.getFlag "load" then
      let modelPath := p.getPositional "corpus" "ai/weights/irnn-gpt.bin"
      let (cfg, vocab, params) ← loadGpt modelPath
      IO.println s!"已載入 {modelPath}：vocab {cfg.vocab}，dim {cfg.dim}，ctx {cfg.ctx}，參數 {params.length} 個"
      let outs ← generateAll cfg vocab params
      IO.println "--- 生成（載入的模型）---"
      for (prompt, text) in outs do
        IO.println s!"{prompt} → {text}"
      return 0
    let (path, steps) ← match p.getPositional? "corpus",
        (p.getPositional? "steps").bind (·.toNat?) with
      | some path, some steps => pure (path, steps)
      | none, _ => do
        IO.eprintln "錯誤：缺少語料路徑（或用 --load 載入模型）"
        IO.eprint (Cli.helpText spec ["irnngpt"])
        return 2
      | _, none => do
        IO.eprintln "錯誤：訓練步數需為非負整數"
        IO.eprint (Cli.helpText spec ["irnngpt"])
        return 2
    let modelPath := p.getPositional "model" "ai/weights/irnn-gpt.bin"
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
      let (ps', st', loss) ← runOrFail (← gptTrainStep cfg adam t params st ids tgt)
      params := ps'
      st := st'
      if t % 500 == 0 then
        IO.println s!"{Cli.Rich.progressBar t steps}  loss {loss}"
    -- 存檔
    saveGpt modelPath cfg vocab params
    let md ← (modelPath : System.FilePath).metadata
    IO.println s!"模型已存到 {modelPath}（{md.byteSize} 位元組）"
    -- 重新載入並逐位元組比對
    let (cfg2, vocab2, params2) ← loadGpt modelPath
    let cfgEq := cfg2.vocab == cfg.vocab && cfg2.dim == cfg.dim && cfg2.ctx == cfg.ctx
    if !cfgEq then throw (IO.userError "載入後的設定與訓練時不一致")
    if vocab2.chars != vocab.chars then throw (IO.userError "載入後的字彙表與訓練時不一致")
    let same := (params.zip params2).all fun (a, b) => a.shape == b.shape && a.data == b.data
    if !same then throw (IO.userError "載入後的參數與訓練結果不一致")
    IO.println "載入驗證：設定、字彙表與全部參數逐位元一致"
    -- 用載入的模型生成，並與記憶體中的模型逐一比對（相同 seed 必須完全相同）
    let ref ← generateAll cfg vocab params
    let reloaded ← generateAll cfg2 vocab2 params2
    if ref != reloaded then throw (IO.userError "載入後的生成結果與訓練後的模型不一致")
    IO.println "--- 生成（載入的模型）---"
    for (prompt, text) in reloaded do
      IO.println s!"{prompt} → {text}"
    return 0
