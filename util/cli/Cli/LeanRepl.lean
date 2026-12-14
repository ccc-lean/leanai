import Lean
import Cli.Repl

/-! # Cli.LeanRepl — 交談式 Lean 環境

以 `Cli.Repl` 框架驅動 Lean 前端（`importModules` 載入環境 +
`IO.processCommands` 逐段求值）：宣告、`#eval`、`namespace`/`open` 等
所有指令都可交談式輸入，環境與作用域跨行保留。

內建 REPL 指令之外另支援：

* `:import <模組>` — 重新載入環境並加入匯入（如 `:import Lean`、`:import Tensor`）
* `:reset` — 回到初始環境

直接執行建置產物時會自動把 `.lake/build/lib/lean` 加入模組搜尋路徑。 -/

namespace Cli

open Lean Elab

/-- 啟用模組初始器（unsafe；以 implemented_by 橋接給安全碼呼叫）。
    `importModules (loadExts := true)` 的前置需求。 -/
unsafe def enableInitializersUnsafe : IO Unit := enableInitializersExecution

@[implemented_by enableInitializersUnsafe]
def enableInitializers : IO Unit := pure ()

/-- 載入環境：系統模組 + `LEAN_PATH` + 專案建置目錄（若存在）。
    `loadExts := true` 載入環境擴充（屬性、instance 索引等），
    缺了它 instance 解析會全部失效。 -/
def loadEnv (imports : Array Import := #[{ module := `Init }]) : IO Environment := do
  enableInitializers
  let projLib : SearchPath :=
    if ← System.FilePath.isDir ".lake/build/lib/lean" then [".lake/build/lib/lean"] else []
  initSearchPath (← findSysroot) projLib
  importModules imports {} (loadExts := true)

/-- 交談式 Lean 的狀態：指令狀態（環境、作用域）與已匯入模組。 -/
structure LeanReplState where
  cmdState : Command.State
  imports : Array Import

/-- 在既有指令狀態上執行一段輸入：印出訊息（`#eval` 輸出、錯誤等），
    回傳保留環境與作用域（但清空訊息）的新狀態。 -/
def runInput (st : Command.State) (input : String) : IO Command.State := do
  let inputCtx := Parser.mkInputContext input "<repl>"
  let s ← IO.processCommands inputCtx {} st
  for msg in s.commandState.messages.toList do
    IO.print (← msg.toString)
  return { s.commandState with messages := {} }

/-- 處理 `:import <模組>`：重載環境並加入新匯入。 -/
private def doImport (modStr : String) (st : LeanReplState) :
    IO (Option LeanReplState) := do
  let mod := modStr.trimAscii.toString
  if mod.isEmpty then
    IO.eprintln "用法：:import <模組名>（例如 :import Lean）"
    return none
  let newImports := st.imports.push { module := mod.toName }
  let env ← loadEnv newImports
  IO.println s!"已匯入 {mod}（環境重載，先前定義已清空）"
  return some { cmdState := Command.mkState env {} {}, imports := newImports }

/-- 交談式 Lean REPL 設定。 -/
def leanRepl (imports : Array Import := #[{ module := `Init }]) :
    IO (Repl LeanReplState) := do
  pure {
    prompt := "lean> "
    contPrompt := "...> "
    banner := ["Lean 交談式環境（同一狀態逐行求值）",
               "  :{ … :} 多行輸入、:import <模組> 匯入、:reset 重置、:q 離開"]
    reset := do
      let env ← loadEnv imports
      pure { cmdState := Command.mkState env {} {}, imports }
    eval := fun input st => do
      let trimmed := input.trimAscii.toString
      if (":import ").isPrefixOf trimmed then
        doImport (trimmed.drop 8).trimAscii.toString st
      else if trimmed == ":import" then
        IO.eprintln "用法：:import <模組名>（例如 :import Lean）"
        pure none
      else
        let cmdState ← runInput st.cmdState input
        pure (some { st with cmdState })
  }

/-- 交談式 Lean REPL 主程式進入點。 -/
def leanReplMain (imports : Array Import := #[{ module := `Init }]) : IO Unit := do
  let r ← leanRepl imports
  let env ← loadEnv imports
  r.main { cmdState := Command.mkState env {} {}, imports }

end Cli
