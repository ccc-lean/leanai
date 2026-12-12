/-! # Cli.Args — typer 式宣告式命令列解析

以宣告式規格（`Command`）描述程式：子命令、位置參數、型別化選項
（string/int/float/flag/enum/list）、預設值、必填、短/長形式。
解析器自動產生 `--help` 與錯誤訊息，結果以型別化 getter 讀取。

支援語法：
- `--opt value`、`--opt=value`、`-o value`、`-ovalue`、`-o=value`
- 組合短旗標 `-abc`（最後一個可帶值：`-abovalue`）
- `--` 終止選項解析，其後皆為位置參數
- 子命令：`prog train --epochs 3`；根命令的選項可寫在子命令之前
- `-h`/`--help`（任一層級）、`--version`（規格有 version 時）
- 負數（如 `-3`、`-1.5`）視為值而非選項
- 非 list 選項重複出現時後者覆蓋（同 argparse）；list 選項累積

錯誤回傳 `ParseResult.error`，訊息含 usage 提示；`runMain` 負責印出
並以 exit code 2 結束（同 argparse）。 -/

namespace Cli

/-- 選項/位置參數的型別。`enum` 限定 choices 之一；`list` 可重複出現累積。 -/
inductive OptType where
  | string
  | int
  | float
  | flag
  | enum (choices : List String)
  | list
deriving Repr, Inhabited

namespace OptType
def name : OptType → String
  | .string => "TEXT"
  | .int => "INT"
  | .float => "FLOAT"
  | .flag => ""
  | .enum _ => "CHOICE"
  | .list => "TEXT"
end OptType

/-- 一個選項宣告。`name` 為長名稱（不含 `--`）。 -/
structure Opt where
  name : String
  short : Option Char := none
  type : OptType := .string
  help : String := ""
  /-- 預設值（文字形式，解析時驗證型別）。 -/
  default : Option String := none
  required : Bool := false
  /-- help 中顯示的值名稱，預設依型別。 -/
  metavar : Option String := none
deriving Repr, Inhabited

/-- 一個位置參數宣告。 -/
structure Positional where
  name : String
  type : OptType := .string
  help : String := ""
  required : Bool := true
  default : Option String := none
deriving Repr, Inhabited

/-- 命令規格（根命令或子命令，遞迴）。 -/
structure Command where
  name : String
  help : String := ""
  version : Option String := none
  options : List Opt := []
  positionals : List Positional := []
  subcommands : List Command := []
deriving Inhabited

/-- 解析結果。values 已填入預設值；flag 以 "true"/"false" 儲存。 -/
structure Parsed where
  /-- 從根到葉的命令路徑，如 ["prog", "train"]。 -/
  commandPath : List String := []
  values : List (String × List String) := []
  positionals : List (String × String) := []
deriving Repr, Inhabited

inductive ParseResult where
  | ok (parsed : Parsed)
  | help (text : String)
  | version (text : String)
  | error (message : String)
deriving Repr, Inhabited

/-! ## 基本工具 -/

/-- 解析浮點數字串（Lean core 無 String.toFloat?，自行實作）。
支援 `[-+]ddd[.ddd][eE[-+]ddd]` 與 `.5`、`5.`。 -/
def parseFloat? (s : String) : Option Float :=
  let chars := s.toList
  let (sign, rest) := match chars with
    | '-' :: r => (-1.0, r)
    | '+' :: r => (1.0, r)
    | r => (1.0, r)
  let rec digits (acc : Float) (n : Nat) : List Char → Float × Nat × List Char
    | c :: r => if c.isDigit then digits (acc * 10 + (c.toNat - '0'.toNat).toFloat) (n + 1) r
                else (acc, n, c :: r)
    | [] => (acc, n, [])
  let (intPart, intDigits, rest) := digits 0 0 rest
  let (fracPart, fracDigits, rest) := match rest with
    | '.' :: r =>
      let (v, n, r') := digits 0 0 r
      (v / (10.0 ^ n.toFloat), n, r')
    | r => (0.0, 0, r)
  if intDigits + fracDigits == 0 then none
  else
    let mantissa := sign * (intPart + fracPart)
    match rest with
    | [] => some mantissa
    | e :: r =>
      if e == 'e' || e == 'E' then
        let (esign, r) := match r with
          | '-' :: r' => (-1, r')
          | '+' :: r' => (1, r')
          | r' => (1, r')
        let (expVal, expDigits, r'') := digits 0 0 r
        if expDigits == 0 || !r''.isEmpty then none
        else some (mantissa * (10.0 ^ (esign.toFloat * expVal)))
      else none

private def isNegativeNumber (s : String) : Bool :=
  match s.toList with
  | '-' :: c :: _ => c.isDigit || c == '.'
  | _ => false

