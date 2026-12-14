# 第 20 章：LLM 推論（`ai/llm/`）

> **對應 Python 套件**：llama.cpp / Hugging Face transformers（推論部分）。
> `ai/llm/` 是純 Lean 的 Llama 架構推論引擎：safetensors 權重載入、
> HF BPE tokenizer、RMSNorm/RoPE/GQA attention + KV cache/SwiGLU、
> greedy/temperature/top-k/top-p 取樣。目標模型是公開權重的
> **SmolLM2-135M**（HuggingFaceTB，Apache-2.0）。
>
> **學完能做什麼**：下載公開權重、在 Lean 裡逐 token 生成文字，
> 理解現代 LLM 推論的每一塊（tokenizer、RoPE、KV cache、取樣）
> 在程式裡長什麼樣。

> **建置**：`ai/llm/` 已接進主套件（`lean_lib LLM` + 執行檔 `llm`），
> 在 leanai 根目錄 `lake build llm` 後即可用。
> `import Leanai` 目前**不含** LLM，要另外 `import LLM`。
> 測試在 `ai/llm/tests/LlmCheck.lean`（33 項，需權重在位）。
>
> **先講速度（誠實版）**：純 Lean CPU 約 **0.6 tok/s**
> （VM 1.5 核實測 decode 0.59–0.61 tok/s），載入權重約 7 秒。
> 這夠驗證正確性與短生成，不是拿來聊天的速度；
> 接 ir 後端（[第 15 章](15-ir.md)，macOS MPS）加速是後續階段。

## 20.1 下載權重

權重不進 git（`.gitignore` 已含 `*.safetensors` 與
`ai/llm/weights/`）。`config.json`、`tokenizer.json` 等小檔
已在 `ai/llm/weights/`，只差 269 MB 的 `model.safetensors`，
從 Hugging Face 下載一次：

```bash
cd ai/llm/weights
curl -L -o model.safetensors \
  https://huggingface.co/HuggingFaceTB/SmolLM2-135M/resolve/main/model.safetensors
md5 model.safetensors   # 應為 ed84ea35562527c34d9f6785c9494b2c
cd ../../..
```

模型規格（`config.json`）：30 層、hidden 576、
intermediate 1536、9 個 Q head / 3 個 KV head（GQA）、
head_dim 64、RoPE theta 100000、vocab 49152、
bos = eos = 0、tied embedding（lm_head 與 embedding 共用）、
bf16 權重。這是現代 Llama 家族架構的完整縮小版：
同一套程式碼換 config 與權重就能跑同家族其他模型。

## 20.2 生成文字

```bash
lake build llm
./.lake/build/bin/llm --prompt "The capital of France is" --max-tokens 32
```

預期輸出（greedy 預設；已驗證與 Python 手寫 torch forward
**逐 token 一致**，3 個提示 × 32 tokens 全同；
stderr 另印載入時間與 prefill/decode tok/s）：

```
The capital of France is the capital of the country.

The capital of France is…
```

base 模型是「接話」不是「回答」：它會把提示當文章開頭續寫，
甚至自己重複出同樣的句子——這是 base 模型的正常行為。
其他已驗證的 greedy 續寫：`Water is made of` →
` water and carbon dioxide.…`；`def fibonacci(n):` →
正確的遞迴函數開頭。

取樣選項：

```bash
./.lake/build/bin/llm --prompt "Once upon a time" --max-tokens 64 \
  --temp 0.8 --top-k 40 --top-p 0.9 --seed 42
./.lake/build/bin/llm --instruct --prompt "What is 2+2?" --max-tokens 32
./.lake/build/bin/llm --prompt "Hello" --show-ids   # 印 prompt/generated token ids
```

