import Cli

open Cli Cli.Rich

/-- typer 式範例：train/eval 子命令 + rich 表格與進度條。
試試：
  lake exe clidemo --help
  lake exe clidemo train --help
  lake exe clidemo train data.csv --epochs 3 --device mps -v
  lake exe clidemo eval test.csv --checkpoint weights.bin -/
def spec : Command :=
  { name := "mltool"
    help := "機器學習小工具（Cli 範例）"
    version := some "1.2.0"
    options := [
      { name := "verbose", short := some 'v', type := .flag, help := "詳細輸出" } ]
    subcommands := [
      { name := "train", help := "訓練模型"
        options := [
          { name := "epochs", short := some 'e', type := .int,
            help := "訓練回合數", default := some "10" },
          { name := "lr", type := .float, help := "學習率", default := some "0.01" },
          { name := "device", type := .enum ["cpu", "cuda", "mps"],
            help := "裝置", default := some "cpu" } ]
        positionals := [{ name := "data", help := "資料路徑" }] },
      { name := "eval", help := "評估模型"
        options := [
          { name := "checkpoint", short := some 'k', type := .string,
            required := true, help := "權重檔" } ]
        positionals := [{ name := "data", help := "資料路徑" }] } ] }

def runTrain (p : Parsed) : IO UInt32 := do
  let epochs := p.getInt "epochs"
  printMarkup (s!"[bold]訓練[/] 資料=[cyan]{p.getPositional "data"}[/] " ++
    s!"epochs={epochs} lr={p.getFloat "lr"} device={p.getString "device"}")
  let progress ← Progress.start epochs.toNat "訓練中" 24
  let mut loss := 2.3
  for epoch in [1 : epochs.toNat + 1] do
    loss := loss * 0.72
    progress.update epoch
    if p.getFlag "verbose" then
      IO.println s!"\n  epoch {epoch}: loss={loss}"
  progress.finish
  let table : Table :=
    { headers := ["指標", "數值"]
      rows := [["最終 loss", toString loss], ["裝置", p.getString "device"],
               ["回合數", toString epochs]]
      aligns := [.left, .right]
      title := some "訓練結果" }
  table.print
  return 0

def runEval (p : Parsed) : IO UInt32 := do
  printMarkup (s!"[bold]評估[/] 資料=[cyan]{p.getPositional "data"}[/] " ++
    s!"權重=[cyan]{p.getString "checkpoint"}[/]")
  let table : Table :=
    { headers := ["類別", "正確率"]
      rows := [["貓", "0.97"], ["狗", "0.93"], ["鳥", "0.89"]]
      aligns := [.left, .right]
      title := some "評估結果" }
  table.print
  IO.println (panel "整體正確率 0.93" (some "摘要"))
  return 0

def main (args : List String) : IO UInt32 :=
  runMain spec args (fun p =>
    match p.command with
    | "train" => runTrain p
    | "eval" => runEval p
    | _ => do IO.eprintln "未知子命令"; return 2)