/-- 驗證一個值是否符合型別，回傳錯誤訊息或 none。 -/
def validateValue (type : OptType) (value : String) : Option String :=
  match type with
  | .int => if value.toInt?.isSome then none else some s!"'{value}' 不是整數"
  | .float => if (parseFloat? value).isSome then none else some s!"'{value}' 不是浮點數"
  | .enum choices =>
    if choices.contains value then none
    else some s!"'{value}' 不在允許值中（{", ".intercalate choices}）"
  | _ => none

private def padRight (s : String) (width : Nat) : String :=
  s ++ String.ofList (List.replicate (width - s.length) ' ')

/-! ## Help 產生 -/

private def optionUsage (o : Opt) : String :=
  let shortPart := match o.short with
    | some c => s!"-{c}, "
    | none => "    "
  let metaName := o.metavar.getD o.type.name
  let valuePart := match o.type with
    | .flag => ""
    | _ => s!" {metaName}"
  s!"{shortPart}--{o.name}{valuePart}"

private def optionHelpSuffix (o : Opt) : String :=
  let parts : List String :=
    (match o.type with
     | .enum choices => [s!"[choices: {", ".intercalate choices}]"]
     | _ => []) ++
    (match o.default with
     | some d => [s!"[default: {d}]"]
     | none => []) ++
    (if o.required then ["[required]"] else [])
  if parts.isEmpty then "" else "  " ++ " ".intercalate parts

/-- 產生某命令層級的 help 文字。`path` 為完整命令路徑（含根名）。 -/
def helpText (cmd : Command) (path : List String) : String :=
  let prog := " ".intercalate path
  let usageParts : List String :=
    [s!"Usage: {prog}"] ++
    (if cmd.options.isEmpty && cmd.subcommands.isEmpty then [] else ["[OPTIONS]"]) ++
    (if cmd.subcommands.isEmpty then [] else ["COMMAND"]) ++
    cmd.positionals.map (fun p => if p.required then p.name.toUpper else s!"[{p.name.toUpper}]")
  let lines : List String := [" ".intercalate usageParts] ++
    (if cmd.help.isEmpty then [] else ["", cmd.help])
  let lines := lines ++
    (if cmd.positionals.isEmpty then []
     else
       let width := cmd.positionals.foldl (fun w p => max w p.name.length) 0
       ["", "Arguments:"] ++ cmd.positionals.map (fun p =>
         s!"  {padRight p.name width}  {p.help}"))
  let allOptions := cmd.options ++
    [{ name := "help", short := some 'h', type := .flag, help := "顯示此說明並離開" }] ++
    (match cmd.version with
     | some _ => [{ name := "version", type := .flag, help := "顯示版本並離開" }]
     | none => [])
  let width := allOptions.foldl (fun w o => max w (optionUsage o).length) 0
  let lines := lines ++ ["", "Options:"] ++ allOptions.map (fun o =>
    s!"  {padRight (optionUsage o) width}  {o.help}{optionHelpSuffix o}")
  let lines := lines ++
    (if cmd.subcommands.isEmpty then []
     else
       let width := cmd.subcommands.foldl (fun w c => max w c.name.length) 0
       ["", "Commands:"] ++ cmd.subcommands.map (fun c =>
         s!"  {padRight c.name width}  {c.help}"))
  "\n".intercalate lines ++ "\n"

/-! ## 解析器 -/

private structure State where
  values : List (String × List String) := []
  positionals : List String := []
  seen : List String := []

private def State.setValue (st : State) (o : Opt) (value : String) : State :=
  match o.type with
  | .list =>
    let existing := (st.values.lookup o.name).getD []
    { st with
      values := (o.name, existing ++ [value]) ::
        st.values.filter (fun kv => kv.1 != o.name),
      seen := o.name :: st.seen }
  | _ =>
    { st with
      values := (o.name, [value]) :: st.values.filter (fun kv => kv.1 != o.name),
      seen := o.name :: st.seen }

private def findLong (cmd : Command) (inherited : List Opt) (name : String) :
    Option Opt :=
  (cmd.options.find? (fun o => o.name == name)).or
    (inherited.find? (fun o => o.name == name))

private def findShort (cmd : Command) (inherited : List Opt) (c : Char) :
    Option Opt :=
  (cmd.options.find? (fun o => o.short == some c)).or
    (inherited.find? (fun o => o.short == some c))

