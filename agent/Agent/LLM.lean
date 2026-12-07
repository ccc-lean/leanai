import LeanWeb
import Lean.Data.Json

/-! # LLM 供應商客戶端（OpenAI 相容的 chat completions）

- `nvidia`：`https://integrate.api.nvidia.com/v1/chat/completions`（實測模型 `z-ai/glm-5.3-flash`，推理模型）
- `minimax`：`https://api.minimax.chat/v1/text/chatcompletion_v2`（實測模型 `MiniMax-M3`）

兩者回應皆為 `choices[0].message.content`；推理模型在 max_tokens 不足時 content 為
null（只有 reasoning_content），會以清楚的錯誤回報。 -/

namespace Agent
open Lean LeanWeb

/-- 對話訊息。 -/
structure ChatMsg where
  role : String     -- system / user / assistant
  content : String

/-- LLM 供應商設定。 -/
structure Provider where
  name : String
  url : String      -- 完整 chat completions endpoint
  model : String
  keyEnv : String   -- API 金鑰的環境變數名

/-- NVIDIA（build.nvidia.com，OpenAI 相容）。 -/
def Provider.nvidia : Provider :=
  { name := "nvidia",
    url := "https://integrate.api.nvidia.com/v1/chat/completions",
    model := "z-ai/glm-5.3-flash",
    keyEnv := "NVIDIA_API_KEY" }

/-- MiniMax（`/v1/text/chatcompletion_v2`）。 -/
def Provider.minimax : Provider :=
  { name := "minimax",
    url := "https://api.minimax.chat/v1/text/chatcompletion_v2",
    model := "MiniMax-M3",
    keyEnv := "MINIMAX_API_KEY" }

def Provider.ofName? : String → Option Provider
  | "nvidia" => some Provider.nvidia
  | "minimax" => some Provider.minimax
  | _ => none

/-- 由 `--provider` 參數、`AGENT_PROVIDER` 環境變數，或已設定的金鑰自動選擇供應商。 -/
def resolveProvider (provArg modelArg : Option String) : IO Provider := do
  let envProv ← IO.getEnv "AGENT_PROVIDER"
  let hasNvidia := (← IO.getEnv "NVIDIA_API_KEY").isSome
  let hasMinimax := (← IO.getEnv "MINIMAX_API_KEY").isSome
  let name? :=
    match provArg with
    | some s => some s
    | none => match envProv with
      | some s => some s
      | none => if hasNvidia then some "nvidia"
                else if hasMinimax then some "minimax"
                else none
  match name? with
  | none =>
    throw (IO.userError "未指定供應商。請設定 NVIDIA_API_KEY 或 MINIMAX_API_KEY，或用 --provider nvidia|minimax")
  | some n =>
    let base ← match Provider.ofName? n with
      | some p => pure p
      | none => throw (IO.userError s!"未知 provider '{n}'（可用：nvidia、minimax）")
    let key? ← IO.getEnv base.keyEnv
    if key?.isNone then
      throw (IO.userError s!"請先設定環境變數 {base.keyEnv}（{n} 的 API 金鑰）")
    let envModel ← IO.getEnv "AGENT_MODEL"
    let model := modelArg.orElse (fun _ => envModel) |>.getD base.model
    pure { base with model }

/-- 組出 chat completions 的請求主體。 -/
def chatJson (p : Provider) (msgs : Array ChatMsg) (maxTokens : Nat := 4096) : Json :=
  Json.mkObj [
    ("model", toJson p.model),
    ("messages", Json.arr (msgs.map fun m => Json.mkObj [("role", toJson m.role), ("content", toJson m.content)])),
    ("max_tokens", toJson maxTokens),
    ("temperature", toJson (0 : Nat))]

/-- 從回應 JSON 取出助理文字；處理推理模型（content 為 null）與兩家的錯誤格式。 -/
def extractContent (j : Json) : Except String String := do
  match (j.getObjVal? "choices").toOption with
  | some (.arr arr) =>
    if arr.size == 0 then throw "回應的 choices 為空"
    let msg ← arr[0]!.getObjVal? "message"
    match (msg.getObjVal? "content").toOption with
    | some (.str s) => pure s
    | _ =>
      match (msg.getObjVal? "reasoning_content").toOption with
      | some (.str r) =>
        throw s!"模型只產生推理內容（{r.length} 字元）而未輸出回答；請提高 max_tokens"
      | _ => throw s!"無法解析回應內容：{(Json.compress j).take 200}"
  | _ =>
    -- MiniMax 錯誤格式：{"base_resp": {"status_code", "status_msg"}}
    match (j.getObjVal? "base_resp").toOption with
    | some br =>
      let msgStr := match (br.getObjVal? "status_msg").toOption with
        | some (.str s) => s | _ => ""
      throw s!"API 錯誤：{msgStr}"
    | none =>
      match (j.getObjVal? "error").toOption with
      | some e => throw s!"API 錯誤：{(Json.compress e).take 300}"
      | none => throw s!"無法解析回應：{(Json.compress j).take 300}"

/-- 呼叫 chat completions，回傳助理文字。 -/
def chatComplete (p : Provider) (msgs : Array ChatMsg) (maxTokens : Nat := 4096) : IO String := do
  let some key ← IO.getEnv p.keyEnv
    | throw (IO.userError s!"請先設定環境變數 {p.keyEnv}")
  let body := Json.compress (chatJson p msgs maxTokens)
  let opts : LeanWeb.Client.Options :=
    { timeoutMs := 240000,
      headers := #[("authorization", s!"Bearer {key}"), ("content-type", "application/json")] }
  let r ← LeanWeb.Client.post p.url body.toUTF8 opts
  unless r.status == 200 do
    throw (IO.userError s!"{p.name} HTTP {r.status}：{r.text.take 300}")
  match Json.parse r.text with
  | .error e => throw (IO.userError s!"回應不是合法 JSON：{e}")
  | .ok j =>
    match extractContent j with
    | .ok s => pure s
    | .error e => throw (IO.userError e)

end Agent
