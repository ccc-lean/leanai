# 第 16 章：命令列介面與終端機 UI（`util/cli/`）

> **對應 Python 套件**：typer（宣告式 CLI）+ rich（終端機美化）。
> `Cli.Args` 用一份宣告式規格描述子命令、選項與位置參數，
> 自動產生 `--help`、`--version` 與錯誤訊息；`Cli.Rich` 提供
> ANSI 顏色、表格、進度條、spinner、樹狀圖與 panel。
>
> **學完能做什麼**：給你的 Lean 程式加上子命令、型別化選項
> （string/int/float/flag/enum/list）、預設值與必填檢查，
> 並把輸出排成對齊的表格（CJK 雙寬）與進度條。

> **建置**：`util/cli/` 已接進 `lakefile.lean`（`lean_lib Cli`），
> 在 leanai 根目錄 `lake build Cli` 後即可 `import Cli`。
> 注意 `import Leanai` 目前**不含** Cli，要另外 `import Cli`。
> 測試在 `util/cli/tests/CliCheck.lean`（74 項），範例在
> `util/cli/examples/CliDemo.lean`（尚無 `lean_exe`，用 `--run` 跑）：
>
> ```bash
> lake build Cli
> lake env lean --run util/cli/tests/CliCheck.lean
> lake env lean --run util/cli/examples/CliDemo.lean --help
> lake env lean --run util/cli/examples/CliDemo.lean train data.csv --epochs 3 --device mps -v
> ```

## 核心概念：規格即文件

直覺：typer 的做法是「函數簽名就是 CLI 規格」。Lean 沒有反射，
leanai 改用**宣告式資料**：一份 `Cli.Command` 規格同時是解析器
的輸入、help 的來源、錯誤訊息的依據——三者永遠一致，不會寫了
選項卻忘了更新說明。

- **選項型別** `OptType`：`.string`、`.int`、`.float`、`.flag`
  （布林開關）、`.enum ["cpu", "cuda", "mps"]`（限定 choices）、
  `.list`（可重複出現、累積成清單）。
- **子命令遞迴**：`Command.subcommands` 是 `List Command`，
  根命令的選項可以寫在子命令之前（`prog -v train ...`）。
- **解析語法**對齊 argparse/typer：`--opt value`、`--opt=value`、
  `-o value`、`-ovalue`、`-o=value`、組合短旗標 `-fq`、
  `--` 終止選項解析、負數（`-3`、`-1.5`）視為值。
  非 list 選項重複出現時後者覆蓋。
- **錯誤**回傳 `ParseResult.error`，訊息含 usage 提示；
  `runMain` 負責印出並以 exit code 2 結束（同 argparse）。
  刻意不支援 argparse 的唯一前綴縮寫（`--epoch` → `--epochs`），
  與 typer/click 預設一致。

## 16.1 宣告規格

以下節錄自 `util/cli/examples/CliDemo.lean`（typer 式 ML 小工具）：

```lean
import Cli

open Cli Cli.Rich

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
```

注意選項結構叫 `Cli.Opt`（不能叫 `Option`，會遮蔽核心型別）。
`default` 是文字形式，解析時會驗證型別；`required := true`
的選項沒給就報錯。位置參數 `Positional` 預設必填，
也可以給 `type` 與 `default`。

## 16.2 讀取解析結果與 main

`runMain spec args handler` 做完解析與錯誤處理，成功時把
`Parsed` 交給 handler（回傳 exit code `IO UInt32`）。
用型別化 getter 讀值，不必自己 parse 字串：

```lean
def runTrain (p : Parsed) : IO UInt32 := do
  let epochs := p.getInt "epochs"          -- Int，預設值已填入
  let lr := p.getFloat "lr"                -- Float
  let device := p.getString "device"       -- String（enum 也是字串）
  let verbose := p.getFlag "verbose"       -- Bool
  let data := p.getPositional "data"       -- 位置參數
  -- ... 訓練 ...
  return 0

def main (args : List String) : IO UInt32 :=
  runMain spec args (fun p =>
    match p.command with        -- 葉子命令名稱，如 "train"
    | "train" => runTrain p
    | "eval" => runEval p
    | _ => do IO.eprintln "未知子命令"; return 2)
```

