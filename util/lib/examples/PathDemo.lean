import Lib.Path

/-
  PathDemo — Lib.Path 示範（Python pathlib 式）。
  執行：lake env lean --run util/lib/examples/PathDemo.lean
-/

open Lib

def main : IO Unit := do
  let p := Path.ofString "/Users/ccc/project/muse/lean/leanai/lib/Lib/Path.lean"
  IO.println s!"路徑：{p}"
  IO.println s!"parts：{p.parts}"
  IO.println s!"name={p.name} stem={p.stem} suffix={p.suffix}"
  IO.println s!"parent：{p.parent}"
  IO.println s!"withSuffix .md：{p.withSuffix ".md"}"
  IO.println s!"relativeTo leanai：{p.relativeTo (Path.ofString "/Users/ccc/project/muse/lean/leanai")}"
  IO.println s!"matchGlob **/*.lean：{p.matchGlob "**/*.lean"}"
  let cwd ← Path.cwd
  IO.println s!"cwd：{cwd}"
  let leanFiles ← (cwd / "util" / "lib").rglob "*.lean"
  IO.println s!"util/lib/ 下共 {leanFiles.size} 個 .lean 檔："
  for f in leanFiles do
    IO.println s!"  {f.relativeTo cwd}"
  let tmp ← Path.tempDir "leanai-demo-"
  (tmp / "hello.txt").writeText "你好，pathlib\n"
  IO.println s!"暫存檔內容：{(← (tmp / "hello.txt").readText).trimAscii.toString}"
  tmp.removeAll
