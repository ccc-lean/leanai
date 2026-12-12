import LLM

/-! # llm CLI（roadmap7 #8）

用法：
  lake exe llm --prompt "The capital of France is" --max-tokens 32
  lake exe llm --prompt "..." --temp 0.7 --top-k 40 --top-p 0.9 --seed 42
  lake exe llm --instruct --prompt "What is 2+2?"   -- 簡單 chat template 組裝（L6a）
選項：--weights DIR（預設 ai/llm/weights）、--rep-penalty F、--show-ids
生成逐 token 串流輸出；結束印 prefill/decode tok/s（stderr）。 -/

open LLM

structure Options where
  prompt : String := "The capital of France is"
  maxTokens : Nat := 32
  weights : String := "ai/llm/weights"
  sampler : SamplerConfig := {}
  seed : UInt64 := 42
  instruct : Bool := false
  showIds : Bool := false

def parseFloat (s : String) : Float :=
  match Lean.Json.parse s with
  | .ok (.num n) => n.toFloat
  | _ => 0.0

def parseArgs (args : List String) : Options := Id.run do
  let mut o : Options := {}
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--prompt" :: v :: tail => o := { o with prompt := v }; rest := tail
    | "--max-tokens" :: v :: tail => o := { o with maxTokens := v.toNat! }; rest := tail
    | "--weights" :: v :: tail => o := { o with weights := v }; rest := tail
    | "--temp" :: v :: tail =>
      o := { o with sampler := { o.sampler with temperature := parseFloat v } }; rest := tail
    | "--top-k" :: v :: tail =>
      o := { o with sampler := { o.sampler with topK := v.toNat! } }; rest := tail
    | "--top-p" :: v :: tail =>
      o := { o with sampler := { o.sampler with topP := parseFloat v } }; rest := tail
    | "--rep-penalty" :: v :: tail =>
      o := { o with sampler := { o.sampler with repetitionPenalty := parseFloat v } }; rest := tail
    | "--seed" :: v :: tail => o := { o with seed := v.toNat!.toUInt64 }; rest := tail
    | "--instruct" :: tail => o := { o with instruct := true }; rest := tail
    | "--show-ids" :: tail => o := { o with showIds := true }; rest := tail
    | _ :: tail => rest := tail
    | [] => rest := []
  return o

/-- SmolLM2-Instruct chat template 簡單組裝（L6a；base 權重亦可套用格式）。 -/
def instructPrompt (prompt : String) : String :=
  "<|im_start|>user\n" ++ prompt ++ "<|im_end|>\n<|im_start|>assistant\n"

def main (args : List String) : IO Unit := do
  let o := parseArgs args
  let dir : System.FilePath := o.weights
  let t0 ← IO.monoMsNow
  let model ← Model.load dir
  let tok ← HFTokenizer.load (dir / "tokenizer.json")
  let t1 ← IO.monoMsNow
  IO.eprintln s!"loaded in {t1 - t0} ms (layers {model.config.numLayers}, vocab {model.config.vocabSize})"
  let promptText := if o.instruct then instructPrompt o.prompt else o.prompt
  let promptIds := tok.encode promptText
  if o.showIds then IO.eprintln s!"prompt ids: {promptIds}"
  IO.print promptText
  let mut cache := Model.KVCache.empty model.config
  let mut history := promptIds
  let mut rng := Rng.setSeed o.seed
  -- prefill
  let p0 ← IO.monoMsNow
  let mut logits : Array Float := #[]
  for i in [:promptIds.size] do
    let (l, c) := model.step cache promptIds[i]! i
    logits := l
    cache := c
  let p1 ← IO.monoMsNow
  -- decode
  let mut generated : Array Nat := #[]
  for stepIdx in [:o.maxTokens] do
    let (next, rng') := sample o.sampler logits history rng
    rng := rng'
    generated := generated.push next
    history := history.push next
    IO.print (String.fromUTF8! (tok.tokenBytes next))
    (← IO.getStdout).flush
    if next == model.config.eosTokenId then break
    if stepIdx + 1 < o.maxTokens then
      let (l, c) := model.step cache next (promptIds.size + stepIdx)
      logits := l
      cache := c
  let p2 ← IO.monoMsNow
  IO.println ""
  if o.showIds then IO.eprintln s!"generated ids: {generated}"
  let prefillMs := (p1 - p0).toFloat
  let decodeMs := (p2 - p1).toFloat
  IO.eprintln s!"prefill {promptIds.size} tokens in {prefillMs} ms ({promptIds.size.toFloat * 1000.0 / max prefillMs 1.0} tok/s)"
  IO.eprintln s!"decode {generated.size} tokens in {decodeMs} ms ({generated.size.toFloat * 1000.0 / max decodeMs 1.0} tok/s)"
