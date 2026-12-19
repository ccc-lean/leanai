import LLM
import Cli

/-! # llm CLI（roadmap7 #8，L6b 多輪對話）

三種模式：
  lake exe llm --prompt "The capital of France is" --max-tokens 32
      base 續寫（預設權重 ai/llm/weights，行為同 L6a 前）
  lake exe llm --instruct --prompt "What is 2+2?"
      單輪 instruct（預設權重 ai/llm/weights-instruct，套 chat template）
  lake exe llm --chat [--system "You are ..."]
      多輪互動對話（instruct 權重 + template；KV cache 增量保留歷史，
      每輪只 prefill 新片段；/reset 清除歷史、/quit 離開、EOF 離開）

--weights DIR 可覆寫權重目錄（instruct/chat 模式仍套 template）。
--backend ir|pure（預設 pure）：ir = matvec 走 ir 後端（macOS MPS GPU /
Linux CPU shim，需先 sh ir/build.sh 建置原生後端）；pure = 純 Lean bf16。
--quant int8|none（預設 none，roadmap8 #4）：int8 = per-group 對稱量化
（權重約 143MB vs bf16 269MB）；pure 路徑 dequant-on-the-fly，
ir 路徑反量化成 f32 handle（品質同 int8、常駐量同 f32）。
--prefill batch|seq（預設 batch）：batch = 整段 prompt layer-wise matmul
進 KV cache；seq = 逐 token（對照/除錯用）。
取樣選項：--temp F（0=greedy，預設）、--top-k N、--top-p F、
--rep-penalty F、--seed N；--max-tokens 未指定時 base 32 / instruct 128 / chat 256。
生成逐 token 串流輸出；prefill/decode tok/s 印 stderr。
上下文上限 config.maxPositions（8192）：chat 模式將滿時自動重置歷史
（保留 system + 當前問題）並警告；單輪 prompt 超限直接報錯。 -/

open LLM

structure Options where
  prompt : String := "The capital of France is"
  maxTokens : Nat := 32
  weights : String := "ai/llm/weights"
  sampler : SamplerConfig := {}
  seed : UInt64 := 42
  instruct : Bool := false
  chat : Bool := false
  system : Option String := none
  showIds : Bool := false
  backend : Backend := .pure
  quantInt8 : Bool := false
  prefillBatch : Bool := true

def spec : Cli.Command where
  name := "llm"
  help := "SmolLM2-135M 純 Lean 推論（base 續寫 / instruct 單輪 / 多輪 chat）"
  version := some "1.9.0"
  options := [
    { name := "prompt", type := .string, metavar := some "TEXT",
      help := "base 續寫或 instruct 單輪的問題（chat 模式忽略）" },
    { name := "max-tokens", type := .int, metavar := some "N",
      help := "最多生成 token 數（預設 base 32 / instruct 128 / chat 256）" },
    { name := "weights", type := .string, metavar := some "DIR",
      help := "權重目錄（預設 base: ai/llm/weights，instruct/chat: ai/llm/weights-instruct）" },
    { name := "temp", type := .float, metavar := some "F",
      help := "temperature（0 = greedy，預設）" },
    { name := "top-k", type := .int, metavar := some "N", help := "top-k 取樣（0 = 不限制）" },
    { name := "top-p", type := .float, metavar := some "F", help := "top-p 取樣（預設 1）" },
    { name := "rep-penalty", type := .float, metavar := some "F",
      help := "repetition penalty（預設 1 = 無）" },
    { name := "seed", type := .int, metavar := some "N", help := "取樣隨機種子（預設 42）" },
    { name := "instruct", type := .flag,
      help := "單輪 instruct：chat template + weights-instruct" },
    { name := "chat", type := .flag,
      help := "多輪互動對話（stdin 逐行輸入；/reset、/quit）" },
    { name := "system", type := .string, metavar := some "TEXT",
      help := "system prompt（instruct/chat；未給用 template 預設，空字串同未給）" },
    { name := "show-ids", type := .flag, help := "stderr 印 prompt/生成 token ids" },
    { name := "backend", type := .enum ["ir", "pure"], metavar := some "BACKEND",
      help := "ir = ir 後端 matmul（macOS MPS / Linux CPU shim）；pure = 純 Lean（預設）" },
    { name := "quant", type := .enum ["int8", "none"], metavar := some "QUANT",
      help := "int8 = per-group int8 量化權重（約 143MB）；none = bf16（預設）" },
    { name := "prefill", type := .enum ["batch", "seq"], metavar := some "MODE",
      help := "batch = 批次 matmul prefill（預設）；seq = 逐 token" }
  ]