`--temp 0`（預設）是 greedy；`--seed` 固定隨機源
（xoshiro256**，同種子可重現）；`--rep-penalty` 是
repetition penalty（HF 語意）；`--weights DIR` 換權重目錄。
`--instruct` 把提示包進 SmolLM2 的 chat template
（`<|im_start|>user ... <|im_end|>`）——但目前載入的是
**base 權重**，只會複誦問題；instruct 權重與多輪對話 CLI
是後續階段。生成逐 token 串流輸出，遇到 eos 停止。

## 20.3 Tokenizer：文字 ↔ token ids

`LLM.HFTokenizer` 載入 HF 的 `tokenizer.json`（BPE：
Digits 切分 + GPT-2 式 pre-tokenization 掃描 + merges rank +
special tokens）。不需要權重檔就能玩：

```lean
import LLM
open LLM

def main : IO Unit := do
  let tok ← HFTokenizer.load "ai/llm/weights/tokenizer.json"
  IO.println s!"vocabSize={tok.vocabSize}"
  for s in ["The capital of France is", "def fibonacci(n):", "台北是台灣的首都"] do
    let ids := tok.encode s
    IO.println s!"{s} -> {ids} -> {tok.decode ids}"
```

預期輸出（實際執行結果；19 組字串的 ids 已驗證與 Python
`tokenizers` 逐一完全相同，含 CJK、程式碼、縮寫、數字、空白）：

```
vocabSize=49152
The capital of France is -> #[504, 3575, 282, 4649, 314] -> The capital of France is
def fibonacci(n): -> #[1604, 3987, 46477, 24, 94, 727] -> def fibonacci(n):
台北是台灣的首都 -> #[12034, 125, 30158, 241, 27830, 12034, 125, 178, 219, 113, 11567, 180, 116, 240, 180, 38466] -> 台北是台灣的首都
```

注意中文被切得很碎（SmolLM2 語料以英文為主），
但 encode/decode 往返精確。字母分類是 `\p{L}` 的近似區段表，
罕見 Unicode 字母的切分可能與 HF 不同。
leanai 自家的 BPE（`util/data/Data/Tokenizer.lean`，`Data.Tokenizer`）是
「訓練自己的 tokenizer」；這裡是「載入別人訓練好的」。

## 20.4 取樣策略

模型每步輸出 vocab 大小的 logits 陣列，取樣器決定下一個 token：
`SamplerConfig { temperature, topK, topP, repetitionPenalty }`，
預設 `{}` 即 greedy（temperature 0、topK 0 = 不限制、topP 1.0）。

```lean
import LLM
open LLM

def main : IO Unit := do
  let logits := #[0.1, 2.0, 0.5, 1.0]
  let (g, _) := sample {} logits #[] (Rng.setSeed 42)
  IO.println s!"greedy={g}"
  let cfg : SamplerConfig := { temperature := 0.8, topK := 3 }
  let mut rng := Rng.setSeed 42
  let mut picks : Array Nat := #[]
  for _ in [:8] do
    let (n, r) := sample cfg logits #[] rng
    rng := r; picks := picks.push n
  IO.println s!"temp0.8 topk3 picks={picks}"
```

預期輸出（實際執行結果）：

```
greedy=1
temp0.8 topk3 picks=#[1, 1, 1, 2, 2, 3, 3, 3]
```

`sample cfg logits history rng` 回傳 `(下一個 token, 新 rng)`，
`history` 是已生成 ids（repetition penalty 用）。
temperature 越高越隨機；top-k 只從最高 k 個挑；
top-p（nucleus）只從累積機率達 p 的最小集合挑。

## 20.5 引擎內部：一步 forward

想自己組生成迴圈（或理解 CLI 在做什麼），核心 API 是
`Model.load` + `Model.step`：

