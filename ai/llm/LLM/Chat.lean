import LLM.Model

/-! # SmolLM2-Instruct chat template（roadmap7 #8，L6b）

精確實作 `weights-instruct/tokenizer_config.json` 的 `chat_template`（Jinja）：

```
{% for message in messages %}
  {% if loop.first and messages[0]['role'] != 'system' %}
    <|im_start|>system\nYou are a helpful AI assistant named SmolLM,
    trained by Hugging Face<|im_end|>\n
  {% endif %}
  <|im_start|>{role}\n{content}<|im_end|>\n
{% endfor %}
{% if add_generation_prompt %}<|im_start|>assistant\n{% endif %}
```

要點：
- 第一則不是 system 時，自動插入預設 system 訊息（無句號，照原文）。
- 不加 BOS；`<|im_start|>`=1（同時是 instruct 的 bos_token_id）、
  `<|im_end|>`=2（eos/pad）、`<|endoftext|>`=0（unk）。
- 生成停止 token：eos（instruct 為 2）與 `<|endoftext|>`。
- 多輪增量：KV cache 保留整段歷史，後續輪次只需 prefill
  `[<|im_end|>] ++ encode("\n<|im_start|>user\n…<|im_end|>\n<|im_start|>assistant\n")`
  （上一輪 assistant 的內容 token 已在生成時逐步進 cache；
  結尾的 `<|im_end|>` 尚未進 cache，故片段開頭補上）。
  特殊 token 是 encode 的切割點，增量編碼與整段 template 編碼一致。 -/

namespace LLM

/-- 一則對話訊息（role 為 "system" / "user" / "assistant"）。 -/
structure ChatMessage where
  role : String
  content : String
deriving Repr, Inhabited

/-- `<|im_start|>` 的 token id（instruct config 的 bos_token_id）。 -/
def imStartId : Nat := 1

/-- `<|im_end|>` 的 token id（instruct config 的 eos/pad_token_id）。 -/
def imEndId : Nat := 2

/-- `<|endoftext|>` 的 token id（base 的 eos、instruct 的 unk）。 -/
def endOfTextId : Nat := 0

/-- template 在無 system 訊息時自動插入的預設 system prompt（照原文，無句號）。 -/
def defaultSystemPrompt : String :=
  "You are a helpful AI assistant named SmolLM, trained by Hugging Face"

/-- 單則訊息的 template 文字：`<|im_start|>{role}\n{content}<|im_end|>\n`。 -/
def chatMessageText (m : ChatMessage) : String :=
  "<|im_start|>" ++ m.role ++ "\n" ++ m.content ++ "<|im_end|>\n"

/-- 套用 chat template。第一則非 system 時插入預設 system；
`addGenerationPrompt` 為真時結尾加 `<|im_start|>assistant\n`。
與 HF `apply_chat_template(messages, tokenize=False, add_generation_prompt=…)`
輸出逐字元一致（jinja2 渲染 tokenizer_config.json 原文驗證，見 LlmCheck）。 -/
def applyChatTemplate (messages : Array ChatMessage)
    (addGenerationPrompt : Bool) : String :=
  let withSystem :=
    if messages.size == 0 || messages[0]!.role != "system" then
      #[⟨"system", defaultSystemPrompt⟩] ++ messages
    else
      messages
  let body := withSystem.foldl (fun acc m => acc ++ chatMessageText m) ""
  if addGenerationPrompt then body ++ "<|im_start|>assistant\n" else body

/-- 後續輪次的增量片段文字（不含開頭的 `<|im_end|>` id，
呼叫端以 `#[imEndId] ++ tok.encode (nextTurnText content)` 組裝）。
前提：上一輪 assistant 內容 token 已進 KV cache。 -/
def nextTurnText (userContent : String) : String :=
  "\n<|im_start|>user\n" ++ userContent ++ "<|im_end|>\n<|im_start|>assistant\n"

/-- chat 生成的停止 token：`<|im_end|>` 或 `<|endoftext|>`。 -/
def isChatStopToken (id : Nat) : Bool :=
  id == imEndId || id == endOfTextId

/-- 停止 token 集合：config 的 eos 加上 chat 停止 token（去重）。 -/
def stopTokenIds (cfg : Config) : Array Nat :=
  let base : Array Nat := #[cfg.eosTokenId, imEndId, endOfTextId]
  base.foldl (fun acc id => if acc.contains id then acc else acc.push id) #[]

end LLM
