# 設計文件：LLM 推論（roadmap7 #8，0.1B 級）

狀態：**待確認**（2026-12-12）。決策點見文末 L1–L7，確認後才實作。
前置：BPE tokenizer（#9）進行中，落點 `data/Data/Tokenizer.lean`（byte-level BPE、merges 存取）。

查證紀錄：VM 可連 huggingface.co（HEAD 302 正常）；下表架構數字取自各模型
`config.json` 實查（2026-12-12）；權重檔大小為參數量×位元組估算（API 未回 size）；
授權取自 HF cardData。現有程式碼已查：`ai/irnn/IRNN/Transformer.lean` 與
`ai/nn/NN/Transformer.lean`（單層 GPT、學習式位置嵌入、GELU MLP）、
`ai/irnn/IRNN/Base.lean` 的 `matmulAccel`（MPS GPU matmul + CPU 退回）、
`ir/IR/Mps.lean`（FFI）、`sci/tensor/Tensor/Linalg.lean`（純 Lean matmul）。

## 1. 目標

- 載入公開 0.1B 級模型權重（R4 已確認），在 leanai 內完成 Transformer 推論生成連貫文字。
- 驗收：同一權重、同一提示，greedy 解碼輸出與 Python transformers **逐 token 一致**；
第一個 token 的 logits 與 Python 對照（容差內）。
- 落點 `ai/llm/`（與 `ai/lm/` 相鄰：lm 訓練、llm 推論），獨立子套件或併入主套件待 L7。

## 2. 模型候選比較

| | SmolLM2-135M | GPT-2 (124M) | Qwen2.5-0.5B |
|---|---|---|---|
| 架構 | Llama | GPT-2 | Qwen2（Llama 式） |
| 層數 / hidden / intermediate | 30 / 576 / 1536 | 12 / 768 / 3072 | 24 / 896 / 4864 |
| Attention | GQA（9 Q head / 3 KV head，head_dim 64） | MHA（12 head） | GQA（14 / 2） |
| 位置編碼 | RoPE（theta 100000，ctx 8192） | 學習式位置嵌入（ctx 1024） | RoPE（theta 1e6，ctx 32768） |
| Norm | RMSNorm（eps 1e-5） | LayerNorm | RMSNorm（eps 1e-6） |
| MLP | SwiGLU（silu，無 bias） | GELU（有 bias） | SwiGLU（無 bias；attention 有 bias） |
| Embedding tying | 是（lm_head = embedding） | 是 | 是 |
| vocab | 49,152 | 50,257 | 151,936 |
| 權重格式 | safetensors bf16，約 270 MB | safetensors f32，約 500 MB | safetensors bf16，約 1.0 GB |
| Tokenizer | BPE，merges.txt + vocab.json + tokenizer.json | BPE，merges.txt + vocab.json | BPE（tiktoken 式），merges.txt + vocab.json |
| 授權 | Apache-2.0 | MIT | Apache-2.0 |
| Base / Instruct | 兩者都有（Instruct 版 eos=2、bos=1） | 只有 base | 兩者都有 |

其他 ~100–200M 候選（未實查，憑知識）：TinyLlama 1.1B 太大（超過 0.1B 級一個數量級）；
EleutherAI pythia-160m（GPT-NeoX 架構、平行殘差、部分 RoPE，架構較特殊）；
facebook/opt-125m（LayerNorm + GELU，ReLU 前置 norm 變體）。

**推薦：SmolLM2-135M**。理由：
- 參數量正中 R4 的 0.1B 級，bf16 權重約 270 MB，下載與記憶體都輕。
- Llama 架構是現代 LLM 的事實標準（RoPE + RMSNorm + SwiGLU + GQA），
實作一次，之後換 Llama/Qwen/Mistral 家族大模型只需改 config。
- vocab 49k 是三者最小，lm_head 運算與 logits 對照都便宜。
- Apache-2.0、HF 官方（HuggingFaceTB）維護，base 與 instruct 都有。

代價：比 GPT-2 多做 RoPE、RMSNorm、SwiGLU、GQA 四個零件，bf16 需轉換。
GPT-2 的好處是架構與現有 ai/nn、ai/irnn GPT 幾乎同構（學習式位置、LayerNorm、GELU），
最快能跑；但學到的東西過時、ctx 只有 1024、生成品質明顯較差、f32 權重反而更大。
Qwen2.5-0.5B 品質最好、中文強，但 0.5B 已超出 R4 的 0.1B 級，vocab 152k 使
lm_head 佔參數近三成，VM CPU 推論會慢約 4 倍——可列為第二階段目標。

## 3. 架構設計

落點 `ai/llm/`，模組（名稱待 L7 確認是否獨立子套件）：

```
ai/llm/
LLM/SafeTensors.lean safetensors 讀取
LLM/Config.lean 模型 config（解析 config.json 子集）
LLM/Model.lean 權重結構 + forward（KV cache）
LLM/Sampler.lean greedy / temperature / top-k / top-p / repetition penalty
LLM/Generate.lean 生成迴圈 + 串流輸出
Main.lean CLI（提示、取樣參數、權重路徑）
weights/ 下載的權重（gitignore，不進版控）
tests/ examples/
```

