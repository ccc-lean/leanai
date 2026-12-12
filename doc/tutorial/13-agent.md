# 13 程式助理 agent：讓 LLM 用工具在儲存庫裡做事

- **對應 Python 套件**：Claude Code / opencode（類比對象；agent 本身是純 Lean 實作，不是 Python 套件的包裝）
- **學完能做什麼**：設定 API 金鑰、用互動 REPL 或單次模式讓模型讀寫檔案與執行指令、從自己的 Lean 程式或任何語言（JSON Lines）呼叫同一個代理

## 直覺：LLM 是大腦，工具是手腳，確認機制是煞車

一般的聊天機器人只能「說」。程式助理多了一圈迴路：模型在回覆裡提出「我要執行某個工具」，程式真的去執行、把結果餵回模型，模型再決定下一步，直到給出最終回答。leanai 的 `agent`（在 `model/agent/`）就是這個迴路的 Lean 實作：

```
你的問題 ──► LLM ──► 回覆含工具呼叫？ ──是──► 確認（需要時）──► 執行工具 ──► 結果餵回 LLM ──┐
              ▲                                                                               │
              └───────────────────────────────────────────────────────────────────────────────┘
              └── 否 ──► 最終回答
```

三個設計重點先講清楚，後面全部是細節：

1. **工具只有四個**：`bash`（執行 shell 指令）、`read_file`（讀檔）、`write_file`（寫檔，覆蓋）、`list_dir`（列目錄）。夠完成「看目錄、讀程式、改檔案、跑測試」這類任務。
2. **寫入與執行需要你確認**：`bash` 與 `write_file` 執行前會問你 `(y/N)`；唯讀的 `read_file`、`list_dir` 不問。`-y` 可以略過確認——只在你信任任務範圍時用。
3. **工具協定是純文字**：模型在回覆中輸出一段 ```` ```agent-tool ```` 圍欄（裡面是 JSON）來呼叫工具，不是供應商原生的 function calling。因此模型「聽不聽話」取決於它的指令遵循能力；不夠強的模型可能需要重試或換模型。

HTTPS 連線由 leanai 自己的 web 客戶端處理（TLS 後端是 Rust/rustls），所以執行檔連結前要先建置一次 TLS 後端（見下）。

## 前置步驟：建置 + 設定金鑰

```bash
sh web/tls/build.sh    # TLS 後端，只需建置一次（需要 cargo、cc）
lake build agent
```

供應商目前實測支援兩家，都是 OpenAI 相容的 chat completions API。金鑰只從環境變數讀，**不要寫進程式碼或提交進 git**：

| 供應商 | 金鑰環境變數 | 端點 | 預設模型 |
|---|---|---|---|
| `nvidia` | `NVIDIA_API_KEY` | `https://integrate.api.nvidia.com/v1/chat/completions` | `z-ai/glm-5.3-flash`（推理模型） |
| `minimax` | `MINIMAX_API_KEY` | `https://api.minimax.chat/v1/text/chatcompletion_v2` | `MiniMax-M3` |

```bash
export NVIDIA_API_KEY="你的金鑰"     # 或 MINIMAX_API_KEY
```

選擇供應商的優先順序：命令列 `--provider` > 環境變數 `AGENT_PROVIDER` > 依已設定的金鑰自動選擇（兩個都有時先選 `nvidia`）。模型同理：`--model` > `AGENT_MODEL` > 供應商預設模型。沒有設定任何金鑰、也沒指定供應商時，程式會直接報錯告訴你要設哪個環境變數，不會默默失敗。

> 沒有金鑰也能先驗證離線部分：`lake env lean --run model/agent/tests/Check.lean` 跑供應商表、請求/回應解析、工具呼叫解析與工具執行的離線測試，不需網路。

## 範例一：單次模式

在儲存庫根目錄執行（工具的相對路徑以目前目錄為準）：

```bash
lake exe agent "列出 model/agent/ 目錄裡有哪些檔案"
```

模型大概會呼叫 `list_dir`（唯讀，不問你），拿到清單後整理成回答。換一個需要寫入的任務，就會看到確認提問：

```bash
lake exe agent "在 /tmp 建立 hello.txt，內容寫一行 Lean 很棒"
# 模型提出 write_file 時會出現：  允許 [write_file] {...}？(y/N)
```

回答 `n`（或直接按 Enter）就是拒絕；代理會把「使用者拒絕了」餵回模型，讓它改用其他方式或直接回答，不會硬做。確認自動核准的方式有兩種：旗標 `-y`（或 `--auto`），或環境變數 `AGENT_AUTO_APPROVE=1`：

```bash
lake exe agent --provider minimax -y "跑 model/agent 的離線測試並報告結果"
```

## 範例二：互動 REPL

不給問題參數就進入 REPL，對話歷史會保留（多輪追問不用重講背景）：

```bash
lake exe agent
# agent（nvidia / z-ai/glm-5.3-flash）— 輸入問題開始；/help /reset /exit
```

REPL 指令：`/help` 顯示說明、`/reset` 清除對話歷史、`/exit`（或 `/quit`）結束。其他輸入都當作問題送出。注意：每次請求都送出**完整**對話歷史（沒有上下文壓縮），聊很久之後每回合會越來越慢、也越耗 token，適時 `/reset`。

## 工具一覽

| 工具 | 參數（JSON） | 需要確認 |
|---|---|---|
| `bash` | `{"command": "ls -la"}` | 需要 |
| `read_file` | `{"path": "src/main.py"}` | 不需（唯讀） |
| `write_file` | `{"path": "a.txt", "content": "..."}` | 需要 |
| `list_dir` | `{"path": "."}` | 不需 |

模型呼叫工具的格式（系統提示會教它，你不需要手寫；看懂是為了讀懂過程輸出）：

