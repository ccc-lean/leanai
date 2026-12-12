import Cli

open Cli Cli.Rich

/-- 測試用規格：train/eval 子命令 + 全域選項。 -/
def spec : Command :=
  { name := "mltool"
    help := "機器學習小工具"
    version := some "1.2.0"
    options := [
      { name := "verbose", short := some 'v', type := .flag, help := "詳細輸出" },
      { name := "config", short := some 'c', type := .string,
        help := "設定檔", default := some "config.toml" } ]
    subcommands := [
      { name := "train", help := "訓練模型"
        options := [
          { name := "epochs", short := some 'e', type := .int,
            help := "訓練回合數", default := some "10" },
          { name := "lr", type := .float, help := "學習率", default := some "0.01" },
          { name := "device", type := .enum ["cpu", "cuda", "mps"],
            help := "裝置", default := some "cpu" },
          { name := "tag", type := .list, help := "標籤（可重複）" },
          { name := "force", short := some 'f', type := .flag, help := "強制覆寫" },
          { name := "quiet", short := some 'q', type := .flag, help := "安靜模式" } ]
        positionals := [
          { name := "data", help := "資料路徑" },
          { name := "seed", type := .int, required := false, default := some "42" } ] },
      { name := "eval", help := "評估模型"
        options := [
          { name := "checkpoint", type := .string, required := true, help := "權重檔" } ]
        positionals := [{ name := "data", help := "資料路徑" }] } ] }

def isOk : ParseResult → Bool
  | .ok _ => true | _ => false

def isError : ParseResult → Bool
  | .error _ => true | _ => false

def errorContains (r : ParseResult) (needle : String) : Bool :=
  match r with
  | .error msg => (msg.splitOn needle).length > 1
  | _ => false

def parsedOf : ParseResult → Parsed
  | .ok p => p
  | _ => {}

