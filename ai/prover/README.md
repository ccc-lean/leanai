# prover：LLM 輔助證明 tactic

`llm_prove` 把目前 goal（含 local context）送給 LLM，執行它回傳的
tactic 序列；失敗時還原狀態、把錯誤訊息回餵給 LLM 修正，直到成功
或達輪數上限。成功時會印出所用的 tactic，方便你把它固化進證明裡
（建議固化：證明不該依賴外部 API 才能重現）。

```lean
import Prover

example (p q : Prop) (hp : p) (hq : q) : p ∧ q := by
  llm_prove          -- 最多 3 輪
example (a b : Nat) : a + b = b + a := by
  llm_prove 5        -- 最多 5 輪
```

## 設定（環境變數）

供應商直接重用 `ai/agent` 的 `Agent.Provider` 與
`Agent.chatComplete`（OpenAI 相容 chat completions）：

| 變數 | 說明 |
|---|---|
| （各 provider 金鑰） | 見 `ai/agent/README.md` 的 provider 表（nvidia/minimax/openai/anthropic/gemini/deepseek/qwen/moonshot/zhipu/xai/mistral/groq/together/openrouter/siliconflow/ollama/custom） |
| `LLM_PROVER_PROVIDER` | preset 名稱（含別名 google/kimi/glm/grok/aliyun/claude）\| `custom` \| `mock`（未設定時依已有金鑰自動選擇） |
| `LLM_PROVER_MODEL` | 模型覆寫（其次 `AGENT_MODEL`） |
| `LLM_PROVER_BASE_URL` | endpoint URL 覆寫（proxy / 相容服務 / 本地測試） |
| `LLM_PROVER_MAX_TOKENS` | 回應 token 上限（預設 2000） |
| `LLM_PROVER_MOCK` / `LLM_PROVER_MOCK_FILE` | mock 回應佇列（`%%%` 分隔，離線測試用） |
| `LLM_PROVER_TOPK` | 檢索進 prompt 的相關定理數（預設 12，0 = 停用） |
| `LLM_PROVER_WRITEBACK` | `1` 時成功證明自動寫回原始檔（備份 `.bak`） |

真實 API 呼叫走 `web/` 的 TLS FFI（rustls shim）。tactic 在
elaborator 中執行，先建好原生函式庫：

```bash
sh web/tls/build.sh
```

若 `lake env lean` 執行時找不到 TLS FFI 符號，用
`lake env lean --load-dynlib=<shim 路徑> ...` 載入（路徑見
`web/tls/build/`），或改用 mock 驗證管線。金鑰由
`Agent.chatComplete` 從環境變數讀取，不會被記錄。

## 範例與測試

```bash
# 真實 API
NVIDIA_API_KEY=... lake env lean ai/prover/examples/Examples.lean
# 或 MINIMAX_API_KEY=... ...

# 離線 mock（不需金鑰/網路）
LLM_PROVER_PROVIDER=mock \
LLM_PROVER_MOCK_FILE=ai/prover/examples/mock-responses.txt \
lake env lean ai/prover/examples/Examples.lean

# 測試：成功 / 失敗修正 / 禁止字拒絕 / 未證完回溯 + 純函數檢查
LLM_PROVER_PROVIDER=mock \
LLM_PROVER_MOCK_FILE=ai/prover/tests/mock-responses.txt \
lake env lean ai/prover/tests/ProverCheck.lean
```

`examples/` 與 `tests/` 不在 `Prover` lib 建置範圍內，
`lake build` 不需要金鑰。

## 定理檢索

每輪 prompt 除 goal 外，還附上從目前環境（所有已 import 的
theorem）檢索到的 top-k 相關定理（名稱+陳述）。評分：goal 常數
重疊 ×10 + 名稱 token ×4 + 陳述 token ×1（`Prover.Retrieve`，
純評分函數可測）。import lean-minilib 時，minilib 的定理自然
成為檢索語料——例如 Bertrand 型 goal 的 top-12 會撈到
`Minilib.NumberTheory.bertrand`（實測排第 4）。

## 成功證明寫回

`LLM_PROVER_WRITEBACK=1` 時，成功後把檔案中的 `llm_prove`
呼叫（須為行首 tactic）替換為找到的 tactic 區塊，縮排對齊，
原檔備份為 `.bak`。span 驗證不符或寫入失敗只警告、不影響證明。
預設關閉。

## lean-minilib 題庫範例

`examples/minilib/` 是獨立 package（相對路徑同時 require
leanai 與 sibling 的 lean-minilib，Mac/VM 佈局相同），
leanai 預設 build 不依賴 minilib 存在：

```bash
cd ai/prover/examples/minilib
LLM_PROVER_PROVIDER=mock LLM_PROVER_MOCK_FILE=mock-responses.txt \
  lake env lean MinilibExamples.lean
# 真實 API：NVIDIA_API_KEY=... lake env lean MinilibExamples.lean
```

## 安全警告

LLM 產生的 tactic 會在 elaborator 中以你的權限執行。禁止關鍵字檢查
（`sorry`、`admit`、`axiom`、`native_decide`、`sorryAx`、
`ofReduceBool`、`run_tac`、`unsafe` 等，完整清單見
`Prover.forbiddenIdents`）只是防呆，**不是沙箱**——tactic 理論上
能做任意 IO。只在你信任模型與 endpoint 時使用，並檢查印出的 tactic。
