import Agent.LLM

/-! # LLM 供應商設定（給 `llm_prove` tactic 用）

直接重用 `ai/agent` 的 `Agent.Provider` 與 `Agent.chatComplete` 傳輸
（OpenAI 相容 chat completions，HTTPS 經 `web/` 的 TLS shim）：

- preset：nvidia、minimax、openai、anthropic、gemini、deepseek、
  qwen、moonshot、zhipu、xai、mistral、groq、together、openrouter、
  siliconflow、ollama（別名 google/kimi/glm/grok/aliyun/claude 亦可），
  以及 `custom`（`AGENT_BASE_URL`/`AGENT_MODEL`/`AGENT_API_KEY_ENV`）
- `mock`：離線假回應佇列（測試用，不需金鑰與網路）

環境變數：

- `LLM_PROVER_PROVIDER`：preset 名稱 | `custom` | `mock`
  （未設定時比照 `Agent.resolveProvider`：看 `AGENT_PROVIDER`，
  再依已存在的金鑰自動選擇）
- `LLM_PROVER_MODEL`：模型覆寫（其次 `AGENT_MODEL`，再其次 provider 預設）
- `LLM_PROVER_BASE_URL`：endpoint URL 覆寫（proxy / 相容服務 / 本地測試）
- `LLM_PROVER_MAX_TOKENS`：回應 token 上限（預設 2000）
- `LLM_PROVER_TOPK`：檢索進 prompt 的相關定理數（預設 12，0 = 停用）
- `LLM_PROVER_WRITEBACK`：`1`/`true` 時成功證明自動寫回原始檔
  （備份 `.bak`；見 `Prover.WriteBack`）
- `LLM_PROVER_MOCK`：mock 回應，以 `%%%` 分隔多則
- `LLM_PROVER_MOCK_FILE`：mock 回應檔案（格式同上）

注意：真實 API 呼叫走 `web/` TLS FFI，tactic 在 elaborator 中執行時
需要該原生函式庫可被載入（先 `sh web/tls/build.sh`；若 `lean` 程序
找不到 FFI 符號，見 `ai/prover/README.md` 的說明）。mock 不受影響。
金鑰由 `Agent.chatComplete` 從環境變數讀取，不會被記錄或印出。 -/

namespace Prover

/-- 已解析的供應商設定：真實 provider 或 mock。 -/
structure Config where
  /-- `none` 表示 mock provider。 -/
  provider : Option Agent.Provider
  maxTokens : Nat := 2000
  /-- 檢索進 prompt 的相關定理數（`LLM_PROVER_TOPK`，0 = 停用）。 -/
  topK : Nat := 12
  /-- 成功後是否把 tactic 寫回原始檔（`LLM_PROVER_WRITEBACK=1`）。 -/
  writeBack : Bool := false

/-- 是否為 mock provider。 -/
def Config.isMock (cfg : Config) : Bool := cfg.provider.isNone

private def getEnvNat (name : String) (default : Nat) : IO Nat := do
  match ← IO.getEnv name with
  | some s => pure (s.toNat?.getD default)
  | none => pure default

/-- 套用模型與 endpoint 的環境變數覆寫。 -/
private def applyOverrides (p : Agent.Provider) : IO Agent.Provider := do
  let model ← match ← IO.getEnv "LLM_PROVER_MODEL" with
    | some m => pure m
    | none => pure ((← IO.getEnv "AGENT_MODEL").getD p.model)
  let url := (← IO.getEnv "LLM_PROVER_BASE_URL").getD p.url
  pure { p with model, url }

/-- 從環境變數解析供應商設定；設定不完整時拋出可操作的錯誤訊息。 -/
def resolveConfig : IO Config := do
  let maxTokens ← getEnvNat "LLM_PROVER_MAX_TOKENS" 2000
  let topK ← getEnvNat "LLM_PROVER_TOPK" 12
  let writeBack := match ← IO.getEnv "LLM_PROVER_WRITEBACK" with
    | some v => v == "1" || v.toLower == "true"
    | none => false
  match ← IO.getEnv "LLM_PROVER_PROVIDER" with
  | some "mock" => pure { provider := none, maxTokens, topK, writeBack }
  | some name =>
    let base ← if name == "custom" then Agent.Provider.customFromEnv
      else match Agent.Provider.ofName? name with
        | some p => pure p
        | none => throw (IO.userError
            s!"LLM_PROVER_PROVIDER='{name}' 無效（可用：{Agent.Provider.names}、mock）")
    if !base.keyEnv.isEmpty && (← IO.getEnv base.keyEnv).isNone then
      throw (IO.userError s!"llm_prove：請先設定環境變數 {base.keyEnv}（{name} 的 API 金鑰）")
    pure { provider := some (← applyOverrides base), maxTokens, topK, writeBack }
  | none =>
    -- 比照 Agent.resolveProvider 的自動選擇（AGENT_PROVIDER / 已有金鑰），
    -- 模型覆寫優先序：LLM_PROVER_MODEL > AGENT_MODEL > provider 預設
    let modelArg ← IO.getEnv "LLM_PROVER_MODEL"
    try
      let p ← Agent.resolveProvider none modelArg
      pure { provider := some (← applyOverrides p), maxTokens, topK, writeBack }
    catch e =>
      throw (IO.userError
        s!"llm_prove：{e}\n或設定 LLM_PROVER_PROVIDER=mock 使用離線假回應。")

/-! ## Mock provider（離線測試）

回應佇列在第一次呼叫時由 `LLM_PROVER_MOCK` 或 `LLM_PROVER_MOCK_FILE`
載入（以 `%%%` 分隔），之後依序取出。佇列狀態存在 elaborator 程序內，
同一個檔案中的多個 `llm_prove` 依序消耗。 -/

/-- mock 回應佇列（`none` 表示尚未載入）。 -/
initialize mockQueue : IO.Ref (Option (List String)) ← IO.mkRef none

private def splitMock (s : String) : List String :=
  (s.splitOn "%%%").map (fun t => t.trimAscii.toString)
    |>.filter (fun t => !t.isEmpty)

/-- 取出下一則 mock 回應。 -/
def askMock : IO String := do
  let q ← match ← mockQueue.get with
    | some q => pure q
    | none =>
      let q ← match ← IO.getEnv "LLM_PROVER_MOCK" with
        | some s => pure (splitMock s)
        | none => match ← IO.getEnv "LLM_PROVER_MOCK_FILE" with
          | some path => pure (splitMock (← IO.FS.readFile path))
          | none => throw (IO.userError
            "llm_prove mock provider：請設定 LLM_PROVER_MOCK 或 LLM_PROVER_MOCK_FILE")
      mockQueue.set (some q)
      pure q
  match q with
  | [] => throw (IO.userError "llm_prove mock provider：假回應佇列已用完")
  | r :: rest =>
    mockQueue.set (some rest)
    pure r

/-- 向供應商提問，回傳模型文字。
真實 provider 走 `Agent.chatComplete`（金鑰由它從環境變數讀取）。 -/
def ask (cfg : Config) (system user : String) : IO String := do
  match cfg.provider with
  | none => askMock
  | some p =>
    Agent.chatComplete p
      #[⟨"system", system⟩, ⟨"user", user⟩] cfg.maxTokens

end Prover
