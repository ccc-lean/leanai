# db: A SQLAlchemy-style Database Package (SQLite now, PostgreSQL later)

[English](README.md) | [繁體中文](README.tw.md)

Database access for leanai, styled after Python's SQLAlchemy (Core layer): declare tables, generate DDL, and run parameterized queries with values mapped back to Lean. The driver layer is **Rust (sqlx + tokio)** accessed through a small C-ABI FFI (same pattern as `leanweb/tls`), so the API is synchronous from Lean.

- SQLite is supported today (bundled via sqlx's `libsqlite3-sys` — no system install needed).
- PostgreSQL is planned next: the Rust driver enum and URL dispatch already anticipate it; the Lean API stays unchanged.

## Layout

```
util/db/
├── DB.lean            # entry module
├── DB/
│   ├── Value.lean     # Value type (null / int / real / text) + JSON encoding
│   ├── Conn.lean      # connection FFI, query/exec/transaction, result parsing
│   ├── Core.lean      # SQLAlchemy-style Table/Column DSL (createSql/insert/select/update/delete)
│   ├── Orm.lean       # typed query builder + row codec + Executor (roadmap8 #7)
│   └── Migration.lean # versioned up/down migrations + schema_migrations table
├── rs/                # Rust crate (sqlx + tokio), C ABI: open/close/query/last_error
├── c/leanai_db.c      # Lean FFI shim
├── build.sh           # builds util/db/rs/target/release/libleanai_db.a (Rust objects + shim)
├── examples/OrmDemo.lean  # ORM demo (mock executor, no cargo needed)
├── tests/OrmCheck.lean    # offline ORM/migration tests (38 checks)
├── tests/OrmLiveGen.lean + live_check.py  # generated SQL run on real SQLite
├── DbMain.lean        # demo executable (dbdemo)
└── DbTestMain.lean    # test executable (dbtest)
```

## Usage

```lean
import DB
open DB

def main : IO Unit := do
  let conn ← Conn.openSqlite ":memory:"       -- or "path/to/file.db"

  let users : Table :=
    { name := "users",
      columns := #[
        { name := "id", colType := "INTEGER", primaryKey := true, autoincrement := true },
        { name := "name", colType := "TEXT", notNull := true },
        { name := "score", colType := "REAL" }] }
  conn.createTable users

  let _ ← conn.insertRow users #[.text "小王", .real 88.5]
  let rows ← conn.selectWhere users "score >= ?" #[.int 80]   -- parameterized, injection-safe
  let _ ← conn.updateWhere users #[("score", .real 95.0)] "name = ?" #[.text "小李"]

  -- transactions: COMMIT on success, ROLLBACK on exception
  conn.transaction fun tx => do
    let _ ← tx.insertRow users #[.text "小陳", .int 99]

  conn.close
```

Raw SQL is always available: `conn.query "SELECT ..." params` returns `columns`, `rows` (values as `Value`), `rowsAffected`, and `lastInsertRowid`.

## ORM layer (query builder + codec + migration)

`DB.Orm` builds parameterized SQL as pure functions — values always bind
via `?`, never string-interpolate; identifiers are quoted. `DB.Migration`
adds versioned up/down migrations tracked in a `schema_migrations` table.
Execution goes through an `Executor` abstraction: `(← Conn.openSqlite path).executor`
for the real backend, or a mock in tests. Record mapping is a hand-written
`RowCodec` instance (derive macro is future work, decision D7).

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
  let _ ← ex.migrateUp migrations          -- idempotent; migrateDown rolls back
  let _ ← ex.insertOne ({ id := 0, name := "小王", age := 30, active := true } : User)
  let adults : Array User ← ex.fetchAll (RowCodec.selectQuery (α := User)
    |>.filter (Expr.ge "age" (.int 18) &&& Expr.eq "active" (.int 1))
    |>.orderBy "age" .desc |>.limit 10)
  -- joins / groupBy / having / update / delete builders: see examples/OrmDemo.lean
  pure ()
```

Offline verification (no cargo needed):

```bash
lake env lean --run util/db/tests/OrmCheck.lean        # 38/38
lake env lean --run util/db/examples/OrmDemo.lean      # prints SQL + params
lake env lean --run util/db/tests/OrmLiveGen.lean | python3 util/db/tests/live_check.py
# ^ generated SQL executed on real SQLite (10/10); the Conn FFI link layer
#   itself still needs cargo (sh util/db/build.sh && lake build dbtest)
```

## Building

The Lean library builds with plain `lake build` (no linking). Executables that use `db` need the Rust backend:

```bash
sh util/db/build.sh          # requires Rust (cargo) and cc
lake build dbtest dbdemo
./.lake/build/bin/dbtest
```

## Notes

- The SQLite pool uses a single connection so that `BEGIN`/`COMMIT` state is consistent.
- All driver errors surface as `IO` exceptions with the driver's message.
- `Value` covers null / int / real / text; blobs are reported as size placeholders for now.
