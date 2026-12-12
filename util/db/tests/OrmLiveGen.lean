import DB
import Lean.Data.Json

open DB Lean

/-! Live 驗證產生器：印出情境的 SQL+參數（每行一個 JSON），
    由 `live_check.py` 以 Python sqlite3 實機執行並斷言結果。
    用途：在無 cargo 的環境驗證 builder/migration 產生的 SQL 真的能跑；
    FFI 連結層（Conn）仍需在有 cargo 的機器驗證。

      lake env lean --run util/db/tests/OrmLiveGen.lean | python3 util/db/tests/live_check.py -/

def emit (label sql : String) (params : Array Value := #[]) : IO Unit :=
  IO.println (Json.compress (Json.mkObj [
    ("label", Json.str label), ("sql", Json.str sql),
    ("params", Json.arr (params.map Value.toJson))]))

def usersTable : Table :=
  { name := "users",
    columns := #[
      Column.pk "id",
      { Column.text "name" with notNull := true, unique := true },
      { Column.int "age" with notNull := true, defaultVal := some (.int 0) },
      Column.real "score",
      { Column.bool "active" with defaultVal := some (.int 1) },
      Column.text "nick"] }

def migrations : Array Migration := #[
  { version := 1, name := "create_users",
    up := #[usersTable.createSql], down := #["DROP TABLE \"users\""] },
  { version := 2, name := "add_posts",
    up := #["CREATE TABLE \"posts\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT, " ++
             "\"user_id\" INTEGER NOT NULL REFERENCES users(id), " ++
             "\"title\" TEXT NOT NULL)"],
    down := #["DROP TABLE \"posts\""] }]

def main : IO Unit := do
  emit "schema_migrations" schemaMigrationsDdl
  -- migration up 1, 2（計畫由 pendingMigrations 產生）
  match pendingMigrations #[] migrations with
  | .error e => throw (IO.userError e)
  | .ok plan =>
    for m in plan do
      for sql in m.up do emit s!"up{m.version}" sql
      emit s!"record{m.version}"
        "INSERT INTO \"schema_migrations\" (\"version\", \"name\") VALUES (?, ?)"
        #[.int m.version, .text m.name]
  -- insert 多列（含引號字串，驗參數綁定）
  match (Insert.many "users" #[
      #[("name", .text "小王"), ("age", .int 30), ("score", .real 88.5),
        ("active", .int 1), ("nick", .text "wang")],
      #[("name", .text "o'brien"), ("age", .int 25), ("score", .real 92.0),
        ("active", .int 1), ("nick", .null)],
      #[("name", .text "小陳"), ("age", .int 17), ("score", .real 60.0),
        ("active", .int 0), ("nick", .null)]]).toSql with
  | .ok (sql, params) => emit "insert_users" sql params
  | .error e => throw (IO.userError e)
  match (Insert.many "posts" #[
      #[("user_id", .int 1), ("title", .text "hello")],
      #[("user_id", .int 1), ("title", .text "lean orm")],
      #[("user_id", .int 2), ("title", .text "sqlite")]]).toSql with
  | .ok (sql, params) => emit "insert_posts" sql params
  | .error e => throw (IO.userError e)
  -- join + group + having
  let (sql, params) := ((Select.fromTable "users")
    |>.columns #["users.name", "COUNT(posts.id) AS n"]
    |>.leftJoin "posts" (Expr.colEq "posts.user_id" "users.id")
    |>.filter (Expr.eq "users.active" (.int 1))
    |>.groupBy #["users.id"]
    |>.having (Expr.gt "COUNT(posts.id)" (.int 1))
    |>.orderBy "users.id").toSql
  emit "join_query" sql params
  -- where/order/limit
  let (sql, params) := ((Select.fromTable "users").columns #["name", "age"]
    |>.filter (Expr.ge "age" (.int 18) &&& Expr.like "name" "小%")
    |>.orderBy "age" .desc |>.limit 10).toSql
  emit "adult_query" sql params
  -- update / delete
  let (sql, params) := ((Update.ofTable "users" #[("age", .int 31)])
    |>.filter (Expr.eq "name" (.text "小王"))).toSql
  emit "update_user" sql params
  let (sql, params) := ((Delete.fromTable "users")
    |>.filter (Expr.lt "age" (.int 18))).toSql
  emit "delete_minor" sql params
  emit "count_users" "SELECT COUNT(*) FROM \"users\""
  emit "age_of_wang" "SELECT \"age\" FROM \"users\" WHERE \"name\" = ?" #[.text "小王"]
  -- rollback migration 2
  match rollbackMigrations #[1, 2] migrations 1 with
  | .error e => throw (IO.userError e)
  | .ok plan =>
    for m in plan do
      for sql in m.down do emit s!"down{m.version}" sql
      emit s!"unrecord{m.version}"
        "DELETE FROM \"schema_migrations\" WHERE \"version\" = ?" #[.int m.version]
  emit "versions" "SELECT \"version\" FROM \"schema_migrations\" ORDER BY \"version\""
  emit "posts_gone"
    "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='posts'"
