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
│   └── Core.lean      # SQLAlchemy-style Table/Column DSL (createSql/insert/select/update/delete)
├── rs/                # Rust crate (sqlx + tokio), C ABI: open/close/query/last_error
├── c/leanai_db.c      # Lean FFI shim
├── build.sh           # builds util/db/rs/target/release/libleanai_db.a (Rust objects + shim)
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
