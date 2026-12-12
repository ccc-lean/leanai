# agent：類 Claude Code / opencode 的程式助理

[English](README.md) | [繁體中文](README.tw.md)

純 Lean 實作的命令列程式助理：透過 OpenAI 相容的 chat completions API 與 LLM 對話
（HTTPS 由內嵌的 `leanweb/` 客戶端處理，TLS 用 rustls），模型可使用工具——執行 shell 指令、
讀寫檔案、列目錄——在你的儲存庫裡完成任務。

## 供應商（已實測）

| 供應商 | 環境變數 | 端點 | 預設模型 |
|---|---|---|---|
| `nvidia` | `NVIDIA_API_KEY` | `https://integrate.api.nvidia.com/v1/chat/completions` | `z-ai/glm-5.3-flash`（推理模型） |
| `minimax` | `MINIMAX_API_KEY` | `https://api.minimax.chat/v1/text/chatcompletion_v2` | `MiniMax-M3` |

覆蓋方式：`--provider`、`--model`、`AGENT_PROVIDER`、`AGENT_MODEL`。兩個旗標都沒給時，
依已設定的金鑰自動選擇供應商。

## 工具

| 工具 | 參數 | 需要確認 |
|---|---|---|
| `bash` | `{"command": "..."}` | 需要（`-y`／`AGENT_AUTO_APPROVE=1` 略過） |
| `read_file` | `{"path": "..."}` | 不需（唯讀） |
| `write_file` | `{"path": "...", "content": "..."}` | 需要 |
| `list_dir` | `{"path": "."}` | 不需 |

模型在回覆中輸出以下圍欄來呼叫工具：

````
```agent-tool
{"name": "bash", "args": {"command": "ls -la"}}
```
````

代理執行工具、把結果餵回模型，重複（最多 10 輪）直到模型給出不含工具呼叫的最終回答。
工具輸出會先截斷再送回。

## 使用方式

```bash
# 在儲存庫根目錄執行（TLS 後端只需建置一次：sh leanweb/tls/build.sh）
lake build agent

lake exe agent                        # 互動 REPL（/help /reset /exit）
lake exe agent "列出 model/agent/ 目錄裡有哪些檔案"   # 單次模式（仍可使用工具）
lake exe agent --provider minimax -y "..."
```

## 程式化 API

所有前端（REPL、單次模式、JSON Lines）都經由 `Agent/Api.lean` 的同一組 API。

**Lean 呼叫**（`import Agent`）：

```lean
let p ← Agent.resolveProvider none none
let r ← Agent.run {
  prompt := "列出 model/agent/ 目錄",
  provider := p,
  approve := Agent.approveAll,          -- 預設拒絕 bash／write_file
  onEvent := fun _ => pure () }         -- 進度事件，可省略
IO.println r.text
-- 多輪對話：把 r.history 當作下一次 Request.history
```

**任何語言呼叫**（stdin／stdout 的 JSON Lines）：

```bash
printf '%s\n' '{"prompt":"列出 model/agent/ 目錄","auto":true}' | lake exe agent --jsonl
```

每個請求是一行 JSON 物件：`prompt`（必填），選填 `provider`、`model`、`auto`（預設 `false`：需要確認的工具會被拒絕，因為沒有互動提問），以及 `history`（取自先前回應，用於多輪）。每個回應一行：`{"ok": true, "text", "history", "tools"}` 或 `{"ok": false, "error"}`。命令列的 `--provider`／`--model`／`-y` 作為預設值。

## 測試

```bash
# 在儲存庫根目錄執行
lake env lean --run model/agent/tests/Check.lean   # 離線：供應商表、請求/回應解析、工具呼叫解析、工具執行
```

Live API 呼叫請用自己的金鑰手動驗證（`lake exe agent "..."`）；CI 只跑離線測試與 `--help` 冒煙測試。

## 已知限制

- 每回合一次工具呼叫；無平行工具呼叫、無串流輸出。
- 每次請求都送出完整對話歷史（無上下文壓縮）。
- 模型行為取決於供應商的指令遵循能力；`agent-tool` 協定是純文字，模型不夠強時可能需要重試或換模型。
