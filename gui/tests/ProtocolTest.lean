import GUI

/-- 協定解析與跳脫的單元測試（不需要視窗）。 -/
def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"} {name}"
  return ok

def main : IO UInt32 := do
  let results ← [
    check "command and argument split on tab" (GUI.parseMessage "greet\tAnn" == ("greet", "Ann")),
    check "command without argument" (GUI.parseMessage "inc" == ("inc", "")),
    check "tabs inside the argument are preserved" (GUI.parseMessage "x\ta\tb" == ("x", "a\tb")),
    check "jsString escapes quotes and backslashes" (GUI.jsString "it's \\ ok" == "'it\\'s \\\\ ok'"),
    check "jsString escapes newlines" (GUI.jsString "a\nb" == "'a\\nb'")
  ].mapM id
  let failed := results.filter (!·) |>.length
  IO.println s!"{results.length} checks, {failed} failed"
  return (if failed == 0 then 0 else 1)