/-- 完成解析：填預設值、檢查必填、組裝 Parsed。 -/
private def finish (cmd : Command) (path : List String) (st : State)
    (extraValues : List (String × List String)) : ParseResult :=
  -- 位置參數對應
  let rec assignPos : List Positional → List String → List (String × String) →
      Except String (List (String × String))
    | [], [], acc => .ok acc.reverse
    | [], extra :: _, _ => .error s!"多餘的位置參數：'{extra}'"
    | p :: ps, v :: vs, acc =>
      match validateValue p.type v with
      | some err => .error s!"參數 {p.name}：{err}"
      | none => assignPos ps vs ((p.name, v) :: acc)
    | p :: ps, [], acc =>
      match p.default with
      | some d => assignPos ps [] ((p.name, d) :: acc)
      | none =>
        if p.required then .error s!"缺少必填參數：{p.name.toUpper}"
        else assignPos ps [] acc
  match assignPos cmd.positionals st.positionals [] with
  | .error msg => .error (msg ++ s!"\n試試 '{(" ".intercalate path)} --help' 查看用法。")
  | .ok posValues =>
    -- 必填選項與預設值
    let missing := cmd.options.filter (fun o =>
      o.required && !st.seen.contains o.name)
    if !missing.isEmpty then
      .error (s!"缺少必填選項：{", ".intercalate (missing.map (fun o => "--" ++ o.name))}" ++
        s!"\n試試 '{(" ".intercalate path)} --help' 查看用法。")
    else
      let withDefaults := cmd.options.foldl (fun vals o =>
        if vals.any (fun kv => kv.1 == o.name) then vals
        else match o.type, o.default with
          | .flag, _ => (o.name, ["false"]) :: vals
          | _, some d => (o.name, [d]) :: vals
          | _, none => vals) (st.values ++ extraValues)
      .ok { commandPath := path, values := withDefaults, positionals := posValues }

private def errWithHint (path : List String) (msg : String) : ParseResult :=
  .error (msg ++ s!"\n試試 '{(" ".intercalate path)} --help' 查看用法。")

/-- 遞迴解析 token 串。fuel 上界為參數總字元數 + token 數，
每步至少消耗一個 token 或一個短選項字元。 -/
private def parseTokens : Nat → Command → List String →
    List (String × List String) → List Opt → State → Bool → List String → ParseResult
  | 0, _, path, _, _, _, _, _ => errWithHint path "內部錯誤：解析步數耗盡"
  | _ + 1, cmd, path, extraValues, _, st, _, [] =>
    if !cmd.subcommands.isEmpty && cmd.positionals.isEmpty then
      errWithHint path s!"缺少子命令（可用：{", ".intercalate (cmd.subcommands.map (·.name))}）"
    else finish cmd path st extraValues
  | fuel + 1, cmd, path, extraValues, inherited, st, onlyPositional, tok :: rest =>
    if onlyPositional then
      parseTokens fuel cmd path extraValues inherited
        { st with positionals := st.positionals ++ [tok] } true rest
    else if tok == "--" then
      parseTokens fuel cmd path extraValues inherited st true rest
    else if tok == "--help" || tok == "-h" then
      .help (helpText cmd path)
    else if tok == "--version" && cmd.version.isSome then
      .version s!"{cmd.name} {cmd.version.getD ""}"
    else if tok.startsWith "--" then
      let body := (tok.drop 2).toString
      let (name, inlineValue) := match body.splitOn "=" with
        | [n] => (n, none)
        | n :: vs => (n, some ("=".intercalate vs))
        | [] => (body, none)
      match findLong cmd inherited name with
      | none => errWithHint path s!"未知選項：--{name}"
      | some o =>
        match o.type with
        | .flag =>
          match inlineValue with
          | some _ => errWithHint path s!"選項 --{name} 是旗標，不接受值"
          | none => parseTokens fuel cmd path extraValues inherited (st.setValue o "true") false rest
        | _ =>
          match inlineValue with
          | some v =>
            match validateValue o.type v with
            | some err => errWithHint path s!"選項 --{name}：{err}"
            | none => parseTokens fuel cmd path extraValues inherited (st.setValue o v) false rest
          | none =>
            match rest with
            | [] => errWithHint path s!"選項 --{name} 缺少值"
            | v :: rest' =>
              if v.startsWith "-" && v.length > 1 && !isNegativeNumber v then
                errWithHint path s!"選項 --{name} 缺少值（下一個 token '{v}' 看起來像選項）"
              else
                match validateValue o.type v with
                | some err => errWithHint path s!"選項 --{name}：{err}"
                | none => parseTokens fuel cmd path extraValues inherited (st.setValue o v) false rest'
    else if tok.startsWith "-" && tok.length > 1 && !isNegativeNumber tok then
      -- 短選項串：-abc（組合旗標）、-ovalue、-o=value。
      -- 處理第一個字元後，剩餘字元以新 token 形式繼續（fuel 保證終止）。
      match ((tok.drop 1).toString).toList with
      | [] => parseTokens fuel cmd path extraValues inherited st false rest
      | c :: cs =>
        match findShort cmd inherited c with
        | none => errWithHint path s!"未知選項：-{c}"
        | some o =>
          match o.type with
          | .flag =>
            let st := st.setValue o "true"
            if cs.isEmpty then parseTokens fuel cmd path extraValues inherited st false rest
            else parseTokens fuel cmd path extraValues inherited st false
              (("-" ++ String.ofList cs) :: rest)
          | _ =>
            let attached := String.ofList cs
            let attached := if attached.startsWith "=" then (attached.drop 1).toString else attached
            if !attached.isEmpty then
              match validateValue o.type attached with
              | some err => errWithHint path s!"選項 -{c}：{err}"
              | none => parseTokens fuel cmd path extraValues inherited (st.setValue o attached) false rest
            else
              match rest with
              | [] => errWithHint path s!"選項 -{c} 缺少值"
              | v :: rest' =>
                if v.startsWith "-" && v.length > 1 && !isNegativeNumber v then
                  errWithHint path s!"選項 -{c} 缺少值（下一個 token '{v}' 看起來像選項）"
                else
                  match validateValue o.type v with
                  | some err => errWithHint path s!"選項 -{c}：{err}"
                  | none => parseTokens fuel cmd path extraValues inherited (st.setValue o v) false rest'
    else
      -- 裸 token：子命令或位置參數
      match cmd.subcommands.find? (fun c => c.name == tok) with
      | some sub =>
        -- 父命令的預設值一併帶入（子命令 finish 只填自己的）
        let parentDefaults := cmd.options.foldl (fun vals o =>
          if vals.any (fun kv => kv.1 == o.name) then vals
          else match o.type, o.default with
            | .flag, _ => (o.name, ["false"]) :: vals
            | _, some d => (o.name, [d]) :: vals
            | _, none => vals) (st.values ++ extraValues)
        parseTokens fuel sub (path ++ [sub.name]) parentDefaults
          (inherited ++ cmd.options) {} false rest
      | none =>
        if !cmd.subcommands.isEmpty && cmd.positionals.isEmpty then
          errWithHint path
            s!"未知子命令：'{tok}'（可用：{", ".intercalate (cmd.subcommands.map (·.name))}）"
        else
          parseTokens fuel cmd path extraValues inherited
            { st with positionals := st.positionals ++ [tok] } false rest