````
```agent-tool
{"name": "bash", "args": {"command": "ls -la"}}
```
````

規則：每回合最多一次工具呼叫（無平行呼叫、無串流輸出），最多 10 輪工具迴路；工具輸出太長時會先截斷（保留頭尾、中略）再餵回模型，避免塞爆上下文。

## 範例三：從 Lean 程式呼叫（程式化 API）

REPL、單次模式、JSON Lines 都經由 `Agent/Api.lean` 的同一組 API。自己的程式 `import Agent` 後直接呼叫 `Agent.run`：

```lean
import Agent

def main : IO Unit := do
  let p ← Agent.resolveProvider none none   -- 依旗標/環境變數/金鑰決定供應商
  let r ← Agent.run {
    prompt := "列出 model/agent/ 目錄",
    provider := p,
    approve := Agent.approveAll,            -- 允許所有工具（等同 -y）
    onEvent := fun _ => pure () }           -- 進度事件，可省略
  IO.println r.text
  -- 多輪對話：把 r.history 當作下一次 Request.history 傳回去
  let r2 ← Agent.run {
    prompt := "其中哪個檔案定義了工具？",
    provider := p,
    history := r.history,
    approve := Agent.approveAll }
  IO.println r2.text
```

`Request` 的欄位：`prompt`（必填）、`provider`（必填）、`history`（先前回合的完整訊息，預設空）、`maxTurns`（工具迴路上限，預設 10）、`approve`（工具確認回呼，**預設拒絕** `bash`/`write_file`——安全的預設值，要放行必須明寫）、`onEvent`（進度回呼：工具已執行/被拒絕）、`chat`（可替換 LLM 呼叫，測試時塞假模型用）。`Response` 有 `text`（最終回答）、`history`（完整訊息，含 system）、`tools`（本回合所有工具呼叫紀錄：名稱、參數、是否允許、結果）。

自訂確認策略就是換一個 `approve` 函式，例如只允許唯讀以外的 `bash` 但禁止寫檔：

```lean
approve := fun name _args => pure (name == "bash")
```

## 範例四：從任何語言呼叫（JSON Lines）

`--jsonl` 模式從 stdin 讀一行一個 JSON 請求、往 stdout 寫一行一個 JSON 回應，適合當子行程嵌入其他程式：

```bash
printf '%s\n' '{"prompt":"列出 model/agent/ 目錄","auto":true}' | lake exe agent --jsonl
```

請求欄位：`prompt`（必填字串），選填 `provider`、`model`、`auto`（預設 `false`：需要確認的工具一律拒絕，因為 JSON 模式沒有互動提問）、`history`（先前回應的歷史，用於多輪）。回應是 `{"ok": true, "text", "history", "tools"}` 或 `{"ok": false, "error"}`。命令列的 `--provider`/`--model`/`-y` 在此模式作為預設值。

## 常見狀況

- **「未指定供應商」/「請先設定環境變數 …」**：金鑰沒設，或 `--provider` 指定的供應商缺它自己的金鑰。對照上表設定正確的環境變數。
- **「未知 provider」**：目前只支援 `nvidia` 與 `minimax` 兩個名字；其他 OpenAI 相容端點尚不能用設定檔新增（供應商表寫在 `model/agent/Agent/LLM.lean`，要加新供應商需改原始碼）。
- **模型一直不呼叫工具、或格式錯誤**：純文字協定依賴指令遵循。換預設模型試試，或把任務拆小、講得更具體。
- **推理模型只回推理內容**：`max_tokens` 不足時 content 為 null，程式會以明確錯誤回報（不會把推理內容當回答）。
- **連結錯誤提及 `leanweb_tls`**：先跑 `sh web/tls/build.sh` 再 `lake build agent`。

## 常用 API / 指令表

| 需求 | 寫法 |
|---|---|
| 互動 REPL | `lake exe agent`（`/help` `/reset` `/exit`） |
| 單次任務 | `lake exe agent "問題"` |
| 指定供應商/模型 | `--provider nvidia\|minimax`、`--model M`；或 `AGENT_PROVIDER`、`AGENT_MODEL` |
| 自動核准工具 | `-y` / `--auto`，或 `AGENT_AUTO_APPROVE=1` |
| JSON Lines | `lake exe agent --jsonl`（stdin/stdout 一行一請求/回應） |
| Lean 程式呼叫 | `Agent.resolveProvider` + `Agent.run { prompt, provider, approve, ... }` |
| 全部放行 / 預設拒絕 | `Agent.approveAll` / 不寫 `approve`（預設拒絕寫入與執行） |
| 離線測試 | `lake env lean --run model/agent/tests/Check.lean` |

## 練習

1. **唯讀探索**：不加 `-y`，請 agent「讀 `model/agent/Agent/Tools.lean`，說明工具輸出截斷的規則」。觀察它用 `read_file` 且不跳確認。提示：唯讀工具（`read_file`、`list_dir`）永遠不問。
2. **拒絕一次**：請 agent 建立一個檔案，在確認提問時回答 `n`，看它如何改口或改用其他方式。提示：拒絕會被餵回模型，這正是確認機制的設計。
3. **程式化多輪**：寫一支 Lean 程式用 `Agent.run` 問兩個相關問題，第二個帶上第一個的 `r.history`，並用 `onEvent` 印出每次工具呼叫。提示：`Event` 有 `.toolRun name desc result` 與 `.toolDenied name desc` 兩個建構子。

## 下一步

- 上一章：[12 GUI、影像與影音](12-gui-image-ffmpeg.md)
- 下一章：[14 專家系統與符號計算](14-expert-sym.md)——不靠 LLM 的另一種「推理」：規則、貝氏網路與符號微積分
- 指令忘記時查 [附錄速查](appendix-cheatsheet.md)
