# db：SQLAlchemy 風格的資料庫套件（先支援 SQLite，之後 PostgreSQL）

[English](README.md) | [繁體中文](README.tw.md)

leanai 的資料庫存取套件，API 對齊 Python SQLAlchemy 的 Core 層：宣告表格、產生 DDL、
以參數化查詢存取資料並映射回 Lean 型別。驅動層是 **Rust（sqlx + tokio）**，
透過小型的 C ABI FFI 呼叫（與 `leanweb/tls` 相同模式），Lean 端為同步 API。

- 今天支援 SQLite（sqlx 內建 `libsqlite3-sys`，不需系統安裝）。
- PostgreSQL 是下一個目標：Rust 端的驅動列舉與 URL 分派已預留；Lean 端 API 不變。

## 目錄結構

```
util/db/
├── DB.lean            # 總入口
├── DB/
│   ├── Value.lean     # Value 型別（null / int / real / text）+ JSON 編碼
│   ├── Conn.lean      # 連線 FFI、query/exec/transaction、結果解析
│   ├── Core.lean      # SQLAlchemy 風格 Table/Column DSL（createSql/insert/select/update/delete）
│   ├── Orm.lean       # 型別化 query builder + row codec + Executor（roadmap8 #7）
│   └── Migration.lean # 版本化 up/down migration + schema_migrations 版本表
├── rs/                # Rust crate（sqlx + tokio），C ABI：open/close/query/last_error
├── c/leanai_db.c      # Lean FFI 薄包裝
├── build.sh           # 建置 util/db/rs/target/release/libleanai_db.a（Rust 物件 + shim）
├── examples/OrmDemo.lean  # ORM 示範（mock executor，免 cargo）
├── tests/OrmCheck.lean    # ORM/migration 離線測試（38 項）
├── tests/OrmLiveGen.lean + live_check.py  # 產生的 SQL 在真實 SQLite 執行驗證
├── DbMain.lean        # 示範執行檔（dbdemo）
└── DbTestMain.lean    # 測試執行檔（dbtest）
```

## 使用範例

```lean
import DB
open DB

def main : IO Unit := do
  let conn ← Conn.openSqlite ":memory:"       -- 或 "path/to/file.db"

  let users : Table :=
    { name := "users",
      columns := #[
        { name := "id", colType := "INTEGER", primaryKey := true, autoincrement := true },
        { name := "name", colType := "TEXT", notNull := true },
        { name := "score", colType := "REAL" }] }
  conn.createTable users

  let _ ← conn.insertRow users #[.text "小王", .real 88.5]
  let rows ← conn.selectWhere users "score >= ?" #[.int 80]   -- 參數化，防注入
  let _ ← conn.updateWhere users #[("score", .real 95.0)] "name = ?" #[.text "小李"]

  -- 交易：成功 COMMIT、例外 ROLLBACK
  conn.transaction fun tx => do
    let _ ← tx.insertRow users #[.text "小陳", .int 99]

  conn.close
```

原始 SQL 隨時可用：`conn.query "SELECT ..." params` 回傳 `columns`、
`rows`（值為 `Value`）、`rowsAffected`、`lastInsertRowid`。

## ORM 層（query builder + codec + migration）

`DB.Orm` 以純函數組裝參數化 SQL——值一律以 `?` 綁定、絕不字串內插，
識別字加引號跳脫；`DB.Migration` 提供版本化 up/down migration，
以 `schema_migrations` 表追蹤。執行經 `Executor` 抽象：
真實後端 `(← Conn.openSqlite path).executor`，測試可用 mock。
Record 對映為手寫 `RowCodec` instance（derive macro 列後續，決策 D7）。

```lean
structure User where
  id : Nat
  name : String
  age : Nat
  active : Bool
  deriving Repr

instance : RowCodec User where
  table := { name := "users", columns := #[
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
    down := #["DROP TABLE \"users\""] }]

def main : IO Unit := do
  let ex := (← Conn.openSqlite "app.db").executor
  let _ ← ex.migrateUp migrations          -- 冪等；migrateDown 回滾
  let _ ← ex.insertOne ({ id := 0, name := "小王", age := 30, active := true } : User)
  let adults : Array User ← ex.fetchAll (RowCodec.selectQuery (α := User)
    |>.filter (Expr.ge "age" (.int 18) &&& Expr.eq "active" (.int 1))
    |>.orderBy "age" .desc |>.limit 10)
  -- join / groupBy / having / update / delete builder 見 examples/OrmDemo.lean
  pure ()
```

離線驗證（免 cargo）：

```bash
lake env lean --run util/db/tests/OrmCheck.lean        # 38/38
lake env lean --run util/db/examples/OrmDemo.lean      # 印出 SQL + 參數
lake env lean --run util/db/tests/OrmLiveGen.lean | python3 util/db/tests/live_check.py
# ^ 產生的 SQL 在真實 SQLite 執行（10/10）；Conn FFI 連結層仍需 cargo
#   （sh util/db/build.sh && lake build dbtest）
```

## 建置

Lean 函式庫用 `lake build` 即可（不需連結）。使用 `db` 的執行檔需要 Rust 後端：

```bash
sh util/db/build.sh          # 需要 Rust（cargo）與 cc
lake build dbtest dbdemo
./.lake/build/bin/dbtest
```

## 備註

- SQLite 連線池設定為單一連線，讓 `BEGIN`／`COMMIT` 的狀態一致。
- 驅動層的所有錯誤都以 `IO` 例外擲出，訊息來自驅動本身。
- `Value` 涵蓋 null／int／real／text；blob 目前以大小佔位呈現。