- **SafeTensors reader**：格式 = 8-byte LE header 長度 + JSON header
（每 tensor：dtype、shape、data_offsets）+ 原始資料。需 JSON 解析
（web/ 已有 JSON？實作時查；否則寫最小 parser）。dtype 支援 F32/F16/BF16，
載入時轉 Float（f32）或保留 f16 儲存（見 L3）。bf16→f32 是位元左移 16，
f16→f32 需指數/尾數重組，兩者都要寫對並以 Python 對照驗證。
- **Forward**：embedding 查表 → 30 層（RMSNorm → GQA attention + RoPE →
殘差 → RMSNorm → SwiGLU MLP → 殘差）→ final RMSNorm → lm_head（tied embedding）。
KV cache：每層預配置 K/V buffer，逐 token 追加；prefill 階段整段提示一次算完。
注意 RoPE 為 rotate_half 式（config `rope_interleaved: false`），實作時對照 HF 原始碼語意。
- **Matmul 後端**：介面抽象為「矩陣×向量/矩陣」運算，兩種實作——
純 Lean（sci/tensor/Linalg 或專用 Float Array 迴圈）與 ir 後端
（`matmulAccel`：Mac MPS GPU / Linux CPU C shim）。見 L4。
- **Sampler**：greedy（驗收用）、temperature、top-k、top-p、repetition penalty；
隨機源用 Lib.Rng，種子可指定以便重現。
- **CLI**：`lake exe llm --weights ai/llm/weights --prompt "..." --temp 0.7 --max-tokens 128`；
串流逐 token 輸出；instruct 版支援 chat template（見 L6）。

## 4. 效能估算

每 token 運算量約 2×參數量 ≈ 270 MFLOP（135M 參數，attention 的 ctx 項在短上下文可忽略）。
逐 token 解碼是**記憶體頻寬 bound**：每 token 要把全部權重讀一遍。

| 情境 | 估算 | 依據 |
|---|---|---|
| 純 Lean 迴圈（VM 1.5 核） | 約 0.2–1 tok/s | 純 Lean Float 迴圈約 50–300 MFLOP/s（未實測，估計） |
| ir CPU C shim（VM） | 約 3–10 tok/s | f32 權重 540 MB/token，VM 記憶體頻寬估 5–10 GB/s 為上限 9–18 tok/s，C 迴圈效率再打折 |
| ir CPU C shim（Mac，f16 儲存） | 約 10–30 tok/s | 權重流量減半 270 MB/token，Mac 頻寬較高 |
| Mac MPS GPU | 約 20–60 tok/s（不確定性高） | GPU 頻寬充足，但每 token 約 30 層×7 ≈ 210 次小矩陣 dispatch（576×1536 級），per-call overhead 主導；現有 matmulAccel 有小矩陣退回 CPU 的門檻，需調 |

記憶體：f32 權重 540 MB、f16/bf16 儲存 270 MB；KV cache 每 token
30 層×3 KV head×64 dim×2（K+V）×4 B ≈ 46 KB，ctx 2048 約 92 MB。
VM 6 GB RAM 足夠。

結論：純 Lean 只夠驗證正確性（生成 20 token 要半分鐘以上）；
可展示的速度需要 ir 後端。瓶頸排序：權重流量 > dispatch overhead > 運算。
後續優化選項：f16 儲存 + f32 運算、把一層的 matmul 合併 dispatch、
int8 量化（另案，不在本次範圍）。

## 5. Tokenizer 相容

- SmolLM2/GPT-2/Qwen 都附 `merges.txt` + `vocab.json`（GPT-2 格式）與
`tokenizer.json`（HF fast tokenizer 完整規格）。我們的 byte-level BPE
若支援載入 merges.txt + vocab.json（#9 設計需確認），即可直接用官方詞彙，
不必自己訓練。byte→unicode 映射表（GPT-2 的 bytes_to_unicode）必須一致。
- **Pre-tokenization 是逐 token 一致的關鍵**：HF 用 regex 切分
（GPT-2 pattern：`'s|'t|...|?\p{L}+|?\p{N}+|?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+`），
SmolLM2 的 tokenizer.json 內含其 pattern（實作時讀取確認，可能與 GPT-2 略有不同）。
我們的 #9 手寫切分若與官方 pattern 有任何差異，某些提示的 token 切分就會不同，
greedy 逐 token 對照直接失敗。對策：驗證時先比對「提示的 token id 序列」，
切分不一致就先修 tokenizer，不要懷疑模型。
- 特殊 token：base 版 bos=eos=0；instruct 版 bos=1、eos=2，另有 chat template
（ChatML 式，實作時以 tokenizer_config.json 為準）。base 版適合驗收對照
（無 template 變因），instruct 版適合展示對話。見 L2、L6。

