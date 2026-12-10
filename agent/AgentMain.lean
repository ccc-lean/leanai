import Agent.LLM
import Agent.Tools
import Agent.Cli

/-! # agent：類 Claude Code / opencode 的程式助理執行檔

用法（在儲存庫根目錄執行）：

- `lake exe agent`                        互動 REPL
- `lake exe agent "幫我列出本目錄"`        單次模式（仍可使用工具）
- `lake exe agent --provider minimax ...` 指定供應商
- `--model M` 覆蓋模型、`-y`／`AGENT_AUTO_APPROVE=1` 自動核准工具、`--help`

供應商與模型（已實測）：
- `nvidia`：`NVIDIA_API_KEY`，模型 `z-ai/glm-5.3-flash`（推理模型）
- `minimax`：`MINIMAX_API_KEY`，模型 `MiniMax-M3`
- 可用 `AGENT_PROVIDER`／`AGENT_MODEL` 環境變數覆蓋預設值

工具：`bash`、`read_file`、`write_file`、`list_dir`；寫入與執行指令需確認（`-y` 略過）。 -/

def usage : String :=
  "用法：lake exe agent [選項] [問題]\n" ++
  "  --provider nvidia|minimax  指定供應商（預設依已設定的金鑰自動選擇）\n" ++
  "  --model M                  覆蓋模型（也可用 AGENT_MODEL）\n" ++
  "  -y, --auto                 自動核准工具呼叫（也可用 AGENT_AUTO_APPROVE=1）\n" ++
  "  --jsonl                    JSON Lines 協定：stdin 每行一個請求，stdout 每行一個回應\n" ++
  "  --help                     顯示本說明\n" ++
  "無問題參數時進入互動 REPL（/help /reset /exit）。"

def main (args : List String) : IO Unit := do
  let mut prov : Option String := none
  let mut model : Option String := none
  let mut auto := false
  let mut jsonl := false
  let mut rest : Array String := #[]
  let mut it := args
  while !it.isEmpty do
    match it.head! with
    | "--provider" => prov := it.getD 1 ""; it := it.drop 2
    | "--model" => model := it.getD 1 ""; it := it.drop 2
    | "-y" | "--auto" => auto := true; it := it.drop 1
    | "--jsonl" => jsonl := true; it := it.drop 1
    | "--help" | "-h" => IO.println usage; return
    | a => rest := rest.push a; it := it.drop 1
  let autoEff := auto || ((← IO.getEnv "AGENT_AUTO_APPROVE").getD "" == "1")
  let provArg := if prov == some "" then none else prov
  let modelArg := if model == some "" then none else model
  if jsonl then
    -- 每個請求可自帶 provider／model／auto；這裡的旗標作為預設值
    Agent.jsonlLoop provArg modelArg autoEff
    return
  let p ← Agent.resolveProvider provArg modelArg
  if rest.isEmpty then
    Agent.repl p autoEff
  else
    Agent.oneShot p autoEff (String.intercalate " " rest.toList)