def main : IO UInt32 := do
  let total ← IO.mkRef 0
  let failed ← IO.mkRef 0
  let check (name : String) (cond : Bool) : IO Unit := do
    total.modify (· + 1)
    if cond then IO.println s!"PASS {name}"
    else
      failed.modify (· + 1)
      IO.println s!"FAIL {name}"

  -- 基本子命令 + 預設值
  let p := parsedOf (parse spec ["train", "data.csv"])
  check "subcommand dispatch" (p.command == "train")
  check "commandPath" (p.commandPath == ["mltool", "train"])
  check "default int" (p.getInt "epochs" == 10)
  check "default float" (p.getFloat "lr" == 0.01)
  check "default enum" (p.getString "device" == "cpu")
  check "default global option" (p.getString "config" == "config.toml")
  check "flag default false" (!p.getFlag "verbose")
  check "positional" (p.getPositional "data" == "data.csv")
  check "positional default" (p.getPositionalInt "seed" == 42)

  -- 各種選項寫法
  let p := parsedOf (parse spec ["train", "--epochs", "3", "d.csv"])
  check "--opt value" (p.getInt "epochs" == 3)
  let p := parsedOf (parse spec ["train", "--epochs=7", "d.csv"])
  check "--opt=value" (p.getInt "epochs" == 7)
  let p := parsedOf (parse spec ["train", "-e", "5", "d.csv"])
  check "-o value" (p.getInt "epochs" == 5)
  let p := parsedOf (parse spec ["train", "-e5", "d.csv"])
  check "-ovalue" (p.getInt "epochs" == 5)
  let p := parsedOf (parse spec ["train", "-e=9", "d.csv"])
  check "-o=value" (p.getInt "epochs" == 9)
  let p := parsedOf (parse spec ["--verbose", "train", "-fq", "d.csv"])
  check "global flag before subcommand" (p.getFlag "verbose")
  check "combined short flags" (p.getFlag "force" && p.getFlag "quiet")
  let p := parsedOf (parse spec ["train", "d.csv", "-v", "--config", "other.toml"])
  check "global options after subcommand" (p.getFlag "verbose" &&
    p.getString "config" == "other.toml")
  let p := parsedOf (parse spec ["train", "-fe3", "d.csv"])
  check "combined flag + attached value" (p.getFlag "force" && p.getInt "epochs" == 3)
  let p := parsedOf (parse spec ["train", "--lr", "-0.5", "d.csv"])
  check "negative float value" (p.getFloat "lr" == -0.5)
  let p := parsedOf (parse spec ["train", "--tag", "a", "--tag=b", "d.csv"])
  check "list accumulates" (p.getList "tag" == ["a", "b"])
  let p := parsedOf (parse spec ["train", "--epochs", "1", "--epochs", "2", "d.csv"])
  check "duplicate last wins" (p.getInt "epochs" == 2)
  let p := parsedOf (parse spec ["train", "--", "--weird-name.csv"])
  check "-- terminator" (p.getPositional "data" == "--weird-name.csv")
  let p := parsedOf (parse spec ["eval", "--checkpoint", "w.bin", "test.csv"])
  check "required option satisfied" (p.getString "checkpoint" == "w.bin")

  -- 錯誤案例
  check "unknown subcommand" (isError (parse spec ["predict"]))
  check "missing subcommand" (isError (parse spec []))
  check "unknown long option" (errorContains (parse spec ["train", "--epoch", "3", "d"]) "未知選項")
  check "unknown short option" (isError (parse spec ["train", "-z", "d"]))
  check "missing option value" (isError (parse spec ["train", "--epochs"]))
  check "option value looks like option" (isError (parse spec ["train", "--epochs", "--force", "d"]))
  check "invalid int" (errorContains (parse spec ["train", "--epochs", "x", "d"]) "不是整數")
  check "invalid float" (isError (parse spec ["train", "--lr", "abc", "d"]))
  check "invalid enum" (errorContains (parse spec ["train", "--device", "tpu", "d"]) "不在允許值中")
  check "missing required option" (errorContains (parse spec ["eval", "test.csv"]) "缺少必填選項")
  check "missing positional" (errorContains (parse spec ["train"]) "缺少必填參數")
  check "extra positional" (isError (parse spec ["train", "a", "1", "extra"]))
  check "flag with value" (isError (parse spec ["train", "--force=yes", "d"]))
  check "error has usage hint" (errorContains (parse spec ["predict"]) "--help")

  -- help / version
  match parse spec ["--help"] with
  | .help text =>
    check "root help usage" ((text.splitOn "Usage: mltool").length > 1)
    check "root help lists commands" ((text.splitOn "train").length > 1 &&
      (text.splitOn "eval").length > 1)
    check "root help lists options" ((text.splitOn "--verbose").length > 1)
  | _ => check "root help" false
  match parse spec ["train", "--help"] with
  | .help text =>
    check "subcommand help usage" ((text.splitOn "Usage: mltool train").length > 1)
    check "subcommand help default" ((text.splitOn "[default: 10]").length > 1)
    check "subcommand help choices" ((text.splitOn "[choices: cpu, cuda, mps]").length > 1)
    check "subcommand help arguments" ((text.splitOn "Arguments:").length > 1)
  | _ => check "subcommand help" false
  match parse spec ["--version"] with
  | .version text => check "version" (text == "mltool 1.2.0")
  | _ => check "version" false
  check "-h is help" (match parse spec ["-h"] with | .help _ => true | _ => false)

  -- float 解析
  check "parseFloat exp" (parseFloat? "1.5e3" == some 1500.0)
  check "parseFloat .5" (parseFloat? ".5" == some 0.5)
  check "parseFloat invalid" (parseFloat? "1.2.3" == none)
  check "parseFloat empty" (parseFloat? "" == none)

  -- Rich: 寬度與表格（CJK 雙寬）
  check "displayWidth CJK" (displayWidth "你好a" == 5)
  check "displayWidth ascii" (displayWidth "hello" == 5)
  check "charWidth fullwidth" (charWidth 'Ａ' == 2)
  let t : Table :=
    { headers := ["名稱", "分數"]
      rows := [["小明", "90"], ["Alice", "100"]]
      aligns := [.left, .right], headerStyle := {} }
  let expected := "┌───────┬──────┐\n│ 名稱  │ 分數 │\n├───────┼──────┤\n" ++
    "│ 小明  │   90 │\n│ Alice │  100 │\n└───────┴──────┘"
  check "table CJK exact" (t.render == expected)
  let t2 : Table := { rows := [["a", "bb"], ["ccc", "d"]], border := false }
  check "table no border" (t2.render == "a    bb\nccc  d")
  let t3 : Table := { headers := ["x"], rows := [["y"]], title := some "T", headerStyle := {} }
  check "table title" ((t3.render.splitOn "T").length > 1)

  -- Rich: 進度條 / spinner
  check "progress 0%" (progressBar 0 100 10 == "░░░░░░░░░░ 0% (0/100)")
  check "progress 100%" (progressBar 100 100 10 == "██████████ 100% (100/100)")
  check "progress 33%" (progressBar 1 3 10 == "███▎░░░░░░ 33% (1/3)")
  check "progress label+eta" (progressBar 42 100 20 "訓練" (some 3) ==
    "訓練 ████████▍░░░░░░░░░░░ 42% (42/100) eta 3s")
  check "spinner frame" (spinnerFrame 0 == "⠋" && spinnerFrame 10 == "⠋")
  check "spinner label" (spinnerFrame 1 "載入" == "⠙ 載入")

  -- Rich: markup / styled / stripAnsi
  check "markup bold red" (markup "[bold red]錯誤[/]" == "\x1b[1;31m錯誤\x1b[0m")
  check "markup literal bracket" (markup "[[x]" == "[x]")
  check "markup unknown tag kept" (markup "[foo]bar[/foo]" == "[foo]bar[/foo]")
  check "markup nested" (markup "[red]a[bold]b[/]c[/]" ==
    "\x1b[31ma\x1b[1;31mb\x1b[0m\x1b[31mc\x1b[0m")
  check "markup unclosed resets" (markup "[red]abc" == "\x1b[31mabc\x1b[0m")
  check "styled plain" (styled {} "x" == "x")
  check "stripAnsi" (stripAnsi (markup "[bold]hi[/]") == "hi")

  -- Rich: tree / panel / rule
  check "tree exact" (Tree.render (.node "root" [.leaf "a", .leaf "b"]) ==
    "root\n├── a\n└── b")
  check "panel exact" (panel "hi" == "╭────╮\n│ hi │\n╰────╯")
  check "panel CJK" (panel "你好\nworld" (some "標題") ==
    "╭─ 標題 ─╮\n│ 你好   │\n│ world  │\n╰────────╯")
  check "rule plain" (rule "" 5 == "─────")
  check "rule title" (rule "章節" 20 == "─────── 章節 ───────")

  let f ← failed.get
  let n ← total.get
  IO.println s!"{n - f}/{n} checks passed"
  return if f == 0 then 0 else 1
