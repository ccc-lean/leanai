import LLM

/-! # LLM 測試（roadmap7 #8）
執行：lake env lean --run ai/llm/tests/LlmCheck.lean
（需 ai/llm/weights/ 權重；Python 參照值由手寫 torch forward 產生，
f32 upcast，見報告。） -/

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
  let passed := results.filter id |>.size
  IO.println s!"{passed}/{results.size} checks passed"
  return if passed == results.size then 0 else 1
