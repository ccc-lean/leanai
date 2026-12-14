import DB
open DB

/-- 示範：建立表格、插入、查詢、交易與更新。 -/
def main : IO Unit := do
  let conn ← Conn.openSqlite ":memory:"
  let users : Table :=
    { name := "users",
      columns := #[
        { name := "id", colType := "INTEGER", primaryKey := true, autoincrement := true },
        { name := "name", colType := "TEXT", notNull := true },
        { name := "score", colType := "REAL" }] }
  conn.createTable users

  let id1 ← conn.insertRow users #[.text "小王", .real 88.5]
  let id2 ← conn.insertRow users #[.text "小李", .int 72]
  IO.println s!"插入 rowid：{id1}, {id2}"

  let _ ← conn.updateWhere users #[("score", .real 95.0)] "name = ?" #[.text "小李"]

  let rows ← conn.selectWhere users "score >= ?" #[.int 80]
  for row in rows do
    IO.println s!"  {row.1} = {repr row.2}"

  -- 交易：兩個動作一起成功
  conn.transaction fun tx => do
    let _ ← tx.insertRow users #[.text "小張", .int 60]
    let _ ← tx.insertRow users #[.text "小陳", .real 99.0]
  let all ← conn.selectAll users
  IO.println s!"共 {all.size / users.columns.size} 筆資料"

  let deleted ← conn.deleteWhere users "name = ?" #[.text "小張"]
  IO.println s!"刪除 {deleted} 筆"
  conn.close