def optionsOf (p : Cli.Parsed) : Options :=
  let chat := p.getFlag "chat"
  let instruct := p.getFlag "instruct" || chat
  {
    prompt := p.getString "prompt" "The capital of France is"
    maxTokens := (p.getString? "max-tokens").bind (·.toNat?)
      |>.getD (if chat then 256 else if instruct then 128 else 32)
    weights := (p.getString? "weights").getD
      (if instruct then "ai/llm/weights-instruct" else "ai/llm/weights")
    sampler := {
      temperature := p.getFloat "temp" 0.0
      topK := (p.getInt "top-k" 0).toNat
      topP := p.getFloat "top-p" 1.0
      repetitionPenalty := p.getFloat "rep-penalty" 1.0
    }
    seed := (p.getInt "seed" 42).toNat.toUInt64
    instruct := instruct
    chat := chat
    system := (p.getString? "system").filter (· != "")
    showIds := p.getFlag "show-ids"
    backend := if p.getString "backend" "pure" == "ir" then .ir else .pure
    quantInt8 := p.getString "quant" "none" == "int8"
    prefillBatch := p.getString "prefill" "batch" != "seq"
  }

/-! ## 生成核心（單輪與多輪共用） -/

/-- 生成狀態：KV cache（cache.len = 已處理 token 數 = 下一位置）、
完整 id 歷史（repetition penalty 用）、取樣 RNG。 -/
structure GenState where
  cache : Model.KVCache
  history : Array Nat
  rng : Rng

def GenState.fresh (model : Model) (seed : UInt64) : GenState :=
  ⟨Model.KVCache.empty model.config, #[], Rng.setSeed seed⟩

/-- 把 ids 逐 token 餵入 cache（prefill），回傳最後 logits 與新狀態。
呼叫端保證 cache.len + ids.size ≤ maxPositions。 -/
def prefill (model : Model) (batch : Bool) (st : GenState)
    (ids : Array Nat) : IO (Array Float × GenState) := do
  if batch && ids.size > 1 then
    let (logits, cache) ← model.prefillIO st.cache ids
    return (logits, { st with cache := cache, history := st.history ++ ids })
  let mut cache := st.cache
  let mut logits : Array Float := #[]
  for id in ids do
    let (l, c) ← model.stepIO cache id cache.len
    logits := l
    cache := c
  return (logits, { st with cache := cache, history := st.history ++ ids })

structure GenResult where
  /-- 生成的 token（不含停止 token；printStop 時含，維持 base 舊行為）。 -/
  generated : Array Nat
  stopToken : Option Nat
  /-- 因上下文已滿而停止。 -/
  contextFull : Bool
  state : GenState

/-- 串流生成至多 maxTokens 個 token。
- `printStop`：停止 token 也印出（base 模式舊行為）。
- `stepLast`：最後一個生成 token 也餵入 cache（chat 多輪需要，
  使 cache 含完整 assistant 內容；單輪省一次 forward）。 -/
