import Lean.Data.Json

/-! # 工具執行（bash / read_file / write_file / list_dir）

工具由模型以 JSON 呼叫，本模組負責實際執行並把結果整理成文字
（過長的輸出會截斷，避免超出模型的上下文）。 -/

namespace Agent
open Lean

/-- 截斷過長文字（保留頭尾）。 -/
def clip (s : String) (max := 6000) : String :=
  if s.length ≤ max then s
  else (s.take (max / 2)).toString ++ "\n…（中略 " ++
       toString (s.length - max) ++ " 字元）…\n" ++ (s.drop (s.length - max / 2)).toString

/-- 從工具參數取字串欄位。 -/
def argStr (args : Json) (k : String) (dflt : String := "") : String :=
  match (args.getObjVal? k).toOption with
  | some (.str s) => s
  | _ => dflt

/-- 執行工具，回傳要餵回給模型的結果文字。所有錯誤都轉成文字（不擲出例外），
    讓模型有機會自行修正。 -/
def runTool (name : String) (args : Json) : IO String := do
  match name with
  | "bash" => do
    let cmd := argStr args "command"
    if cmd.isEmpty then return "錯誤：缺少 command 參數"
    let out ← IO.Process.output { cmd := "bash", args := #["-lc", cmd] }
    let mut s := s!"exit code {out.exitCode}"
    unless out.stdout.isEmpty do
      s := s ++ "\n[stdout]\n" ++ clip out.stdout
    unless out.stderr.isEmpty do
      s := s ++ "\n[stderr]\n" ++ clip out.stderr
    return s
  | "read_file" => do
    let path := argStr args "path"
    if path.isEmpty then return "錯誤：缺少 path 參數"
    try
      let body ← IO.FS.readFile path
      return clip s!"[{path}]\n{body}"
    catch e => return s!"讀取失敗：{e}"
  | "write_file" => do
    let path := argStr args "path"
    let content := argStr args "content"
    if path.isEmpty then return "錯誤：缺少 path 參數"
    try
      IO.FS.writeFile path content
      return s!"已寫入 {path}（{content.length} 字元）"
    catch e => return s!"寫入失敗：{e}"
  | "list_dir" => do
    let dir := argStr args "path" "."
    try
      let xs ← (dir : System.FilePath).readDir
      let names := (xs.map (·.fileName)).foldl (fun a s => a ++ s ++ "\n") ""
      return clip names 4000
    catch e => return s!"列目錄失敗：{e}"
  | _ => return s!"錯誤：未知工具 '{name}'"

end Agent
