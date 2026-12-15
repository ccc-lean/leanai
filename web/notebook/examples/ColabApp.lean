import Notebook
import Cli

/-! # ColabApp：Colab 式 literate notebook 入口

任何目錄都能執行（colabapp 已裝進 PATH 時）：
`colabapp /path/to/book.ipynb`、`colabapp /path/to/book/`（目錄 → 瀏覽）
瀏覽器開 http://127.0.0.1:8502/

Markdown（含 TeX）與 Lean code cell 混寫、逐 cell 執行、
匯出/匯入 .ipynb。cell 執行以 `lake env lean` 在 root 跑，
可 import leanai 任何 lib。root 的決定順序：
`--root` > 環境變數 `LEANAI_ROOT` > rupm 下載的最新 leanai 原始碼
（`~/.rupm/lean-src/leanai-*`，mtime 最新）> 當前目錄。 -/

open Notebook

/-- root 的自動偵測。 -/
private def pickRoot (explicit : Option String) : IO String := do
  match explicit with
  | some r => return r
  | none =>
    if let some env ← IO.getEnv "LEANAI_ROOT" then
      if !env.isEmpty then return env
    if let some home ← IO.getEnv "HOME" then
      let src : System.FilePath := home ++ "/.rupm/lean-src"
      if ← src.pathExists then
        let dirs := (← src.readDir).filter fun e => e.fileName.startsWith "leanai-"
        -- 取 mtime 最新的（rupm 抓新版後會有新的 leanai-<commit> 資料夾）
        let withTime : Array (IO.FS.SystemTime × System.FilePath) ←
          dirs.filterMapM fun e => do
            let p : System.FilePath := src / e.fileName
            return some ((← p.metadata).modified, p)
        if h : withTime.size > 0 then
          let best := withTime.foldl (fun acc x =>
            if compare x.1 acc.1 == .gt then x else acc) withTime[0]
          return best.2.toString
    return "."

def spec : Cli.Command where
  name := "colabapp"
  help := "leanai colab：Markdown/TeX/Lean literate notebook（匯出 .ipynb）"
  version := some "0.1.0"
  options := [
    { name := "port", type := .int, default := some "8502",
      help := "監聽 port（127.0.0.1）" },
    { name := "file", type := .string,
      help := "開啟的 .ipynb 檔或目錄（目錄 = 瀏覽模式，點選 .ipynb 載入；省略則用內建範例）" },
    { name := "root", type := .string,
      help := "leanai 根目錄（cell 執行的工作目錄；省略則自動偵測：LEANAI_ROOT > ~/.rupm/lean-src 最新的 leanai-* > 當前目錄）" }]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let port := (p.getInt "port" 8502).toNat
    let root ← pickRoot (p.getString? "root")
    IO.eprintln s!"\x1b[2mroot：{root}\x1b[0m"
    match p.getString? "file" with
    | some file =>
      -- 目錄 → 目錄瀏覽模式（點選 .ipynb 才載入）
      if (← (⟨file⟩ : System.FilePath).metadata).type == .dir then
        let base := (System.FilePath.normalize ⟨file⟩).toString
        IO.eprintln s!"\x1b[2m瀏覽目錄：{base}（點選 .ipynb 開啟）\x1b[0m"
        serveColab port root (browse := some base)
      else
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
