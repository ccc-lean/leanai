import Agent.LLM
import Agent.Tools
import Agent.Cli

/-! # agent：類 Claude Code / opencode 的 AI 程式助理

以 Lean 實作的命令列程式助理：透過 OpenAI 相容的 chat completions API
（NVIDIA、MiniMax）與 LLM 對話，模型可用工具（bash、讀寫檔案、列目錄）
完成儲存庫內的任務。HTTPS 由內嵌的 leanweb 客戶端（rustls）處理。 -/