/-- 解析命令列參數（不含程式名）。 -/
def parse (spec : Command) (args : List String) : ParseResult :=
  parseTokens (args.foldl (fun acc a => acc + a.length + 1) 1) spec [spec.name] [] [] {} false args

/-! ## 型別化 getter -/

namespace Parsed

/-- 子命令名稱（葉命令），無子命令時為根命令名。 -/
def command (p : Parsed) : String := p.commandPath.getLast?.getD ""

def getString? (p : Parsed) (name : String) : Option String :=
  (p.values.lookup name).bind (·.head?)

def getString (p : Parsed) (name : String) (default : String := "") : String :=
  (p.getString? name).getD default

def getInt (p : Parsed) (name : String) (default : Int := 0) : Int :=
  ((p.getString? name).bind (·.toInt?)).getD default

def getFloat (p : Parsed) (name : String) (default : Float := 0.0) : Float :=
  ((p.getString? name).bind parseFloat?).getD default

def getFlag (p : Parsed) (name : String) : Bool :=
  p.getString? name == some "true"

def getList (p : Parsed) (name : String) : List String :=
  (p.values.lookup name).getD []

def getPositional? (p : Parsed) (name : String) : Option String :=
  p.positionals.lookup name

def getPositional (p : Parsed) (name : String) (default : String := "") : String :=
  (p.getPositional? name).getD default

def getPositionalInt (p : Parsed) (name : String) (default : Int := 0) : Int :=
  ((p.getPositional? name).bind (·.toInt?)).getD default

def getPositionalFloat (p : Parsed) (name : String) (default : Float := 0.0) : Float :=
  ((p.getPositional? name).bind parseFloat?).getD default

end Parsed

/-! ## 主程式輔助 -/

/-- 以規格解析 `args` 並分派：help/version 印出後回 0，錯誤印到 stderr 回 2，
成功則呼叫 handler。用法：`def main (args : List String) : IO UInt32 := Cli.runMain spec args handler`。 -/
def runMain (spec : Command) (args : List String)
    (handler : Parsed → IO UInt32) : IO UInt32 := do
  match parse spec args with
  | .ok parsed => handler parsed
  | .help text => IO.print text; return 0
  | .version text => IO.println text; return 0
  | .error msg => IO.eprintln s!"錯誤：{msg}"; return 2

end Cli
