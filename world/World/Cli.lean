/-! # world 執行檔共用的命令列解析

所有 world 執行檔遵循同一套慣例：
- 參數一律是 `--名稱 值`（kebab-case）；布林開關只寫 `--名稱`，不帶值。
- 沒有位置參數；環境用 `--env <id>` 指定（固定環境的執行檔除外）。
- `--help` 印出用法並以 0 結束；未知的 `--參數` 或錯誤的數值會以 1 結束並說明原因。
- 可重複的參數（如 `--opt key=value`）依出現順序收集。 -/

namespace World.Cli

/-- 解析 `flag` 後面的字串值；值以 `--` 開頭時視為沒有給值。 -/
def value? (args : List String) (flag : String) : Option String :=
  match args.dropWhile (· != flag) with
  | _ :: v :: _ => if v.startsWith "--" then none else some v
  | _ => none

/-- 取得 `flag` 的值；有寫旗標卻沒給值時報錯。 -/
def rawValue (args : List String) (flag : String) : IO (Option String) := do
  match value? args flag with
  | some v => pure (some v)
  | none =>
    if args.contains flag then throw (IO.userError s!"{flag} 後面需要一個值")
    else pure none

/-- 字串參數，缺省時用 `dflt`。 -/
def str (args : List String) (flag dflt : String) : String :=
  (value? args flag).getD dflt

/-- 非負整數參數。 -/
def nat (args : List String) (flag : String) (dflt : Nat) : IO Nat := do
  match ← rawValue args flag with
  | none => pure dflt
  | some v =>
    match v.toNat? with
    | some n => pure n
    | none => throw (IO.userError s!"{flag} 需要非負整數，收到「{v}」")

/-- 解析十進位浮點數（如 `3e-4`、`0.5`、`-2`、`10`）。 -/
def parseFloat? (s : String) : Option Float :=
  let neg := s.startsWith "-"
  let body := if neg then String.ofList (s.toList.drop 1) else s
  -- 拆成「尾數」與「指數」（指數預設 0）
  let (mant, expo) := match body.splitOn "e" with
    | [m] => (m, some (0 : Int))
    | [m, e] => (m, e.toInt?)
    | _ => ("", none)
  let dp := mant.splitOn "."
  let ip := dp.headD ""
  let fp := if dp.length == 2 then dp[1]! else ""
  let iv := if ip.isEmpty then some 0 else ip.toNat?
  let fv := if fp.isEmpty then some 0 else fp.toNat?
  if mant.isEmpty || dp.length > 2 then none
  else match iv, fv, expo with
    | some i, some f, some ev =>
      let v := (Float.ofNat i + Float.ofNat f / Float.pow 10.0 fp.length.toFloat)
        * Float.pow 10.0 (Float.ofInt ev)
      some (if neg then -v else v)
    | _, _, _ => none

/-- 浮點數參數。 -/
def float (args : List String) (flag : String) (dflt : Float) : IO Float := do
  match ← rawValue args flag with
  | none => pure dflt
  | some v =>
    match parseFloat? v with
    | some x => pure x
    | none => throw (IO.userError s!"{flag} 需要數字，收到「{v}」")

/-- 收集所有 `flag v` 出現的值（依序）。 -/
partial def all (args : List String) (flag : String) : List String :=
  go args []
where
  go : List String → List String → List String
    | [], acc => acc.reverse
    | a :: rest, acc =>
      if a == flag then
        match rest with
        | v :: r => if v.startsWith "--" then go rest acc else go r (v :: acc)
        | [] => acc.reverse
      else go rest acc

/-- 檢查所有 `--參數` 都在 `known` 之中；否則報錯。 -/
def checkFlags (args : List String) (known : List String) : IO Unit := do
  for a in args do
    if a.startsWith "--" && !known.contains a then
      throw (IO.userError s!"未知參數 {a}（用 --help 查看用法）")

/-- 統一的入口包裝：處理 `--help`、未知參數與錯誤訊息。
    `act` 回傳程式的結束碼。 -/
def runCli (usage : String) (args : List String) (known : List String)
    (act : IO UInt32) : IO UInt32 := do
  if args.contains "--help" then
    IO.println usage
    return 0
  try
    checkFlags args ("--help" :: known)
    act
  catch e =>
    IO.eprintln s!"錯誤：{e}"
    IO.eprintln "（用 --help 查看用法）"
    return 1

end World.Cli