def generate (model : Model) (tok : HFTokenizer) (o : Options)
    (stopIds : Array Nat) (printStop stepLast : Bool)
    (st0 : GenState) (logits0 : Array Float) : IO GenResult := do
  let mut st := st0
  let mut logits := logits0
  let mut generated : Array Nat := #[]
  let mut stopToken : Option Nat := none
  let mut contextFull := false
  for stepIdx in [:o.maxTokens] do
    if st.cache.len ≥ model.config.maxPositions then
      contextFull := true
      break
    let (next, rng') := sample o.sampler logits st.history st.rng
    st := { st with rng := rng' }
    if stopIds.contains next then
      stopToken := some next
      if printStop then
        generated := generated.push next
        IO.print (String.fromUTF8! (tok.tokenBytes next))
        (← IO.getStdout).flush
      break
    generated := generated.push next
    st := { st with history := st.history.push next }
    IO.print (String.fromUTF8! (tok.tokenBytes next))
    (← IO.getStdout).flush
    if (stepIdx + 1 < o.maxTokens || stepLast)
        && st.cache.len < model.config.maxPositions then
      let (l, c) ← model.stepIO st.cache next st.cache.len
      logits := l
      st := { st with cache := c }
  return ⟨generated, stopToken, contextFull, st⟩

def printStats (label : String) (tokens : Nat) (ms : Nat) : IO Unit :=
  IO.eprintln s!"{label} {tokens} tokens in {ms} ms \
    ({tokens.toFloat * 1000.0 / max ms.toFloat 1.0} tok/s)"

/-- 組第一輪訊息（system 若有給）並套 template。 -/
def firstTurnText (o : Options) (userContent : String) : String :=
  let messages : Array ChatMessage :=
    (match o.system with
     | some s => #[⟨"system", s⟩]
     | none => #[]) ++ #[⟨"user", userContent⟩]
  applyChatTemplate messages true

/-! ## 單輪模式（base 續寫 / instruct 單輪） -/

def runSingle (o : Options) (model : Model) (tok : HFTokenizer) : IO UInt32 := do
  let promptText := if o.instruct then firstTurnText o o.prompt else o.prompt
  let promptIds := tok.encode promptText
  if promptIds.size ≥ model.config.maxPositions then
    IO.eprintln s!"錯誤：prompt {promptIds.size} tokens 超過上下文上限 \
      {model.config.maxPositions}"
    return 2
  if o.showIds then IO.eprintln s!"prompt ids: {promptIds}"
  IO.print promptText
  let p0 ← IO.monoMsNow
  let (logits, st) ← prefill model o.prefillBatch (GenState.fresh model o.seed) promptIds
  let p1 ← IO.monoMsNow
  let stopIds := if o.instruct then stopTokenIds model.config
                 else #[model.config.eosTokenId]
  let result ← generate model tok o stopIds
    (printStop := !o.instruct) (stepLast := false) st logits
  let p2 ← IO.monoMsNow
  IO.println ""
  if o.showIds then IO.eprintln s!"generated ids: {result.generated}"
  printStats "prefill" promptIds.size (p1 - p0)
  printStats "decode" result.generated.size (p2 - p1)
  return 0

/-! ## 多輪 chat 模式 -/

def runChat (o : Options) (model : Model) (tok : HFTokenizer) : IO UInt32 := do
  IO.eprintln "SmolLM2-135M-Instruct chat（/reset 清除歷史、/quit 離開；EOF 離開）"
  let stdin ← IO.getStdin
  let mut st := GenState.fresh model o.seed
  let mut started := false
  while true do
    IO.print "user> "
    (← IO.getStdout).flush
    let line ← stdin.getLine
    if line == "" then break  -- EOF
    let content := line.trimAscii.toString
    if content == "/quit" || content == "/exit" then break
    if content == "/reset" then
      st := GenState.fresh model o.seed
      started := false
      IO.eprintln "(history cleared)"
      continue
    if content == "" then continue
    -- 本輪片段：第一輪整段 template；後續輪次增量片段（cache 保留歷史）
    let mut segment : Array Nat :=
      if started then #[imEndId] ++ tok.encode (nextTurnText content)
      else tok.encode (firstTurnText o content)
    if st.cache.len + segment.size + 1 > model.config.maxPositions then
      -- 上下文將滿：重置為 system + 當前問題（若重置後仍放不下則拒絕本輪）
      let freshSegment := tok.encode (firstTurnText o content)
      if freshSegment.size + 1 > model.config.maxPositions then
        IO.eprintln s!"錯誤：本輪 {freshSegment.size} tokens 超過上下文上限 \
          {model.config.maxPositions}，已略過"
        continue
      IO.eprintln s!"(context full: {st.cache.len}/{model.config.maxPositions} \
        tokens, history reset)"
      st := GenState.fresh model o.seed
      started := false
      segment := freshSegment
    if o.showIds then IO.eprintln s!"segment ids: {segment}"
    let p0 ← IO.monoMsNow
    let (logits, st') ← prefill model o.prefillBatch st segment
    let p1 ← IO.monoMsNow
    IO.print "assistant> "
    (← IO.getStdout).flush
    let result ← generate model tok o (stopTokenIds model.config)
      (printStop := false) (stepLast := true) st' logits
    let p2 ← IO.monoMsNow
    IO.println ""
    st := result.state
    started := true
    if result.contextFull then
      IO.eprintln "(context full during generation; next turn will reset)"
    if o.showIds then IO.eprintln s!"generated ids: {result.generated}"
    printStats "prefill" segment.size (p1 - p0)
    printStats "decode" result.generated.size (p2 - p1)
    IO.eprintln s!"context {st.cache.len}/{model.config.maxPositions} tokens"
  return 0

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let o := optionsOf p
    let dir : System.FilePath := o.weights
    let t0 ← IO.monoMsNow
    let model0 ← Model.load dir
    let model1 := if o.quantInt8 then model0.quantize else model0
    let tq ← IO.monoMsNow
    if o.quantInt8 then
      IO.eprintln s!"quantized int8 in {tq - t0} ms         (weights {model1.quantByteSize / 1000000} MB)"
    let model ← if o.backend == .ir then model1.toIrIO else pure model1
    let tok ← HFTokenizer.load (dir / "tokenizer.json")
    let t1 ← IO.monoMsNow
    IO.eprintln s!"loaded {o.weights} in {t1 - t0} ms \
      (layers {model.config.numLayers}, vocab {model.config.vocabSize}, \
      eos {model.config.eosTokenId}, backend {repr o.backend},       quant {if o.quantInt8 then "int8" else "none"},       prefill {if o.prefillBatch then "batch" else "seq"})"
    let rc ← if o.chat then runChat o model tok else runSingle o model tok
    model.freeIr
    return rc
