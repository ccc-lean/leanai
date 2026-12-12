import DB.Value
import DB.Conn
import DB.Core

/-! # ORM 層：型別化 query builder + row codec（roadmap8 #7，決策 D7 手寫 codec 先行）

設計原則：

- **純函數生成 SQL**：所有 builder 的 `toSql` 回傳 `(sql, params)`，
  值一律以 `?` 佔位符綁定、絕不字串內插（防注入）；識別字（表名/欄名）
  以雙引號引用並跳脫。SQL 生成不需資料庫即可離線測試。
- **執行層抽象 `Executor`**：`Conn.executor` 接既有 Rust/sqlx FFI；
  測試可用 mock executor 記錄 SQL+參數，不需 cargo 即可驗證。
- **手寫 codec**：`RowCodec α` 由使用者手寫 `encode`/`decode`
  （derive macro 列後續，D7）；欄位值轉換用 `ToValue`/`FromValue` 型別類別。
- 交易：`Executor.transaction`（BEGIN/COMMIT/ROLLBACK），
  與 `Conn.transaction` 同語意但對 mock 也成立。

範例見 `util/db/examples/OrmDemo.lean` 與 README。 -/

namespace DB

/-- 引用識別字：`"users"`；限定名 `"u"."id"`。嵌入的雙引號加倍跳脫。
    含 `(` 者視為原始 SQL 片段（如 `COUNT(posts.id) AS n`）原樣通過，
    呼叫端自負其安全性——值仍應走 `?` 參數。 -/
def quoteIdent (s : String) : String :=
  if s.contains '(' then s
  else
    let parts := s.splitOn "."
    String.intercalate "." (parts.map fun p =>
      if p == "*" then "*" else "\"" ++ p.replace "\"" "\"\"" ++ "\"")

/-! ## 欄位建構子（schema DSL 的便利寫法） -/

namespace Column

def int (name : String) : Column := { name, colType := "INTEGER" }
def real (name : String) : Column := { name, colType := "REAL" }
def text (name : String) : Column := { name, colType := "TEXT" }
/-- 布林以 INTEGER 0/1 儲存（SQLite 無原生 bool）。 -/
def bool (name : String) : Column := { name, colType := "INTEGER" }
def pk (name : String) : Column :=
  { name, colType := "INTEGER", primaryKey := true, autoincrement := true }

end Column

/-! ## WHERE / ON / HAVING 運算式 AST -/

/-- 條件運算式。`lit` 的值編譯為 `?` 參數，不進 SQL 字串。 -/
inductive Expr where
  | col (name : String)
  | lit (v : Value)
  | cmp (op : String) (a b : Expr)
  | nullCheck (a : Expr) (neg : Bool)
  | likeOp (a : Expr) (pattern : String)
  | inOp (a : Expr) (vals : Array Value)
  | betweenOp (a : Expr) (lo hi : Value)
  | and (a b : Expr)
  | or (a b : Expr)
  | not (a : Expr)
  deriving Repr

namespace Expr