## 6. 驗證計畫

1. **權重下載**：VM 已確認可連 HF。下載 SmolLM2-135M 的
`model.safetensors`（約 270 MB）+ `config.json` + `merges.txt` + `vocab.json`
+ `tokenizer.json` 到 `ai/llm/weights/`。`.gitignore` 現有 `*.bin` 不涵蓋
`.safetensors`，需加 `ai/llm/weights/` 或 `*.safetensors`（實作時一併處理）。
若下載受阻，退路：使用者在 Mac 下載後放進 `ai/llm/weights/`（見 L5）。
2. **Python 參照**：VM 裝 `transformers` + `torch`（CPU 版已有 torch 2.15；
transformers 需另裝，user site + PYTHONPATH）。同權重跑 greedy 生成，
輸出 token id 序列與第一步 logits（top-10 + 數值）。
3. **逐層對照**（除錯用）：第一步 forward 的 embedding 後、第一層後、final norm 後
的向量範數/前幾維與 Python 對照，定位 RoPE/GQA/norm 實作錯誤。
4. **驗收**：3 個固定提示，greedy 生成 32 token，token id 與 Python 完全一致；
溫度取樣只驗格式與連貫性，不比對。

## 7. 實作計畫

| 階段 | 內容 | 產出 |
|---|---|---|
| P1 | SafeTensors reader + bf16/f16 轉換 + config 解析 | 讀出全部 tensor，形狀/統計與 Python safetensors 對照 |
| P2 | Forward（無 KV cache，整段重算）+ greedy | 短提示生成，logits 與 Python 對照 |
| P3 | KV cache + prefill | 速度量測，輸出與 P2 一致 |
| P4 | Sampler + CLI + 串流輸出 | `lake exe llm` 可用 |
| P5 | ir 後端接線（MPS/CPU dispatch）+ 效能調校 | tok/s 報告 |
| P6 | 驗收對照 + 文件（tutorial 新章、roadmap 更新） | 逐 token 一致證明 |

檔案規模估計：SafeTensors ~250 行、Config ~100 行、Model ~450 行、
Sampler ~150 行、Generate+Main ~200 行、測試 ~250 行，合計約 1,400 行。

## 8. 風險

- **下載**：VM 目前可連 HF，但 270 MB 檔案經 proxy 下載未實測；失敗則走 Mac 下載退路。
- **bf16/RoPE/GQA 實作錯誤**：症狀是生成亂碼但不崩潰；靠逐層對照定位，預留除錯時間。
- **速度**：純 Lean 慢到只能驗證；若 ir 後端 dispatch overhead 過高，Mac 展示速度可能不如預期，
需 P5 調門檻或合併 dispatch。
- **Tokenizer 切分差異**：逐 token 一致的最大變因（見第 5 節），先驗 token id 再驗生成。
- **transformers 安裝**：VM 裝 transformers 可能拉一串相依；退路是用 safetensors +
手寫 PyTorch 參照 forward（架構已知，約 100 行 Python），反而更可控。

## 9. 待確認決策

- **L1 模型選擇**：(a) SmolLM2-135M (b) GPT-2 124M（最快跑通、架構過時）
(c) Qwen2.5-0.5B（超出 0.1B 級、中文強、慢 4 倍）
- **L2 Base vs Instruct**：(a) 先 base 驗收、後加 instruct
(b) 直接 instruct（展示好、對照變因多）
- **L3 精度**：(a) 載入轉 f32 運算、f32 儲存（簡單、540 MB）
(b) f16/bf16 儲存 + f32 運算（流量減半、程式複雜些）
- **L4 後端**：(a) 先純 Lean 驗證正確、P5 接 ir 後端
(b) 一開始就走 ir matmulAccel（快、但除錯時分不清模型錯還是後端錯）
- **L5 權重下載**：(a) Muse 在 VM 下載、同步到 Mac weights/
(b) 使用者在 Mac 自行下載放入
- **L6 Chat template 範圍**：(a) 本次只做 base 生成 + 簡單 instruct template 字串組裝
(b) 完整多輪對話 CLI
- **L7 套件形式**：(a) 併入主套件 `ai/llm/` + lean_lib LLM
(b) 獨立子套件（與 ai/lm 同例，require leanai）

## 已確認決策（2026-12-12，使用者確認）

- **L1 模型**：(a) SmolLM2-135M
- **L2**：(a) 先 base 驗收、後加 instruct
- **L3 精度**：(b) f16/bf16 儲存 + f32 運算
- **L4 後端**：(a) 先純 Lean 驗證正確、後接 ir 後端
- **L5 權重下載**：(a) Muse 在 VM 下載、同步到 Mac `ai/llm/weights/`
- **L6 Chat template**：分兩階段，先 (a) base 生成 + 簡單 template 組裝，後 (b) 完整多輪對話 CLI
- **L7 套件形式**：(a) 併入主套件 `ai/llm/` + `lean_lib LLM`
