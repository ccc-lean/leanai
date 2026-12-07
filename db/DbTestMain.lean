import DB
open DB

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def main : IO Unit := do
  let mut results : Array Bool := #[]

  -- 1) 記憶體資料庫：建表、插入、查詢
  let conn ← Conn.openSqlite ":memory:"
  let t : Table :=
    { name := "items",
      columns := #[
        { name := "id", colType := "INTEGER", primaryKey := true, autoincrement := true },
        { name := "name", colType := "TEXT", notNull := true },
        { name := "qty", colType := "INTEGER" },
        { name := "price", colType := "REAL" }] }
  conn.createTable t
  let id1 ← conn.insertRow t #[.text "蘋果", .int 5, .real 12.5]
  let id2 ← conn.insertRow t #[.text "香蕉", .int 8, .real 3.75]
  results := results.push (← check "rowid 遞增" (id1 == 1 && id2 == 2))

  -- 2) 參數化查詢（含引號跳脫）
  let _ ← conn.insertRow t #[.text "含'引號'", .int 1, .real 1.0]
  let rows ← conn.selectWhere t "name = ?" #[.text "含'引號'"]
  let nameOk := rows.any (fun p => p.1 == "name" && p.2 == .text "含'引號'")
  results := results.push (← check "參數化查詢與引號跳脫（1 列 × 4 欄、引號完整）"
    (rows.size == t.columns.size * 1 && nameOk))

  -- 3) 型別往返：int / real / text / null
  let r ← conn.query "SELECT qty, price, name, NULL AS missing FROM items WHERE id = ?" #[.int id1]
  let row := r.rows[0]!
  results := results.push (← check "型別往返（int/real/text/null）"
    (row[0]! == .int 5 && row[1]! == .real 12.5 && row[2]! == .text "蘋果" && row[3]! == .null))

  -- 4) 欄位名稱
  results := results.push (← check "查詢欄位名稱"
    (r.columns == #["qty", "price", "name", "missing"]))

  -- 5) UPDATE 與 rowsAffected
  let n ← conn.updateWhere t #[("qty", .int 99)] "name = ?" #[.text "香蕉"]
  results := results.push (← check "updateWhere rowsAffected = 1" (n == 1))

  -- 6) 交易 COMMIT
  let t2 : Table := { name := "logs", columns := #[{ name := "msg", colType := "TEXT" }] }
  conn.createTable t2
  try
    conn.transaction fun tx => do
      let _ ← tx.insertRow t2 #[.text "a"]
      let _ ← tx.insertRow t2 #[.text "b"]
    let logs ← conn.selectAll t2
    results := results.push (← check "交易 COMMIT（2 筆 × 1 欄 = 2 對）" (logs.size == 2))
  catch e => results := results.push (← check s!"交易 COMMIT 失敗：{e}" false)

  -- 7) 交易 ROLLBACK（SQL 錯誤 → 例外 → 回滾）
  try IO.FS.removeFile "/tmp/leanai_db_test/persist.db" catch _ => pure ()  -- 不存在則略過
  let rollbackOk ← try
    let _ ← conn.transaction fun tx => do
      let _ ← tx.insertRow t2 #[.text "c"]
      let _ ← tx.query "INSERT INTO 不存在的表 VALUES (1)"
      pure ()
    pure false
  catch _ => pure true
  let logs2 ← conn.selectAll t2
  results := results.push (← check "交易 ROLLBACK（c 未寫入）" (rollbackOk && logs2.size == 2))

  -- 8) 錯誤訊息（SQL 語法錯誤）
  let errMsg ← try
    let _ ← conn.query "SELECT * FROM 不存在的表"
    pure ""
  catch e => pure (toString e)
  results := results.push (← check "錯誤會擲出且含訊息" (errMsg != ""))

  -- 9) deleteWhere
  let d ← conn.deleteWhere t "qty >= ?" #[.int 1]
  results := results.push (← check "deleteWhere rowsAffected" (d == 3))

  conn.close

  -- 10) 檔案資料庫持久化
  IO.FS.createDirAll "/tmp/leanai_db_test"
  let c1 ← Conn.openSqlite "/tmp/leanai_db_test/persist.db"
  c1.createTable t2
  let _ ← c1.insertRow t2 #[.text "persisted"]
  c1.close
  let c2 ← Conn.openSqlite "/tmp/leanai_db_test/persist.db" (create := false)
  let persisted ← c2.selectAll t2
  results := results.push (← check "檔案資料庫持久化（1 列 × 1 欄 = 1 對）" (persisted.size == 1))
  c2.close

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