其他 getter：`getString?`（`Option String`）、`getList`
（list 選項累積結果）、`getPositionalInt`、`getPositionalFloat`；
`p.commandPath` 是從根到葉的路徑（如 `["mltool", "train"]`）。
只想解析不要 IO 處理時用 `Cli.parse spec args : ParseResult`。

實際執行（輸出為實際執行結果；顏色在終端機會顯示，
這裡以 `NO_COLOR=1` 關閉）：

```bash
lake env lean --run util/cli/examples/CliDemo.lean --help
lake env lean --run util/cli/examples/CliDemo.lean train --help
lake env lean --run util/cli/examples/CliDemo.lean --version
```

```
Usage: mltool [OPTIONS] COMMAND

機器學習小工具（Cli 範例）

Options:
  -v, --verbose  詳細輸出
  -h, --help     顯示此說明並離開
      --version  顯示版本並離開

Commands:
  train  訓練模型
  eval   評估模型
```

```
Usage: mltool train [OPTIONS] DATA

訓練模型

Arguments:
  data  資料路徑

Options:
  -e, --epochs INT     訓練回合數  [default: 10]
      --lr FLOAT       學習率  [default: 0.01]
      --device CHOICE  裝置  [choices: cpu, cuda, mps] [default: cpu]
  -h, --help           顯示此說明並離開
```

```
mltool 1.2.0
```

少給必填選項時（stderr，exit code 2）：

```bash
lake env lean --run util/cli/examples/CliDemo.lean eval test.csv
# 錯誤：缺少必填選項：--checkpoint
# 試試 'mltool eval --help' 查看用法。
```

## 16.3 Rich：表格、進度條、markup

`Cli.Rich` 的 render 函數都是純函數回傳字串（方便測試），
IO 版只是印出。最常用的是 `[bold red]...[/]` 迷你 markup
（可巢狀、`[[` 表示字面 `[`）、表格與進度條：

```lean
import Cli
open Cli Cli.Rich

def main : IO Unit := do
  printMarkup "[bold]訓練[/] 資料=[cyan]data.csv[/] epochs=3"
  let progress ← Progress.start 3 "訓練中" 24
  for epoch in [1 : 4] do
    progress.update epoch        -- \r 覆寫同一行，含百分比與 ETA
  progress.finish
  let table : Table :=
    { headers := ["指標", "數值"]
      rows := [["最終 loss", "0.858470"], ["裝置", "mps"], ["回合數", "3"]]
      aligns := [.left, .right]
      title := some "訓練結果" }
  table.print
  IO.println (panel "整體正確率 0.93" (some "摘要"))
```

`CliDemo.lean` 的 `train` 子命令就是這樣組的，實際輸出
（進度條在終端機會原地覆寫，這裡展開成逐行）：

```
訓練 資料=data.csv epochs=3 lr=0.010000 device=mps
訓練中 ████████░░░░░░░░░░░░░░░░ 33% (1/3) eta 0s
  epoch 1: loss=1.656000
訓練中 ████████████████░░░░░░░░ 67% (2/3) eta 0s
  epoch 2: loss=1.192320
訓練中 ████████████████████████ 100% (3/3)
  epoch 3: loss=0.858470
        訓練結果
┌───────────┬──────────┐
│ 指標      │     數值 │
├───────────┼──────────┤
│ 最終 loss │ 0.858470 │
│ 裝置      │      mps │
│ 回合數    │        3 │
└───────────┴──────────┘
```

表格欄寬以**顯示寬度**計算，CJK 字元算雙寬，所以中文欄位
也對得齊。其他元件（實際執行結果）：

```lean
IO.println (rule "結果" 40)                       -- 水平線
IO.println (Tree.render (.node "leanai"
  [.leaf "util/cli/", .node "ai/" [.leaf "llm/", .leaf "nn/"]]))
IO.println (progressBar 7 10 20)                  -- 純函數版進度條
IO.println (spinnerFrame 3 "載入中")
```

```
──────────────── 結果 ────────────────
leanai
└── util/cli/
├── ai/
    └── llm/
    ├── nn/
██████████████░░░░░░ 70% (7/10)
⠸ 載入中
```

