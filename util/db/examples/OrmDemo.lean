import DB

open DB

/-! ORM demo（roadmap8 #7）：schema DSL + query builder + codec + migration。

    本 demo 以 mock executor 印出生成的 SQL+參數，不需 cargo 即可跑：
      `lake env lean --run util/db/examples/OrmDemo.lean`

    真實使用時把 `mock` 換成 `(← Conn.openSqlite "app.db").executor`
    （需先 `sh util/db/build.sh` 建 Rust 後端，其餘程式碼不變）。 -/

structure User where
  id : Nat
  name : String
  age : Nat
  active : Bool
  deriving Repr

instance : RowCodec User where
  table :=
    { name := "users",
      columns := #[
        Column.pk "id",
        { Column.text "name" with notNull := true, unique := true },
        { Column.int "age" with notNull := true, defaultVal := some (.int 0) },
        { Column.bool "active" with defaultVal := some (.int 1) }] }
  encode u := #[("name", .text u.name), ("age", .int u.age),
                ("active", ToValue.toValue u.active)]
  decode row := do
    return { id := ← getField row "id", name := ← getField row "name",
             age := ← getField row "age", active := ← getField row "active" }

def migrations : Array Migration := #[
  { version := 1, name := "create_users",
    up := #[(RowCodec.table (α := User)).createSql],
    down := #["DROP TABLE \"users\""] },
  { version := 2, name := "add_posts",
    up := #["CREATE TABLE \"posts\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT, " ++
             "\"user_id\" INTEGER NOT NULL REFERENCES users(id), " ++
             "\"title\" TEXT NOT NULL)"],
    down := #["DROP TABLE \"posts\""] }]

/-- Mock executor：印出 SQL+參數，SELECT 回傳兩列假資料。 -/
def mock : Executor where
  query sql params := do
    IO.println s!"SQL: {sql}"
    unless params.isEmpty do IO.println s!"  params: {repr params}"
    if sql.startsWith "SELECT \"version\"" then
      return { columns := #["version"], rows := #[], rowsAffected := 0,
               lastInsertRowid := 0 }
    else if sql.startsWith "SELECT" then
      return { columns := #["id", "name", "age", "active"],
               rows := #[#[.int 1, .text "小王", .int 30, .int 1],
                         #[.int 2, .text "小李", .int 25, .int 1]],
               rowsAffected := 0, lastInsertRowid := 0 }
    else
      return { columns := #[], rows := #[], rowsAffected := 1, lastInsertRowid := 1 }

def main : IO Unit := do
  IO.println "== migration up =="
  let applied ← mock.migrateUp migrations
  IO.println s!"套用版本：{applied}"

  IO.println "\n== insertOne（codec encode）=="
  let _ ← mock.insertOne ({ id := 0, name := "小王", age := 30, active := true } : User)

  IO.println "\n== fetchAll（builder + codec decode）=="
  let adults : Array User ← mock.fetchAll (RowCodec.selectQuery (α := User)
    |>.filter (Expr.ge "age" (.int 18) &&& Expr.eq "active" (.int 1))
    |>.orderBy "age" .desc |>.limit 10)
  for u in adults do IO.println s!"  {repr u}"

  IO.println "\n== join + group by + having =="
  let q := (Select.fromTable "users")
    |>.columns #["users.name", "COUNT(posts.id) AS n"]
    |>.leftJoin "posts" (Expr.colEq "posts.user_id" "users.id")
    |>.groupBy #["users.id"]
    |>.having (Expr.gt "COUNT(posts.id)" (.int 0))
  let _ ← mock.runSelect q

  IO.println "\n== update / delete =="
  let _ ← mock.runUpdate ((Update.ofTable "users" #[("age", .int 31)])
    |>.filter (Expr.eq "name" (.text "小王")))
  let _ ← mock.runDelete ((Delete.fromTable "users")
    |>.filter (Expr.lt "age" (.int 18)))
