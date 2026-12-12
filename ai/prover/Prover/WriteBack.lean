import Lean

/-! # 成功證明寫回原始檔

`LLM_PROVER_WRITEBACK=1` 時，`llm_prove` 成功後把檔案中的
`llm_prove` 呼叫替換為找到的 tactic 區塊，證明從此不依賴外部 API
即可重現。預設關閉（只印在 log）。

安全設計：

- opt-in：環境變數明確開啟才寫
- 位置由 tactic syntax 的 span（byte offset）定位，寫入前驗證
  span 內容確實以 `llm_prove` 開頭，且該行在它之前只有空白
  （行首 tactic；`:= by llm_prove` 這種行內寫法不寫回，避免破壞版面）
- 寫入前備份原檔為 `<file>.bak`
- 任何一步失敗（檔案不存在、span 不符、不可寫）只回報、不影響
  已完成的證明 -/

namespace Prover

/-- 純函數：把 `content` 中 byte offset `[start, stop)` 的
`llm_prove` 呼叫替換為 `code`（依原縮排對齊後續行）。
span 內容不符或非行首呼叫時回傳 `none`。 -/
def applyWriteBack (content : String) (start stop : Nat)
    (code : String) : Option String := do
  let bytes := content.toUTF8
  if stop > bytes.size || start ≥ stop then none
  let span := String.fromUTF8! (bytes.extract start stop)
  if !span.startsWith "llm_prove" then none
  -- 找行首：start 之前最後一個 '\n'
  let mut lineStart := 0
  let mut i := 0
  while i < start do
    if bytes[i]! == 10 then lineStart := i + 1
    i := i + 1
  let indentBytes := bytes.extract lineStart start
  let indent := String.fromUTF8! indentBytes
  -- 行首到 llm_prove 之間必須全是空白
  if !indent.all (fun c => c == ' ' || c == '\t') then none
  let codeLines : List String := (code.trimAscii.toString).splitOn "\n"
  let replacement := match codeLines with
    | [] => ""
    | first :: rest =>
      first ++ (rest.map (fun (l : String) =>
        if (l.trimAscii.toString).isEmpty then "\n" else "\n" ++ indent ++ l)).foldl (· ++ ·) ""
  let out := bytes.extract 0 start ++ replacement.toUTF8
    ++ bytes.extract stop bytes.size
  return String.fromUTF8! out

/-- 把成功 tactic 寫回檔案：驗證 span、備份 `.bak`、寫入。
回傳是否成功寫入與說明訊息。 -/
def writeBackToFile (path : String) (start stop : Nat)
    (code : String) : IO (Bool × String) := do
  try
    let content ← IO.FS.readFile path
    match applyWriteBack content start stop code with
    | none =>
      return (false, s!"寫回跳過：{path} 中 span 內容與 llm_prove 不符或非行首呼叫")
    | some newContent =>
      IO.FS.writeFile (path ++ ".bak") content
      IO.FS.writeFile path newContent
      return (true, s!"已把證明寫回 {path}（原檔備份為 {path}.bak）")
  catch e =>
    return (false, s!"寫回失敗（證明本身不受影響）：{e}")

end Prover