```lean
import LLM
open LLM

def main : IO Unit := do
  let model ← Model.load "ai/llm/weights"          -- config + safetensors
  let tok ← HFTokenizer.load "ai/llm/weights/tokenizer.json"
  let promptIds := tok.encode "The capital of France is"
  let mut cache := Model.KVCache.empty model.config
  let mut logits : Array Float := #[]
  -- prefill：逐 token 餵入，KV cache 累積每層的 K/V
  for i in [:promptIds.size] do
    let (l, c) := model.step cache promptIds[i]! i   -- token、位置
    logits := l; cache := c
  -- decode：取樣一個 token，再 step 進去拿下一個 logits
  let (next, _) := sample {} logits promptIds (Rng.setSeed 42)
  IO.println s!"next token id={next} text={tok.decode #[next]}"
```

（此範例需權重在位、每步約 1.6 秒，未在教學驗證時實際執行；
CLI 的生成迴圈就是這個形狀，見 `ai/llm/examples/Main.lean`。）

一歩 `step` 內部：embedding 查表 → 30 層
（RMSNorm → Q/K/V 投影 → RoPE 旋轉 → GQA attention 查
KV cache → 輸出投影 → 殘差 → RMSNorm → SwiGLU MLP → 殘差）
→ final RMSNorm → tied lm_head 投影成 logits。
權重以 **bf16 儲存、f32/f64 運算**：matvec 內嵌 bf16→f64
轉換，記憶體流量減半。首步 logits 與 Python 參照差約 5e-6
（f64 vs torch f32 的捨入差），greedy 結果逐 token 相同。

底層零件也可單獨用：`SafeTensors.loadFile`/`parse`、
`st.get! name` 取張量、`bf16ToFloat`/`f16ToFloat`、
`rmsNorm`、`softmax`、`ropeCosSin`（單元值都有測試對照）。

誠實限制：prefill 逐 token（無批次 matmul），長提示慢；
載入約 7 秒主要花在解析 safetensors；tokenizer 字母分類近似；
目前只有 base 權重驗收，instruct 權重、多輪 CLI、ir 後端
加速都是後續階段。

## 常用 API／指令表

| API／指令 | 說明 |
|---|---|
| `lake build llm && ./.lake/build/bin/llm --prompt "..." --max-tokens 32` | 生成（greedy 預設） |
| `--temp/--top-k/--top-p/--seed/--rep-penalty` | 取樣參數 |
| `--instruct` | 套 chat template 組裝（base 權重只會複誦） |
| `--show-ids`、`--weights DIR` | 印 token ids／換權重目錄 |
| `HFTokenizer.load path`、`tok.encode s`、`tok.decode ids`、`tok.vocabSize` | HF BPE tokenizer |
| `Model.load dir`、`model.config` | 載入 config + safetensors |
| `Model.KVCache.empty config`、`model.step cache token pos` | 一步 forward → `(logits, 新 cache)` |
| `SamplerConfig { temperature, topK, topP, repetitionPenalty }` | 預設 `{}` = greedy |
| `sample cfg logits history rng`、`Rng.setSeed n` | 取樣一步 |
| `SafeTensors.loadFile/parse`、`st.get! name`、`st.names` | safetensors 解析 |
| `bf16ToFloat`、`f16ToFloat`、`floatToBf16` | 16-bit 浮點轉換 |

## 練習

1. **token 計數**：用 tokenizer 算一段中文與英文各多少 token，
   算 bytes/token 比較。提示：`tok.encode` 後看 `.size`；
   中文切得碎是語料造成的。
2. **溫度實驗**：同一提示跑 `--temp 0`、`0.7`、`1.2`
   （固定 `--seed`），比較連貫性；再換 seed 看變化。
   提示：每跑 32 tokens 約 1 分鐘，先用 `--max-tokens 16`。
3. **自己組迴圈**：照 20.5 寫生成迴圈，加 eos 停止與
   逐 token 串流印出，和 CLI 輸出對照。
   提示：`tok.tokenBytes id` 逐 token 解碼；
   eos 是 `model.config.eosTokenId`。

## 下一步

- 上一章：[19-anim.md](19-anim.md)
- 下一章：[21-typed-tensor.md](21-typed-tensor.md)——形狀型別 Tensor
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
