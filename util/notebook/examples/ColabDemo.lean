import Notebook
import Cli

/-! # ColabDemo：Colab 式 literate notebook 入口

在 leanai 根目錄執行：
`lake exe colabdemo --port 8502 [--file util/notebook/examples/demo.ipynb]`
瀏覽器開 http://127.0.0.1:8502/

Markdown（含 TeX）與 Lean code cell 混寫、逐 cell 執行、
匯出/匯入 .ipynb。cell 執行以 `lake env lean` 在根目錄跑，
可 import leanai 任何 lib。 -/

open Notebook

def spec : Cli.Command where
  name := "colabdemo"
  help := "leanai colab：Markdown/TeX/Lean literate notebook（匯出 .ipynb）"
  version := some "0.1.0"
  options := [
    { name := "port", type := .int, default := some "8502",
      help := "監聽 port（127.0.0.1）" },
    { name := "file", type := .string,
      help := "開啟的 .ipynb 檔（省略則用內建範例）" },
    { name := "root", type := .string, default := some ".",
      help := "leanai 根目錄（cell 執行的工作目錄）" }]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let port := (p.getInt "port" 8502).toNat
    let root := p.getString "root" "."
    match p.getString? "file" with
    | some file =>
      try
        let content ← IO.FS.readFile file
        match importIpynb content with
        | .ok doc => serveColab port root doc file
        | .error e =>
          IO.eprintln s!"解析 {file} 失敗：{e}，改用內建範例"
          serveColab port root ColabDoc.demo file
      catch e =>
        IO.eprintln s!"讀取 {file} 失敗：{e}，改用內建範例"
        serveColab port root ColabDoc.demo file
    | none => serveColab port root
    return 0
