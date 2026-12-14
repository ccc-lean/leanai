/-! # Cli.Repl — 交談式命令列（REPL）框架

提供讀取—求值—列印迴圈的骨架：自訂提示符與橫幅、多行輸入區塊（`:{ ... :}`）、
內建指令（`:help`、`:history`、`:load <檔案>`、`:reset`、`:q`）與輸入歷史。
求值步驟 `eval` 與狀態重置 `reset` 由使用者注入，狀態型別 `σ` 自由選擇；
`eval` 收到的是單行輸入或整個多行區塊，自行印出輸出並回傳新狀態。

`Cli.LeanRepl`（util/cli/Cli/LeanRepl.lean）以此框架實作交談式 Lean 環境。 -/

namespace Cli

/-- REPL 設定：狀態型別 `σ`。 -/
structure Repl (σ : Type) where
  /-- 主提示符 -/
  prompt : String := "repl> "
  /-- 多行接續提示符 -/
  contPrompt : String := "...> "
  /-- 啟動時顯示的橫幅 -/
  banner : List String := []
  /-- 離開時顯示的訊息 -/
  bye : String := ""
  /-- 求值輸入（單行或 `:{ ... :}` 區塊）；自行印出輸出；
      回傳新狀態，`none` 表示沿用原狀態（例如指令失敗）。 -/
  eval : String → σ → IO (Option σ)
  /-- 重置狀態 -/
  reset : IO σ

/-- 內建指令說明。 -/
def Repl.helpText : String :=
  "內建指令：\n" ++
  "  :help            顯示此說明\n" ++
  "  :history         顯示輸入歷史\n" ++
  "  :load <檔案>     讀入檔案內容並求值\n" ++
  "  :reset           重置狀態\n" ++
  "  :{ ... :}        多行輸入區塊\n" ++
  "  :q（:quit）      離開"

/-- 求值輸入；求值器丟出例外時印出並保留原狀態。 -/
private def Repl.evalOrKeep (r : Repl σ) (input : String) (st : σ) : IO σ := do
  let res ←
    try
      r.eval input st
    catch e =>
      IO.eprintln s!"內部錯誤：{e}"
      pure none
  match res with
  | some st' => pure st'
  | none => pure st

/-- 主迴圈：印提示符、讀一行、分派內建指令或求值。
    `buf` 為 `some` 表示正在收集多行區塊。 -/
private partial def Repl.loop (r : Repl σ) (stdin : IO.FS.Stream) (st : σ)
    (history : Array String) (buf : Option String) : IO Unit := do
  IO.print (if buf.isSome then r.contPrompt else r.prompt)
  (← IO.getStdout).flush
  let raw ← stdin.getLine
  if raw.isEmpty then
    -- EOF（Ctrl-D）
    if r.bye.isEmpty then IO.println "" else IO.println r.bye
    return
  let line := raw.trimAsciiEnd.toString
  match buf with
  | some acc =>
    if line == ":}" then
      let st ← r.evalOrKeep acc st
      r.loop stdin st history none
    else
      r.loop stdin st history (some (if acc.isEmpty then line else acc ++ "\n" ++ line))
  | none =>
    if line.isEmpty then
      r.loop stdin st history none
    else if line == ":q" || line == ":quit" || line == ":exit" then
      if r.bye.isEmpty then pure () else IO.println r.bye
    else if line == ":reset" then
      let st ← r.reset
      r.loop stdin st history none
    else if line == ":help" then
      IO.println Repl.helpText
      r.loop stdin st history none
    else if line == ":history" then
      for i in [0:history.size] do
        IO.println s!"{i + 1}: {history[i]!}"
      r.loop stdin st history none
    else if line == ":{" then
      r.loop stdin st history (some "")
    else if (":load ").isPrefixOf line then
      let path := (line.drop 6).trimAscii.toString
      if path.isEmpty then
        IO.eprintln "用法：:load <檔案路徑>"
        r.loop stdin st history none
      else
        let content? ← (try (some <$> IO.FS.readFile path) catch _ => pure none)
        match content? with
        | none =>
          IO.eprintln s!"無法讀取檔案：{path}"
          r.loop stdin st history none
        | some c =>
          let st ← r.evalOrKeep c st
          r.loop stdin st (history.push line) none
    else
      let st ← r.evalOrKeep line st
      r.loop stdin st (history.push line) none

/-- 執行 REPL：印橫幅、以 `stdin` 進入主迴圈。 -/
def Repl.run (r : Repl σ) (stdin : IO.FS.Stream) (init : σ) : IO Unit := do
  r.banner.forM IO.println
  r.loop stdin init #[] none

/-- 以標準輸入執行 REPL。 -/
def Repl.main (r : Repl σ) (init : σ) : IO Unit := do
  r.run (← IO.getStdin) init

end Cli
