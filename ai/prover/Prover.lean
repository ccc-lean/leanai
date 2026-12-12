import Prover.Provider
import Prover.Retrieve
import Prover.WriteBack
import Prover.LLMProver

/-! # prover：LLM 輔助證明 tactic

`llm_prove` 把目前 goal 送給 LLM（Anthropic / OpenAI 相容 / mock），
執行它回傳的 tactic，失敗時把錯誤回餵修正。設定與安全警告見
`Prover.Provider` 與 `Prover.LLMProver`，使用說明見 `ai/prover/README.md`。 -/
