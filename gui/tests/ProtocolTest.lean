import GUI
import Cli

/-- 協定解析與跳脫的單元測試（不需要視窗）。 -/
initialize checkRows : IO.Ref (Array (String × Bool)) ← IO.mkRef #[]

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"} {name}"
  checkRows.modify (·.push (name, ok))
  return ok

def spec : Cli.Command where
  name := "guiprotocoltest"
  help := "GUI 協定解析與跳脫的單元測試（不需要視窗）"
  version := some "1.9.0"

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun _ => do
    let results ← [
      check "command and argument split on tab" (GUI.parseMessage "greet\tAnn" == ("greet", "Ann")),
      check "command without argument" (GUI.parseMessage "inc" == ("inc", "")),
      check "tabs inside the argument are preserved" (GUI.parseMessage "x\ta\tb" == ("x", "a\tb")),
      check "jsString escapes quotes and backslashes" (GUI.jsString "it's \\ ok" == "'it\\'s \\\\ ok'"),
      check "jsString escapes newlines" (GUI.jsString "a\nb" == "'a\\nb'")
    ].mapM id
    let failed := results.filter (!·) |>.length
    let rows ← checkRows.get
    Cli.Rich.Table.print
      { headers := ["result", "check"], title := some "test results",
        rows := rows.toList.map fun (n, ok) => [if ok then "PASS" else "FAIL", n] }
    IO.println s!"{results.length} checks, {failed} failed"
    return (if failed == 0 then 0 else 1)
