import Lean

/-! # ColabKernel：Colab cell 模式的常駐 Lean kernel 進程

由 `Notebook.Kernel`（client）以子行程啟動，stdin/stdout 行協定
（每行一個 JSON，kernel 回覆加 `%%COLAB_KERNEL%% ` 前綴，讓使用者
`#eval IO.println` 的原始 stdout 能與協定訊息區分）：

- 啟動參數 `--imports Init,Data.DataFrame`：kernel 啟動時以
  `Lean.importModules` 載入的模組集。**import 集在啟動時決定**：
  cell 中途新增 import 時，client 會以擴充後的 import 集重啟 kernel
  並重播已執行 cell（見 `Notebook/Kernel.lean`）。
- 請求 `{"op":"exec","id":N,"source":"..."}`：在同一
  `Frontend.State`（environment + scopes）上增量 elaboration，
  狀態跨 cell 保留（def / namespace / open / set_option）。
  source 中的 `import` 行會被換成空行（行號不變），因為 import
  已在啟動時載入。
- 回覆 `{"op":"result","id":N,"ok":bool,"messages":[...]}`，
  messages 為 `{severity,line,column,data}`，line 為 cell 內
  相對行號（1-based）。
- `{"op":"ping"}` → `{"op":"pong"}`；`{"op":"shutdown"}` 結束。
- 啟動完成先送 `{"op":"ready","imports":[...]}`。

錯誤 cell 不污染 environment：elaboration 錯誤以 message 回報，
environment 只納入成功宣告（Lean frontend 本身的語意）；
若 elaboration 拋出例外，保留執行前的 state 並回報錯誤。 -/

open Lean Elab

private def protoPrefix : String := "%%COLAB_KERNEL%% "

private def sendJson (j : Json) : IO Unit := do
  IO.println (protoPrefix ++ j.compress)
  (← IO.getStdout).flush

private def severityStr : MessageSeverity → String
  | .information => "information"
  | .warning => "warning"
  | .error => "error"

/-- import 行換成空行（保持行號）。 -/
private def stripImports (src : String) : String :=
  "\n".intercalate ((src.splitOn "\n").map fun line =>
    if (line.trimAscii).startsWith "import " then "" else line)

unsafe def main (args : List String) : IO UInt32 := do
  let importsArg := match args with
    | "--imports" :: v :: _ => v
    | _ => "Init"
  let importNames := (importsArg.splitOn ",").filter (!·.isEmpty)
  enableInitializersExecution
  initSearchPath (← findSysroot)
  let imports := importNames.toArray.map fun n =>
    ({ module := n.toName } : Import)
  let env ← importModules imports {} (loadExts := true)
  let stateRef ← IO.mkRef ({
    commandState := Command.mkState env
    parserState := {}
    cmdPos := 0 } : Frontend.State)
  sendJson (Json.mkObj [
    ("op", Json.str "ready"),
    ("imports", Json.arr (importNames.toArray.map Json.str))])
  let stdin ← IO.getStdin
  repeat
    let line ← stdin.getLine
    if line.isEmpty then break  -- EOF：client 已結束
    let line := line.trimAscii.toString
    if line.isEmpty then continue
    match Json.parse line with
    | .error e =>
      sendJson (Json.mkObj [("op", Json.str "error"),
        ("data", Json.str s!"協定 JSON 解析失敗：{e}")])
    | .ok j =>
      let op := match (j.getObjVal? "op").toOption with
        | some (.str s) => s | _ => ""
      match op with
      | "ping" => sendJson (Json.mkObj [("op", Json.str "pong")])
      | "shutdown" => break
      | "exec" =>
        let id := ((j.getObjVal? "id").toOption.bind (·.getNat?.toOption)).getD 0
        let source := match (j.getObjVal? "source").toOption with
          | some (.str s) => s | _ => ""
        let st ← stateRef.get
        try
          let ictx := Parser.mkInputContext (stripImports source) "<cell>"
          let st' ← IO.processCommands ictx {}
            { st.commandState with messages := {} }
          stateRef.set st'
          let mut msgs : Array Json := #[]
          let mut ok := true
          for m in st'.commandState.messages.toList do
            if m.severity == .error then ok := false
            msgs := msgs.push (Json.mkObj [
              ("severity", Json.str (severityStr m.severity)),
              ("line", toJson m.pos.line),
              ("column", toJson m.pos.column),
              ("data", Json.str (← m.data.toString))])
          sendJson (Json.mkObj [
            ("op", Json.str "result"), ("id", toJson id),
            ("ok", Json.bool ok), ("messages", Json.arr msgs)])
        catch e =>
          -- 保留執行前 state，environment 不被半成品污染。
          sendJson (Json.mkObj [
            ("op", Json.str "result"), ("id", toJson id),
            ("ok", Json.bool false),
            ("messages", Json.arr #[Json.mkObj [
              ("severity", Json.str "error"), ("line", toJson 1),
              ("column", toJson 0),
              ("data", Json.str s!"kernel 例外（state 已保留）：{e}")]])])
      | _ =>
        sendJson (Json.mkObj [("op", Json.str "error"),
          ("data", Json.str s!"未知 op：{op}")])
  return 0
