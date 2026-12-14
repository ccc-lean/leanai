import Cli.LeanRepl

open Cli Lean

/-- 交談式 Lean REPL：即時輸入 Lean 指令並在同一狀態上求值。
    啟動時可用 `--module <名稱>` 預先匯入模組（可重複）。 -/
def main (args : List String) : IO Unit := do
  -- 簡易解析：--module <名稱>（可重複）
  let rec gather (mods : List String) : List String → IO (Array Import)
    | [] => pure (mods.toArray.map fun m => ({ module := m.toName } : Import))
    | "--module" :: m :: rest => gather (mods ++ [m]) rest
    | _ :: rest => gather mods rest
  let imports ← gather [] args
  leanReplMain (if imports.isEmpty then #[{ module := `Init }] else imports)