顏色開關：Lean core 沒有 isatty，因此以環境變數判斷——
`NO_COLOR` 存在或 `TERM=dumb` 時停用，`CLICOLOR_FORCE`
存在時強制啟用，其餘預設啟用。輸出被重導向到檔案時，
呼叫端可用 `Rich.setColorEnabled false` 明確關閉；
`markup` 是純函數、永遠產生 ANSI 碼，`printMarkup`
才會依開關決定。終端機寬度讀 `COLUMNS`，預設 80。

## 16.4 完整範例

`util/cli/examples/CliDemo.lean` 就是完整範例（規格 + train/eval
兩個子命令 + 表格/進度條/panel），直接跑：

```bash
lake env lean --run util/cli/examples/CliDemo.lean eval test.csv -k weights.bin
```

預期輸出：

```
評估 資料=test.csv 權重=weights.bin
    評估結果
┌──────┬────────┐
│ 類別 │ 正確率 │
├──────┼────────┤
│ 貓   │   0.97 │
│ 狗   │   0.93 │
│ 鳥   │   0.89 │
└──────┴────────┘
╭─ 摘要 ──────────╮
│ 整體正確率 0.93 │
╰─────────────────╯
```

誠實限制：沒有 shell 補全、環境變數綁定、互斥選項群組；
help 不自動換行；CJK 寬度用常見 East Asian Wide 區段近似
（非完整 wcwidth），emoji 寬度可能不準。既有執行檔
（`gpt`、`mnist` 等）尚未遷移到 Cli，仍是手寫參數解析。

## 常用 API 表

| 用途 | API | 說明 |
|---|---|---|
| 規格 | `Command { name, help, version, options, positionals, subcommands }` | 遞迴子命令 |
| 選項 | `Opt { name, short, type, help, default, required, metavar }` | `type : OptType` |
| 選項型別 | `.string/.int/.float/.flag/.enum choices/.list` | enum 限定 choices；list 累積 |
| 位置參數 | `Positional { name, type, help, required, default }` | 預設必填 |
| 解析 | `Cli.parse spec args : ParseResult` | 純函數；`.ok Parsed` / `.error msg` |
| main 入口 | `Cli.runMain spec args handler` | 錯誤印 stderr、exit 2；`--help`/`--version` 自動 |
| 讀值 | `p.getString/getInt/getFloat/getFlag/getList name` | 預設值已填入 |
| 讀位置參數 | `p.getPositional/getPositionalInt/getPositionalFloat name` | |
| 子命令 | `p.command`、`p.commandPath` | 葉名稱／根到葉路徑 |
| markup | `Rich.markup s`、`Rich.printMarkup s` | `[bold red]...[/]`、`[[` 字面 |
| 表格 | `Table { headers, rows, aligns, title }`、`.render`、`.print` | CJK 雙寬對齊 |
| 進度條 | `Progress.start total label width`、`.update n`、`.finish` | 含百分比、ETA |
| 其他元件 | `panel text title`、`rule title width`、`Tree.render`、`spinnerFrame tick label`、`progressBar done total width` | 純函數回字串 |
| 顏色開關 | `Rich.setColorEnabled b`、`NO_COLOR`/`TERM=dumb`/`CLICOLOR_FORCE` | 無 isatty，靠環境變數 |

## 練習

1. **加子命令**：在 CliDemo 的規格加一個 `export` 子命令，
   位置參數 `output`、選項 `--format`（enum `["xlsx", "csv", "json"]`，
   預設 `xlsx`），handler 印出選擇。提示：`match p.command`
   多一個分支即可，help 會自動出現。
2. **list 選項**：加 `--tag`（`.list`）到 train，
   跑 `--tag a --tag b` 用 `getList` 印出來；
   再試 `--epochs 3 --epochs 5` 確認後者覆蓋。
   提示：兩種語意都在解析器裡，不用自己處理。
3. **表格對齊**：做一張含中文、英文、數字混合的表格，
   分別用 `.left/.center/.right` 對齊，觀察欄寬；
   再用 `NO_COLOR=1` 與不加各跑一次 markup 比較。
   提示：`Rich.displayWidth` 可以先算寬度再排版。

## 下一步

- 上一章：[15-ir.md](15-ir.md)
- 下一章：[17-office.md](17-office.md)——Excel 與 PDF 檔案
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
