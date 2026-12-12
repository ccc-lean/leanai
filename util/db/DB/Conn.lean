import Lean.Data.Json
import DB.Value

/-! # 資料庫連線（Rust/sqlx 後端的 FFI 包裝）

- `Conn.openSqlite path`：開啟 SQLite 檔（`create := false` 時檔案必須已存在）；
  `":memory:"` 為記憶體資料庫。
- `Conn.query sql params`：以 `?` 佔位符與參數陣列執行（防注入）；
  SELECT 回傳 `columns`/`rows`，DML 回傳 `rowsAffected`/`lastInsertRowid`。
- `Conn.close`：關閉連線。

錯誤（SQL 語法、約束違反、連線失敗）都會擲出 `IO` 例外，訊息來自驅動層。 -/

namespace DB
open Lean

@[extern "leanai_db_open"]
opaque dbOpen (url : @& String) : IO UInt64

@[extern "leanai_db_close"]
opaque dbClose (h : UInt64) : IO Unit

@[extern "leanai_db_query"]
opaque dbQueryF (h : UInt64) (sql : @& String) (paramsJson : @& String) : IO ByteArray

@[extern "leanai_db_last_error"]
opaque dbLastError : IO String

/-- 資料庫連線（底層為 Rust/sqlx 的連線池 handle）。 -/
structure Conn where
  handle : UInt64

/-- 由 URL 開啟連線的內部輔助。 -/
def mkConn (url : String) : IO Conn := do
  let h ← dbOpen url
  if h == 0 then throw (IO.userError s!"無法開啟資料庫（{← dbLastError}）")
  return { handle := h }

/-- 開啟 SQLite 資料庫；`create := true` 時檔案不存在會自動建立。
    （FFI 函數不可有預設參數，故以此純 Lean 包裝提供預設值。） -/
def Conn.openSqlite (path : String) (create : Bool := true) : IO Conn := do
  let mode := if create then "rwc" else "rw"
  let url :=
    if path == ":memory:" then "sqlite://:memory:"
    else s!"sqlite://{path}?mode={mode}"
  mkConn url

/-- 關閉連線。 -/
def Conn.close (c : Conn) : IO Unit := dbClose c.handle

/-- 查詢結果：欄位名稱、各列的值、受影響列數（DML）與最後插入的 rowid。 -/
structure QueryResult where
  columns : Array String
  rows : Array (Array Value)
  rowsAffected : Nat
  lastInsertRowid : Int

def parseValue (j : Json) : Value := Value.ofJson j

/-- 解析驅動層回傳的 JSON 結果。 -/
def parseResult (bytes : ByteArray) : Except String QueryResult := do
  let s := (String.fromUTF8? bytes).getD ""
  let j ← Json.parse s
  let colsJson ← match (j.getObjVal? "columns").toOption with
    | some (.arr a) => pure a
    | _ => throw "結果缺少 columns"
  let cols := colsJson.filterMap (fun x =>
    match x with | .str s => some s | _ => none)
  let rowsJson ← match (j.getObjVal? "rows").toOption with
    | some (.arr a) => pure a
    | _ => throw "結果缺少 rows"
  let rows := rowsJson.map fun r =>
    match r with
    | .arr xs => xs.map parseValue
    | _ => #[]
  let rowsAffected := match (j.getObjVal? "rowsAffected").toOption with
    | some (.num n) => n.toFloat.toUInt64.toNat
    | _ => 0
  let lastInsertRowid := match (j.getObjVal? "lastInsertRowid").toOption with
    | some (.num n) => n.toFloat.toUInt64.toNat
    | _ => 0
  return { columns := cols, rows := rows, rowsAffected, lastInsertRowid }

/-- 執行 SQL（`?` 佔位符配 `params`）。SELECT 回傳列；DML 回傳 rowsAffected。 -/
def Conn.query (c : Conn) (sql : String) (params : Array Value := #[]) :
    IO QueryResult := do
  let paramsJson := toString (Json.arr (params.map Value.toJson))
  let bytes ← dbQueryF c.handle sql paramsJson
  match parseResult bytes with
  | .ok r => pure r
  | .error e => throw (IO.userError s!"db: 無法解析結果 {e}")

/-- 執行不回傳列的語句（DDL、INSERT/UPDATE/DELETE），回傳受影響列數。 -/
def Conn.exec (c : Conn) (sql : String) (params : Array Value := #[]) : IO Nat := do
  let r ← c.query sql params
  return r.rowsAffected

/-- 交易：`f` 成功則 COMMIT、擲出例外則 ROLLBACK。 -/
def Conn.transaction (c : Conn) (f : Conn → IO α) : IO α := do
  let _ ← c.exec "BEGIN"
  try
    let r ← f c
    let _ ← c.exec "COMMIT"
    return r
  catch e =>
    let _ ← c.exec "ROLLBACK"
    throw e

end DB
