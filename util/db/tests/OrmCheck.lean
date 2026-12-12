import DB

open DB

/-! ORM / migration 離線測試（roadmap8 #7）：
    SQL 生成、參數順序、codec、migration 計畫與 mock executor 執行。
    不需 cargo/真實資料庫：`lake env lean --run util/db/tests/OrmCheck.lean` -/

structure Tally where
  total : Nat := 0
  failed : Nat := 0

def check (t : Tally) (name : String) (cond : Bool) : IO Tally := do
  if cond then
    IO.println s!"PASS {name}"
    return { t with total := t.total + 1 }
  else
    IO.println s!"FAIL {name}"
    return { t with total := t.total + 1, failed := t.failed + 1 }

/-- Demo model + 手寫 codec（D7）。 -/
structure User where
  id : Nat
  name : String
  age : Nat
  score : Float
  active : Bool
  nick : Option String
  deriving Repr, DecidableEq

def usersTable : Table :=
  { name := "users",
    columns := #[
      Column.pk "id",
      { Column.text "name" with notNull := true, unique := true },
      { Column.int "age" with notNull := true, defaultVal := some (.int 0) },
      Column.real "score",
      { Column.bool "active" with defaultVal := some (.int 1) },
      Column.text "nick"] }

instance : RowCodec User where
  table := usersTable
  encode u := #[
    ("name", .text u.name), ("age", .int u.age), ("score", .real u.score),
    ("active", ToValue.toValue u.active), ("nick", ToValue.toValue u.nick)]
  decode row := do
    return { id := ← getField row "id", name := ← getField row "name",
             age := ← getField row "age", score := ← getField row "score",
             active := ← getField row "active", nick := ← getField row "nick" }