/-- 編譯為 `(sql片段, 參數)`，參數依出現順序。 -/
def compile : Expr → String × Array Value
  | .col n => (quoteIdent n, #[])
  | .lit v => ("?", #[v])
  | .cmp op a b =>
    let (sa, pa) := a.compile
    let (sb, pb) := b.compile
    (s!"{sa} {op} {sb}", pa ++ pb)
  | .nullCheck a neg =>
    let (sa, pa) := a.compile
    (sa ++ (if neg then " IS NOT NULL" else " IS NULL"), pa)
  | .likeOp a pat =>
    let (sa, pa) := a.compile
    (s!"{sa} LIKE ?", pa.push (.text pat))
  | .inOp a vals =>
    let (sa, pa) := a.compile
    if vals.isEmpty then ("1 = 0", pa)  -- 空 IN 恆假，避免 `IN ()` 語法錯誤
    else
      let ph := String.intercalate ", " ((List.range vals.size).map fun _ => "?")
      (s!"{sa} IN ({ph})", pa ++ vals)
  | .betweenOp a lo hi =>
    let (sa, pa) := a.compile
    (s!"{sa} BETWEEN ? AND ?", pa ++ #[lo, hi])
  | .and a b =>
    let (sa, pa) := a.compile
    let (sb, pb) := b.compile
    (s!"({sa} AND {sb})", pa ++ pb)
  | .or a b =>
    let (sa, pa) := a.compile
    let (sb, pb) := b.compile
    (s!"({sa} OR {sb})", pa ++ pb)
  | .not a =>
    let (sa, pa) := a.compile
    (s!"NOT ({sa})", pa)

-- 欄位與值比較（最常用）
def eq (colName : String) (v : Value) : Expr := .cmp "=" (.col colName) (.lit v)
def ne (colName : String) (v : Value) : Expr := .cmp "<>" (.col colName) (.lit v)
def lt (colName : String) (v : Value) : Expr := .cmp "<" (.col colName) (.lit v)
def le (colName : String) (v : Value) : Expr := .cmp "<=" (.col colName) (.lit v)
def gt (colName : String) (v : Value) : Expr := .cmp ">" (.col colName) (.lit v)
def ge (colName : String) (v : Value) : Expr := .cmp ">=" (.col colName) (.lit v)

/-- 欄位與欄位比較（JOIN ON 用）。 -/
def colEq (a b : String) : Expr := .cmp "=" (.col a) (.col b)

def isNull (colName : String) : Expr := .nullCheck (.col colName) false
def isNotNull (colName : String) : Expr := .nullCheck (.col colName) true
def like (colName pattern : String) : Expr := .likeOp (.col colName) pattern
def inList (colName : String) (vals : Array Value) : Expr := .inOp (.col colName) vals
def between (colName : String) (lo hi : Value) : Expr := .betweenOp (.col colName) lo hi

end Expr

/-- `a &&& b`：條件 AND（避免與 Bool 的 `&&` 混淆）。 -/
infixr:35 " &&& " => Expr.and
/-- `a ||| b`：條件 OR。 -/
infixr:30 " ||| " => Expr.or

/-! ## SELECT builder -/

inductive JoinKind where
  | inner | left | cross
  deriving Repr, DecidableEq

def JoinKind.sql : JoinKind → String
  | .inner => "INNER JOIN"
  | .left => "LEFT JOIN"
  | .cross => "CROSS JOIN"

structure Join where
  kind : JoinKind
  table : String
  on : Option Expr := none
  deriving Repr

inductive SortDir where
  | asc | desc
  deriving Repr, DecidableEq

def SortDir.sql : SortDir → String
  | .asc => "ASC"
  | .desc => "DESC"

/-- SELECT 查詢（不可變 builder，每個修飾函數回傳新值）。 -/
structure Select where
  table : String
  cols : Array String := #[]          -- 空 = `*`
  isDistinct : Bool := false
  joins : Array Join := #[]
  where_ : Option Expr := none
  groupByCols : Array String := #[]
  havingExpr : Option Expr := none
  orderByCols : Array (String × SortDir) := #[]
  limitN : Option Nat := none
  offsetN : Option Nat := none
  deriving Repr

namespace Select

/-- `Select.fromTable "users"` 起手；其餘以 pipeline 修飾。 -/
def fromTable (table : String) : Select := { table }

def columns (s : Select) (cols : Array String) : Select := { s with cols }
def distinct (s : Select) : Select := { s with isDistinct := true }
def filter (s : Select) (e : Expr) : Select :=
  -- 重複呼叫 filter 以 AND 累積
  { s with where_ := some (match s.where_ with | some w => w &&& e | none => e) }
def join (s : Select) (kind : JoinKind) (table : String) (on : Expr) : Select :=
  { s with joins := s.joins.push { kind, table, on := some on } }
def innerJoin (s : Select) (table : String) (on : Expr) : Select := s.join .inner table on
def leftJoin (s : Select) (table : String) (on : Expr) : Select := s.join .left table on
def crossJoin (s : Select) (table : String) : Select :=
  { s with joins := s.joins.push { kind := .cross, table } }
def groupBy (s : Select) (cols : Array String) : Select := { s with groupByCols := cols }
def having (s : Select) (e : Expr) : Select := { s with havingExpr := some e }
def orderBy (s : Select) (colName : String) (dir : SortDir := .asc) : Select :=
  { s with orderByCols := s.orderByCols.push (colName, dir) }
def limit (s : Select) (n : Nat) : Select := { s with limitN := some n }
def offset (s : Select) (n : Nat) : Select := { s with offsetN := some n }

/-- 編譯為參數化 SQL。參數順序：JOIN ON → WHERE → HAVING → LIMIT → OFFSET。 -/
def toSql (s : Select) : String × Array Value := Id.run do
  let cols := if s.cols.isEmpty then "*"
    else String.intercalate ", " (s.cols.map quoteIdent).toList
  let mut sql := s!"SELECT {if s.isDistinct then "DISTINCT " else ""}{cols} FROM {quoteIdent s.table}"
  let mut params : Array Value := #[]
  for j in s.joins do
    sql := sql ++ s!" {j.kind.sql} {quoteIdent j.table}"
    if let some on := j.on then
      let (frag, ps) := on.compile
      sql := sql ++ s!" ON {frag}"
      params := params ++ ps
  if let some w := s.where_ then
    let (frag, ps) := w.compile
    sql := sql ++ s!" WHERE {frag}"
    params := params ++ ps
  unless s.groupByCols.isEmpty do
    sql := sql ++ " GROUP BY " ++
      String.intercalate ", " (s.groupByCols.map quoteIdent).toList
  if let some h := s.havingExpr then
    let (frag, ps) := h.compile
    sql := sql ++ s!" HAVING {frag}"
    params := params ++ ps
  unless s.orderByCols.isEmpty do
    sql := sql ++ " ORDER BY " ++ String.intercalate ", "
      (s.orderByCols.map fun p => s!"{quoteIdent p.1} {p.2.sql}").toList
  if let some n := s.limitN then
    sql := sql ++ " LIMIT ?"
    params := params.push (.int n)
  if let some n := s.offsetN then
    sql := sql ++ " OFFSET ?"
    params := params.push (.int n)
  return (sql, params)

end Select

/-! ## INSERT / UPDATE / DELETE builder -/

structure Insert where
  table : String
  rows : Array (Array (String × Value))  -- 每列欄位集須一致（以第一列為準）
  returningCols : Array String := #[]
  deriving Repr

namespace Insert

def into (table : String) (row : Array (String × Value)) : Insert :=
  { table, rows := #[row] }
def many (table : String) (rs : Array (Array (String × Value))) : Insert :=
  { table, rows := rs }
def returning (i : Insert) (cols : Array String) : Insert := { i with returningCols := cols }

def toSql (i : Insert) : Except String (String × Array Value) := do
  let first ← i.rows[0]?.elim (throw "insert: 至少需要一列") pure
  let cols := first.map (·.1)
  let mut params : Array Value := #[]
  let mut groups : Array String := #[]
  for row in i.rows do
    unless row.map (·.1) == cols do
      throw "insert: 各列欄位集不一致"
    groups := groups.push
      ("(" ++ String.intercalate ", " ((List.range cols.size).map fun _ => "?") ++ ")")
    params := params ++ row.map (·.2)
  let mut sql := s!"INSERT INTO {quoteIdent i.table} " ++
    s!"({String.intercalate ", " (cols.map quoteIdent).toList}) VALUES " ++
    String.intercalate ", " groups.toList
  unless i.returningCols.isEmpty do
    sql := sql ++ " RETURNING " ++
      String.intercalate ", " (i.returningCols.map quoteIdent).toList
  return (sql, params)

end Insert

structure Update where
  table : String
  sets : Array (String × Value)
  where_ : Option Expr := none
  deriving Repr

namespace Update

def ofTable (name : String) (sets : Array (String × Value)) : Update :=
  { table := name, sets }
def filter (u : Update) (e : Expr) : Update := { u with where_ := some e }

/-- 參數順序：SET 值 → WHERE 參數。無 WHERE 時更新全表（呼叫端自負）。 -/
def toSql (u : Update) : String × Array Value :=
  let setClause := String.intercalate ", "
    (u.sets.map fun p => s!"{quoteIdent p.1} = ?").toList
  let base := s!"UPDATE {quoteIdent u.table} SET {setClause}"
  let params := u.sets.map (·.2)
  match u.where_ with
  | some w =>
    let (frag, ps) := w.compile
    (s!"{base} WHERE {frag}", params ++ ps)
  | none => (base, params)

end Update

structure Delete where
  table : String
  where_ : Option Expr := none
  deriving Repr

namespace Delete

def fromTable (table : String) : Delete := { table }
def filter (d : Delete) (e : Expr) : Delete := { d with where_ := some e }

/-- 無 WHERE 時刪除全表（呼叫端自負）。 -/
def toSql (d : Delete) : String × Array Value :=
  match d.where_ with
  | some w =>
    let (frag, ps) := w.compile
    (s!"DELETE FROM {quoteIdent d.table} WHERE {frag}", ps)
  | none => (s!"DELETE FROM {quoteIdent d.table}", #[])

end Delete

/-! ## 值 codec（ToValue / FromValue） -/

class ToValue (α : Type) where
  toValue : α → Value

class FromValue (α : Type) where
  fromValue : Value → Except String α

instance : ToValue Value := ⟨id⟩
instance : FromValue Value := ⟨fun v => .ok v⟩
instance : ToValue Int := ⟨.int⟩
instance : FromValue Int where
  fromValue
    | .int n => .ok n
    | .real x => .ok x.toInt64.toInt
    | v => .error s!"預期 INTEGER，得到 {repr v}"
instance : ToValue Nat := ⟨fun n => .int n⟩
instance : FromValue Nat where
  fromValue
    | .int n => if n ≥ 0 then .ok n.toNat else .error s!"負數 {n} 無法轉 Nat"
    | v => .error s!"預期 INTEGER，得到 {repr v}"
instance : ToValue Float := ⟨.real⟩
instance : FromValue Float where
  fromValue
    | .real x => .ok x
    | .int n => .ok (Float.ofInt n)
    | v => .error s!"預期 REAL，得到 {repr v}"
instance : ToValue String := ⟨.text⟩
instance : FromValue String where
  fromValue
    | .text s => .ok s
    | v => .error s!"預期 TEXT，得到 {repr v}"
instance : ToValue Bool := ⟨fun b => .int (if b then 1 else 0)⟩
instance : FromValue Bool where
  fromValue
    | .int 0 => .ok false
    | .int 1 => .ok true
    | v => .error s!"預期 0/1 布林，得到 {repr v}"
instance [ToValue α] : ToValue (Option α) :=
  ⟨fun o => match o with | some a => ToValue.toValue a | none => .null⟩
instance [FromValue α] : FromValue (Option α) where
  fromValue
    | .null => .ok none
    | v => (FromValue.fromValue v).map some

/-- 由 `(欄名, 值)` 列取欄位並轉型（codec decode 的組合子）。 -/
def getField (row : Array (String × Value)) (name : String) [FromValue α] :
    Except String α := do
  let v ← match row.find? (·.1 == name) with
    | some p => pure p.2
    | none => throw s!"列中缺少欄位 {name}"
  FromValue.fromValue v

/-! ## Row codec（手寫，D7） -/

/-- Lean structure ↔ 資料列的手寫對映。`encode` 決定 INSERT 的欄位集
    （通常省略 autoincrement 主鍵）；`decode` 讀 SELECT 回來的欄位。 -/
class RowCodec (α : Type) where
  table : Table
  encode : α → Array (String × Value)
  decode : Array (String × Value) → Except String α

def RowCodec.insertQuery [RowCodec α] (a : α) : Insert :=
  Insert.into (RowCodec.table (α := α)).name (RowCodec.encode a)

def RowCodec.selectQuery [RowCodec α] : Select :=
  (Select.fromTable (RowCodec.table (α := α)).name).columns
    ((RowCodec.table (α := α)).columns.map (·.name))

/-! ## 執行層 -/

/-- 執行抽象：給 SQL+參數回結果。真實後端是 `Conn`，測試用 mock。 -/
structure Executor where
  query : String → Array Value → IO QueryResult

def Conn.executor (c : Conn) : Executor := ⟨fun sql params => c.query sql params⟩

namespace Executor

def execSql (e : Executor) (sql : String) (params : Array Value := #[]) : IO Nat := do
  let r ← e.query sql params
  return r.rowsAffected

/-- 交易：成功 COMMIT、例外 ROLLBACK（與 `Conn.transaction` 同語意）。 -/
def transaction (e : Executor) (f : Executor → IO α) : IO α := do
  let _ ← e.execSql "BEGIN"
  try
    let r ← f e
    let _ ← e.execSql "COMMIT"
    return r
  catch err =>
    let _ ← e.execSql "ROLLBACK"
    throw err

def runSelect (e : Executor) (s : Select) : IO QueryResult := do
  let (sql, params) := s.toSql
  e.query sql params

/-- 查詢並以 codec 解碼每一列。 -/
def fetchAll [RowCodec α] (e : Executor) (s : Select) : IO (Array α) := do
  let r ← e.runSelect s
  r.rows.mapM fun row => do
    let named := r.columns.zip row
    match RowCodec.decode named with
    | .ok a => pure a
    | .error msg => throw (IO.userError s!"decode 失敗：{msg}")

/-- 插入一筆 model，回傳 rowid。 -/
def insertOne [RowCodec α] (e : Executor) (a : α) : IO Int := do
  match (RowCodec.insertQuery a).toSql with
  | .ok (sql, params) =>
    let r ← e.query sql params
    return r.lastInsertRowid
  | .error msg => throw (IO.userError msg)

/-- 執行 UPDATE，回傳受影響列數。 -/
def runUpdate (e : Executor) (u : Update) : IO Nat := do
  let (sql, params) := u.toSql
  e.execSql sql params

/-- 執行 DELETE，回傳受影響列數。 -/
def runDelete (e : Executor) (d : Delete) : IO Nat := do
  let (sql, params) := d.toSql
  e.execSql sql params

end Executor

end DB
