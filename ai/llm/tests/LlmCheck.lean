import LLM

/-! # LLM 測試（roadmap7 #8）
執行（native 編譯；`lean --run` 解譯器跑 forward 太慢）：
  sh util/ir/build.sh   # ir 後端原生庫（macOS MPS / Linux CPU shim）
  lake build LLM
  LEAN_PATH=.lake/build/lib/lean lean --root=ai/llm \
    -o /tmp/LlmCheck.olean --c=/tmp/LlmCheck.c ai/llm/tests/LlmCheck.lean
  leanc -O2 -o /tmp/llmcheck /tmp/LlmCheck.c \
    .lake/build/ir/LLM.c.o.export .lake/build/ir/LLM/*.c.o.export \
    .lake/build/ir/IR/Mps.c.o.export \
    -Lutil/ir/cpu/build -lleanai_ir_cpu -lpthread -ldl -lm   # macOS 改 -Lutil/ir/metal/build -lleanai_ir_mps
  /tmp/llmcheck
（需 ai/llm/weights/ 與 ai/llm/weights-instruct/ 權重；Python 參照值由
手寫 torch forward 產生，f32 upcast；template 字串由 jinja2 渲染
tokenizer_config.json 的 chat_template 原文對照。） -/

open LLM

def check (name : String) (cond : Bool) : IO Bool := do
  IO.println s!"{if cond then "PASS" else "FAIL"} {name}"
  return cond

def approx (a b eps : Float) : Bool := Float.abs (a - b) < eps

def main : IO UInt32 := do
  let mut results : Array Bool := #[]
  -- bf16/f16 轉換已知值
  results := results.push (← check "bf16 1.0" (bf16ToFloat 0x3F80 == 1.0))
  results := results.push (← check "bf16 -2.5" (bf16ToFloat 0xC020 == -2.5))
  results := results.push (← check "bf16 0" (bf16ToFloat 0x0000 == 0.0))
  results := results.push (← check "bf16 pi approx" (approx (bf16ToFloat 0x4049) 3.140625 1e-9))
  results := results.push (← check "f16 1.0" (f16ToFloat 0x3C00 == 1.0))
  results := results.push (← check "f16 -2.0" (f16ToFloat 0xC000 == -2.0))
  results := results.push (← check "floatToBf16 roundtrip 1.5"
    (bf16ToFloat (floatToBf16 1.5) == 1.5))
  -- RMSNorm / softmax / RoPE 單元值（Python 對照）
  let xn := rmsNorm #[3.0, 4.0] #[1.0, 1.0] 1e-5
  results := results.push (← check "rmsNorm"
    (approx xn[0]! 0.848528 1e-5 && approx xn[1]! 1.131371 1e-5))
  let sm := softmax #[1.0, 2.0, 3.0]
  results := results.push (← check "softmax"
    (approx sm[0]! 0.090031 1e-5 && approx sm[2]! 0.665241 1e-5))
  let (cos, sin) := ropeCosSin 100000.0 64 1
  results := results.push (← check "rope pos1 cos0/sin0"
    (approx cos[0]! 0.540302 1e-5 && approx sin[0]! 0.841471 1e-5))
  results := results.push (← check "rope pos0 identity"
    (let (c0, s0) := ropeCosSin 100000.0 64 0
     c0.all (· == 1.0) && s0.all (· == 0.0)))
  -- tokenizer vs Python tokenizers
  let tok ← HFTokenizer.load "ai/llm/weights/tokenizer.json"
  results := results.push (← check "tokenizer vocab" (tok.vocabSize == 49152))
  let cases : Array (String × Array Nat) := #[
    ("The capital of France is", #[504, 3575, 282, 4649, 314]),
    ("Hello, world!", #[19556, 28, 905, 17]),
    ("don't can't we'll I'm you're", #[12420, 982, 416, 982, 392, 3060, 339, 5248, 346, 2316]),
    ("12345", #[33, 34, 35, 36, 37]),
    ("x  42 y", #[104, 256, 36, 34, 329]),
    ("台北是台灣的首都", #[12034, 125, 30158, 241, 27830, 12034, 125, 178, 219, 113, 11567, 180, 116, 240, 180, 38466]),
    ("<|im_start|>user\nHi<|im_end|>", #[1, 4093, 198, 26843, 2]),
    ("3.14159", #[35, 30, 33, 36, 33, 37, 41])
  ]
  for (s, expected) in cases do
    let ids := tok.encode s
    results := results.push (← check s!"tokenizer {repr s}" (ids == expected))
    results := results.push (← check s!"roundtrip {repr s}" (tok.decode ids == s))
  -- safetensors 結構
  let st ← SafeTensors.loadFile "ai/llm/weights/model.safetensors"
  -- 30 層 × 9 + embed + final norm = 272
  results := results.push (← check "safetensors tensor count" (st.tensors.size == 272))
  let embed := st.get! "model.embed_tokens.weight"
  results := results.push (← check "embed shape" (embed.shape == #[49152, 576]))
  let q0 := st.get! "model.layers.0.self_attn.q_proj.weight"
  let k0 := st.get! "model.layers.0.self_attn.k_proj.weight"
  results := results.push (← check "q/k shapes"
    (q0.shape == #[576, 576] && k0.shape == #[192, 576]))
  -- 一步 forward logits top-5 vs Python（f32 upcast 參照）
  let model ← Model.load "ai/llm/weights"
  let promptIds := tok.encode "The capital of France is"
  let mut cache := Model.KVCache.empty model.config
  let mut logits : Array Float := #[]
  for i in [:promptIds.size] do
    let (l, c) := model.step cache promptIds[i]! i
    logits := l
    cache := c
  let mut work := logits
  let mut top : Array (Nat × Float) := #[]
  for _ in [:5] do
    let idx := argmax work
    top := top.push (idx, work[idx]!)
    work := work.set! idx (-1.0/0.0)
  IO.println s!"top5: {top}"
  let expectedTop : Array (Nat × Float) :=
    #[(260, 14.022811), (7042, 12.997309), (3807, 12.747220),
      (1217, 12.236929), (253, 12.124638)]
  let mut topOk := top.size == expectedTop.size
  for i in [:5] do
    if top[i]!.1 != expectedTop[i]!.1 || !approx top[i]!.2 expectedTop[i]!.2 0.01 then
      topOk := false
  results := results.push (← check "first-step logits top5 vs Python" topOk)
  -- greedy 8 tokens vs Python
  let mut gen : Array Nat := #[]
  let mut cur := logits
  for stepIdx in [:8] do
    let next := argmax cur
    gen := gen.push next
    if stepIdx + 1 < 8 then
      let (l, c) := model.step cache next (promptIds.size + stepIdx)
      cur := l
      cache := c
  results := results.push (← check "greedy 8 tokens vs Python"
    (gen == #[260, 3575, 282, 260, 1798, 30, 198, 198]))
  -- chat template 精確字串（jinja2 渲染 tokenizer_config.json 原文對照）
  let sysBlock := "<|im_start|>system\nYou are a helpful AI assistant named " ++
    "SmolLM, trained by Hugging Face<|im_end|>\n"
  results := results.push (← check "template default system + gen prompt"
    (applyChatTemplate #[⟨"user", "What is the capital of France?"⟩] true ==
      sysBlock ++ "<|im_start|>user\nWhat is the capital of France?<|im_end|>\n" ++
      "<|im_start|>assistant\n"))
  results := results.push (← check "template custom system"
    (applyChatTemplate #[⟨"system", "You are a pirate."⟩, ⟨"user", "Hi"⟩] true ==
      "<|im_start|>system\nYou are a pirate.<|im_end|>\n" ++
      "<|im_start|>user\nHi<|im_end|>\n<|im_start|>assistant\n"))
  results := results.push (← check "template no gen prompt"
    (applyChatTemplate #[⟨"user", "Hi"⟩] false ==
      sysBlock ++ "<|im_start|>user\nHi<|im_end|>\n"))
  let history : Array ChatMessage :=
    #[⟨"user", "Hi"⟩, ⟨"assistant", "Hello!"⟩, ⟨"user", "Bye"⟩]
  results := results.push (← check "template multi-turn"
    (applyChatTemplate history true ==
      sysBlock ++ "<|im_start|>user\nHi<|im_end|>\n" ++
      "<|im_start|>assistant\nHello!<|im_end|>\n" ++
      "<|im_start|>user\nBye<|im_end|>\n<|im_start|>assistant\n"))
  -- template ids vs Python tokenizers（jinja2 渲染後編碼）
  results := results.push (← check "template ids vs Python"
    (tok.encode (applyChatTemplate
        #[⟨"user", "What is the capital of France?"⟩] true) ==
      #[1, 9690, 198, 2683, 359, 253, 5356, 5646, 11173, 3365, 3511, 308,
        34519, 28, 7018, 411, 407, 19712, 8182, 2, 198, 1, 4093, 198, 1780,
        314, 260, 3575, 282, 4649, 47, 2, 198, 1, 520, 9531, 198]))
  -- 增量組裝（第一輪 + 回覆 ids + #[imEnd] + nextTurnText）== 整段 template 編碼
  let incremental :=
    tok.encode (applyChatTemplate #[⟨"user", "Hi"⟩] true) ++
    tok.encode "Hello!" ++ #[imEndId] ++ tok.encode (nextTurnText "Bye")
  results := results.push (← check "incremental turn == full template ids"
    (incremental == tok.encode (applyChatTemplate history true)))
  -- stop token 行為
  results := results.push (← check "isChatStopToken"
    (isChatStopToken imEndId && isChatStopToken endOfTextId &&
     !isChatStopToken imStartId && !isChatStopToken 504))
  results := results.push (← check "stopTokenIds instruct/base"
    (stopTokenIds { eosTokenId := 2 } == #[2, 0] &&
     stopTokenIds { eosTokenId := 0 } == #[0, 2]))
  -- instruct 權重：config eos/bos + greedy 至 im_end vs Python
  let imodel ← Model.load "ai/llm/weights-instruct"
  results := results.push (← check "instruct config eos/bos"
    (imodel.config.eosTokenId == 2 && imodel.config.bosTokenId == 1))
  let iprompt := tok.encode
    (applyChatTemplate #[⟨"user", "What is the capital of France?"⟩] true)
  let mut icache := Model.KVCache.empty imodel.config
  let mut ilogits : Array Float := #[]
  for i in [:iprompt.size] do
    let (l, c) := imodel.step icache iprompt[i]! i
    ilogits := l
    icache := c
  let mut igen : Array Nat := #[]
  let mut istop : Option Nat := none
  for stepIdx in [:32] do
    let next := argmax ilogits
    if isChatStopToken next then
      istop := some next
      break
    igen := igen.push next
    let (l, c) := imodel.step icache next (iprompt.size + stepIdx)
    ilogits := l
    icache := c
  results := results.push (← check "instruct greedy vs Python (stop at im_end)"
    (igen == #[504, 3575, 282, 4649, 314, 7042, 30] && istop == some imEndId &&
     tok.decode igen == "The capital of France is Paris."))
  -- ir 後端（L4 後階段）：dequantize + matmul FFI，greedy 與純路徑一致
  let irModel ← model.toIrIO
  results := results.push (← check "ir weights byte size ~536MB"
    (match irModel.ir with
     | some ir => Model.irByteSize ir > 500000000 && Model.irByteSize ir < 560000000
     | none => false))
  let mut irCache := Model.KVCache.empty irModel.config
  let mut irLogits : Array Float := #[]
  for i in [:promptIds.size] do
    let (l, c) ← irModel.stepIO irCache promptIds[i]! i
    irLogits := l
    irCache := c
  let mut maxDiff : Float := 0.0
  for i in [:logits.size] do
    maxDiff := max maxDiff (Float.abs (logits[i]! - irLogits[i]!))
  IO.println s!"ir vs pure first-step logits max diff: {maxDiff}"
  results := results.push (← check "ir logits close to pure (f32 vs f64)"
    (maxDiff < 0.01))
  let mut irGen : Array Nat := #[]
  let mut irCur := irLogits
  for stepIdx in [:8] do
    let next := argmax irCur
    irGen := irGen.push next
    if stepIdx + 1 < 8 then
      let (l, c) ← irModel.stepIO irCache next (promptIds.size + stepIdx)
      irCur := l
      irCache := c
  results := results.push (← check "ir greedy 8 tokens == pure/Python"
    (irGen == #[260, 3575, 282, 260, 1798, 30, 198, 198]))
  irModel.freeIr
  let passed := results.filter id |>.size
  IO.println s!"{passed}/{results.size} checks passed"
  return if passed == results.size then 0 else 1