def migrations : Array Migration := #[
  { version := 2, name := "add_posts",
    up := #[("CREATE TABLE \"posts\" (\"id\" INTEGER PRIMARY KEY, " ++
      "\"user_id\" INTEGER REFERENCES users(id), \"title\" TEXT NOT NULL)")],
    down := #["DROP TABLE \"posts\""] },
  { version := 1, name := "create_users",
    up := #[usersTable.createSql],
    down := #["DROP TABLE \"users\""] },
  { version := 3, name := "index_users_age",
    up := #["CREATE INDEX \"idx_users_age\" ON \"users\" (\"age\")"],
    down := #["DROP INDEX \"idx_users_age\""] }]

/-- Mock executor：記錄所有 (sql, params)，並模擬 schema_migrations 版本表；
    SELECT 一般查詢回傳預置列。 -/
structure MockState where
  log : Array (String × Array Value) := #[]
  applied : Array Nat := #[]
  canned : QueryResult := { columns := #[], rows := #[], rowsAffected := 0,
                             lastInsertRowid := 0 }

def mockExecutor (ref : IO.Ref MockState) : Executor where
  query sql params := do
    ref.modify fun st => { st with log := st.log.push (sql, params) }
    let st ← ref.get
    if sql.startsWith "SELECT \"version\" FROM \"schema_migrations\"" then
      return { columns := #["version"],
               rows := st.applied.map (fun v => #[Value.int (Int.ofNat v)]),
               rowsAffected := 0, lastInsertRowid := 0 }
    else if sql.startsWith "INSERT INTO \"schema_migrations\"" then
      match (params[0]? : Option Value) with
      | some (.int n) =>
        ref.modify fun st => { st with applied := (st.applied.push n.toNat).qsort (· < ·) }
      | _ => pure ()
      return { st.canned with rowsAffected := 1 }
    else if sql.startsWith "DELETE FROM \"schema_migrations\"" then
      match (params[0]? : Option Value) with
      | some (.int n) =>
        ref.modify fun st => { st with applied := st.applied.filter (· != n.toNat) }
      | _ => pure ()
      return { st.canned with rowsAffected := 1 }
    else if sql.startsWith "INSERT INTO" then
      return { st.canned with rowsAffected := 1, lastInsertRowid := 42 }
    else if sql.startsWith "SELECT" then
      return st.canned
    else
      return { st.canned with rowsAffected := 1 }

def main : IO UInt32 := do
  let mut t : Tally := {}

  -- 1) SELECT：where/order/limit/offset + 參數順序
  let q := (Select.fromTable "users").columns #["id", "name"]
    |>.filter (Expr.ge "age" (.int 18) &&& Expr.like "name" "小%")
    |>.orderBy "age" .desc |>.limit 10 |>.offset 20
  let (sql, params) := q.toSql
  t ← check t "select sql" (sql ==
    "SELECT \"id\", \"name\" FROM \"users\" WHERE (\"age\" >= ? AND \"name\" LIKE ?) " ++
    "ORDER BY \"age\" DESC LIMIT ? OFFSET ?")
  t ← check t "select params 順序" (params == #[.int 18, .text "小%", .int 10, .int 20])

  -- 2) JOIN + GROUP BY + HAVING（參數：ON → WHERE → HAVING）
  let q2 := (Select.fromTable "users")
      |>.columns #["users.id", "COUNT(posts.id) AS n"]
      |>.leftJoin "posts" (Expr.colEq "posts.user_id" "users.id")
      |>.filter (Expr.eq "users.active" (.int 1))
      |>.groupBy #["users.id"]
      |>.having (Expr.gt "COUNT(posts.id)" (.int 2))
  let (sql2, params2) := q2.toSql
  t ← check t "join/group/having sql" (sql2 ==
    "SELECT \"users\".\"id\", COUNT(posts.id) AS n FROM \"users\" " ++
    "LEFT JOIN \"posts\" ON \"posts\".\"user_id\" = \"users\".\"id\" " ++
    "WHERE \"users\".\"active\" = ? GROUP BY \"users\".\"id\" " ++
    "HAVING COUNT(posts.id) > ?")
  t ← check t "join params 順序" (params2 == #[.int 1, .int 2])

  -- 3) Expr 雜項：IN / 空 IN / BETWEEN / IS NULL / OR / NOT / 注入防護
  let (sqlIn, pIn) := (Expr.inList "id" #[.int 1, .int 2, .int 3]).compile
  t ← check t "in list" (sqlIn == "\"id\" IN (?, ?, ?)" && pIn == #[.int 1, .int 2, .int 3])
  let (sqlEmpty, _) := (Expr.inList "id" #[]).compile
  t ← check t "空 in 恆假" (sqlEmpty == "1 = 0")
  let (sqlB, pB) := (Expr.between "age" (.int 18) (.int 65)).compile
  t ← check t "between" (sqlB == "\"age\" BETWEEN ? AND ?" && pB == #[.int 18, .int 65])
  let (sqlN, _) := (Expr.isNotNull "nick" ||| Expr.not (Expr.eq "name" (.text "x'; DROP TABLE users;--"))).compile
  t ← check t "值不進 sql 字串（防注入）"
    (sqlN == "(\"nick\" IS NOT NULL OR NOT (\"name\" = ?))")
  t ← check t "識別字跳脫" (quoteIdent "we\"ird" == "\"we\"\"ird\"")

  -- 4) INSERT 多列 + RETURNING；欄位不一致報錯
  match (Insert.many "users" #[
      #[("name", .text "小王"), ("age", .int 30)],
      #[("name", .text "小李"), ("age", .int 25)]] |>.returning #["id"]).toSql with
  | .ok (sql, params) =>
    t ← check t "insert many sql" (sql ==
      "INSERT INTO \"users\" (\"name\", \"age\") VALUES (?, ?), (?, ?) RETURNING \"id\"")
    t ← check t "insert params" (params == #[.text "小王", .int 30, .text "小李", .int 25])
  | .error e => t ← check t s!"insert many 不應失敗：{e}" false
  t ← check t "insert 欄位不一致報錯"
    (match (Insert.many "users" #[#[("name", .text "a")], #[("age", .int 1)]]).toSql with
     | .error _ => true | .ok _ => false)

  -- 5) UPDATE / DELETE
  let (sqlU, pU) := ((Update.ofTable "users" #[("age", .int 31), ("nick", .null)])
    |>.filter (Expr.eq "name" (.text "小王"))).toSql
  t ← check t "update sql+params" (sqlU ==
    "UPDATE \"users\" SET \"age\" = ?, \"nick\" = ? WHERE \"name\" = ?" &&
    pU == #[.int 31, .null, .text "小王"])
  let (sqlD, pD) := ((Delete.fromTable "users")
    |>.filter (Expr.lt "age" (.int 18))).toSql
  t ← check t "delete sql+params" (sqlD ==
    "DELETE FROM \"users\" WHERE \"age\" < ?" && pD == #[.int 18])

  -- 6) schema DDL：default / unique / references
  t ← check t "createSql 含 DEFAULT/UNIQUE"
    ((usersTable.createSql.splitOn "DEFAULT 0").length > 1 &&
     (usersTable.createSql.splitOn "UNIQUE").length > 1 &&
     (usersTable.createSql.splitOn "DEFAULT 1").length > 1)
  t ← check t "text literal 跳脫" (Value.toSqlLiteral (.text "a'b") == "'a''b'")

  -- 7) codec round-trip + 型別錯誤
  let u : User := { id := 7, name := "小王", age := 30, score := 88.5,
                     active := true, nick := none }
  let encoded := RowCodec.encode u
  match RowCodec.decode (α := User) (#[("id", .int 7)] ++ encoded) with
  | .ok u2 => t ← check t "codec round-trip" (u2 == u)
  | .error e => t ← check t s!"codec round-trip 失敗：{e}" false
  t ← check t "decode 缺欄位報錯"
    (match RowCodec.decode (α := User) #[("id", .int 1)] with
     | .error _ => true | .ok _ => false)
  t ← check t "FromValue Nat 拒負數"
    (match (FromValue.fromValue (.int (-3)) : Except String Nat) with
     | .error _ => true | .ok _ => false)
  t ← check t "FromValue Bool 拒 2"
    (match (FromValue.fromValue (.int 2) : Except String Bool) with
     | .error _ => true | .ok _ => false)

  -- 8) migration 純計畫：排序 / 冪等 / 重複 / 缺漏 / 回滾順序
  match pendingMigrations #[] migrations with
  | .ok plan => t ← check t "pending 依版本升冪" (plan.map (·.version) == #[1, 2, 3])
  | .error e => t ← check t s!"pending 失敗：{e}" false
  match pendingMigrations #[1, 2, 3] migrations with
  | .ok plan => t ← check t "pending 冪等（全套用→空）" plan.isEmpty
  | .error e => t ← check t s!"pending 冪等失敗：{e}" false
  match pendingMigrations #[1] migrations with
  | .ok plan => t ← check t "pending 部分套用" (plan.map (·.version) == #[2, 3])
  | .error e => t ← check t s!"pending 部分失敗：{e}" false
  t ← check t "版本重複報錯"
    (match validateMigrations (migrations.push migrations[0]!) with
     | .error _ => true | .ok _ => false)
  t ← check t "已套用版本缺漏報錯"
    (match pendingMigrations #[99] migrations with
     | .error _ => true | .ok _ => false)
  match rollbackMigrations #[1, 2, 3] migrations 1 with
  | .ok plan => t ← check t "rollback 降冪到 target" (plan.map (·.version) == #[3, 2])
  | .error e => t ← check t s!"rollback 失敗：{e}" false
  t ← check t "rollback 未定義 target 報錯"
    (match rollbackMigrations #[1, 2, 3] migrations 99 with
     | .error _ => true | .ok _ => false)

  -- 9) mock executor：migrateUp / 冪等重跑 / status / migrateDown
  let ref ← IO.mkRef ({} : MockState)
  let ex := mockExecutor ref
  let applied1 ← ex.migrateUp migrations
  t ← check t "migrateUp 套用 1,2,3" (applied1 == #[1, 2, 3])
  let st ← ref.get
  t ← check t "每 migration 一交易（BEGIN×3）"
    ((st.log.filter (·.1 == "BEGIN")).size == 3 &&
     (st.log.filter (·.1 == "COMMIT")).size == 3)
  let applied2 ← ex.migrateUp migrations
  t ← check t "migrateUp 重跑冪等" applied2.isEmpty
  let (done, pending) ← ex.migrationStatus migrations
  t ← check t "status" (done == #[1, 2, 3] && pending.isEmpty)
  let reverted ← ex.migrateDown migrations 1
  t ← check t "migrateDown 回滾 3,2" (reverted == #[3, 2])
  let (done2, pending2) ← ex.migrationStatus migrations
  t ← check t "回滾後 status" (done2 == #[1] && pending2 == #[2, 3])
  let st2 ← ref.get
  t ← check t "down 語句有執行"
    (st2.log.any (·.1 == "DROP INDEX \"idx_users_age\"") &&
     st2.log.any (·.1 == "DROP TABLE \"posts\""))

  -- 10) mock executor：insertOne / fetchAll 經 codec
  let ref2 ← IO.mkRef ({ canned :=
    { columns := #["id", "name", "age", "score", "active", "nick"],
      rows := #[#[.int 7, .text "小王", .int 30, .real 88.5, .int 1, .null]],
      rowsAffected := 0, lastInsertRowid := 0 } } : MockState)
  let ex2 := mockExecutor ref2
  let rowid ← ex2.insertOne u
  t ← check t "insertOne rowid" (rowid == 42)
  let st3 ← ref2.get
  t ← check t "insertOne sql/params"
    (st3.log[0]!.1 == "INSERT INTO \"users\" (\"name\", \"age\", \"score\", \"active\", \"nick\") VALUES (?, ?, ?, ?, ?)" &&
     st3.log[0]!.2 == #[.text "小王", .int 30, .real 88.5, .int 1, .null])
  let fetched ← ex2.fetchAll (RowCodec.selectQuery (α := User)
    |>.filter (Expr.ge "age" (.int 18)))
  t ← check t "fetchAll decode" (fetched == #[u])

  -- 11) 交易回滾：executor 在特定語句擲錯 → ROLLBACK 被記錄
  let ref3 ← IO.mkRef ({} : MockState)
  let failing : Executor := { query := fun sql params => do
      ref3.modify fun st => { st with log := st.log.push (sql, params) }
      if sql == "BOOM" then throw (IO.userError "boom")
      return { columns := #[], rows := #[], rowsAffected := 1, lastInsertRowid := 0 } }
  let _ ← try
      failing.transaction fun tx => do
        let _ ← tx.execSql "INSERT INTO \"users\" (\"name\") VALUES (?)" #[.text "x"]
        let _ ← tx.execSql "BOOM"
    catch _ => pure ()
  let st4 ← ref3.get
  t ← check t "交易失敗 ROLLBACK"
    (st4.log.map (·.1) == #["BEGIN",
      "INSERT INTO \"users\" (\"name\") VALUES (?)", "BOOM", "ROLLBACK"])

  IO.println s!"{t.total - t.failed}/{t.total} PASS"
  return if t.failed == 0 then 0 else 1
