import DB.Value
import DB.Conn

/-! # SQLAlchemy 風格的表格 DSL（Core 層）

宣告 `Table`/`Column`，產生 DDL 與參數化的 DML；查詢結果直接映射回 `Value`。
`WHERE` 條件在 v1 以文字＋參數提供（完整運算式語言之後再加入）。 -/

namespace DB

/-- 欄位定義。`colType` 為 SQL 型別名（INTEGER／REAL／TEXT）。 -/
structure Column where
  name : String
  colType : String := "TEXT"
  primaryKey : Bool := false
  autoincrement : Bool := false
  notNull : Bool := false
  unique : Bool := false
  /-- `DEFAULT` 值（DDL 字面值，經 `Value.toSqlLiteral` 跳脫）。 -/
  defaultVal : Option Value := none
  /-- 外鍵目標，形如 `"users(id)"`，產生 `REFERENCES users(id)`。 -/
  references : Option String := none
  deriving Repr

/-- 表格定義。 -/
structure Table where
  name : String
  columns : Array Column
  deriving Repr

/-- 單一欄位的 DDL 片段。 -/
def colDef (c : Column) : String :=
  let pk := if c.primaryKey then
    " PRIMARY KEY" ++ (if c.autoincrement && c.colType == "INTEGER" then " AUTOINCREMENT" else "")
    else ""
  let nn := if c.notNull then " NOT NULL" else ""
  let uq := if c.unique then " UNIQUE" else ""
  let df := match c.defaultVal with
    | some v => s!" DEFAULT {v.toSqlLiteral}"
    | none => ""
  let rf := match c.references with
    | some r => s!" REFERENCES {r}"
    | none => ""
  s!"  {c.name} {c.colType}{pk}{nn}{uq}{df}{rf}"

/-- 產生 `CREATE TABLE IF NOT EXISTS`。 -/
def Table.createSql (t : Table) : String :=
  s!"CREATE TABLE IF NOT EXISTS {t.name} (\n" ++
    String.intercalate ",\n" ((t.columns.map colDef).toList) ++ "\n)"

/-- 欄位名稱清單（不含 autoincrement 主鍵，插入時省略）。 -/
def Table.insertColumns (t : Table) : Array Column :=
  t.columns.filter (fun c => !(c.autoincrement && c.primaryKey))

/-- 產生 `INSERT INTO ... VALUES (?, ?, ...)`。 -/
def Table.insertSql (t : Table) : String :=
  let cols := t.insertColumns
  let placeholders := String.intercalate ", " ((List.range cols.size).map (fun _ => "?"))
  s!"INSERT INTO {t.name} ({String.intercalate ", " (cols.map (·.name)).toList}) " ++
    s!"VALUES ({placeholders})"

/-- 產生 `SELECT ... FROM ...`（可附 WHERE）。 -/
def Table.selectSql (t : Table) (whereClause : Option String := none) : String :=
  let cols := String.intercalate ", " (t.columns.map (·.name)).toList
  match whereClause with
  | some w => s!"SELECT {cols} FROM {t.name} WHERE {w}"
  | none => s!"SELECT {cols} FROM {t.name}"

namespace Conn

/-- 建立表格（IF NOT EXISTS）。 -/
def createTable (c : Conn) (t : Table) : IO Unit := do
  let _ ← c.exec (t.createSql)

/-- 插入一列：`vals` 對應 `Table.insertColumns` 的順序。回傳新列的 rowid。 -/
def insertRow (c : Conn) (t : Table) (vals : Array Value) : IO Int := do
  let cols := t.insertColumns
  unless vals.size == cols.size do
    throw (IO.userError s!"insertRow: {t.name} 需要 {cols.size} 個值，但得到 {vals.size} 個")
  let r ← c.query (t.insertSql) vals
  return r.lastInsertRowid

/-- 插入多列（單一交易）。 -/
def insertRows (c : Conn) (t : Table) (rows : Array (Array Value)) : IO Unit :=
  c.transaction fun tx => do
    for vals in rows do
      let _ ← tx.insertRow t vals

/-- 全表查詢，結果以欄位名稱對應值。 -/
def selectAll (c : Conn) (t : Table) : IO (Array (String × Value)) := do
  let r ← c.query (t.selectSql)
  return (r.rows.flatMap fun row => (t.columns.zip row).map fun p => (p.1.name, p.2))

/-- 依 WHERE 條件查詢（條件內可用 `?` 佔位符配 `params`）。 -/
def selectWhere (c : Conn) (t : Table) (whereClause : String) (params : Array Value := #[]) :
    IO (Array (String × Value)) := do
  let r ← c.query (t.selectSql (some whereClause)) params
  return (r.rows.flatMap fun row => (t.columns.zip row).map fun p => (p.1.name, p.2))

/-- 依 WHERE 條件刪除，回傳刪除列數。 -/
def deleteWhere (c : Conn) (t : Table) (whereClause : String) (params : Array Value := #[]) :
    IO Nat := do
  let r ← c.query s!"DELETE FROM {t.name} WHERE {whereClause}" params
  return r.rowsAffected

/-- 依 WHERE 條件更新指定欄位，回傳受影響列數。 -/
def updateWhere (c : Conn) (t : Table) (sets : Array (String × Value))
    (whereClause : String) (whereParams : Array Value := #[]) : IO Nat := do
  let setClause := String.intercalate ", "
    (sets.map fun p => s!"{p.1} = ?").toList
  let params := (sets.map (·.2)) ++ whereParams
  let r ← c.query s!"UPDATE {t.name} SET {setClause} WHERE {whereClause}" params
  return r.rowsAffected

end Conn

end DB
