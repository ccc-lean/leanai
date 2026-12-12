import DB.Value
import DB.Conn
import DB.Orm

/-! # Schema migration（roadmap8 #7）

版本化 up/down SQL + `schema_migrations` 版本表。

- **純函數規劃**：`pendingMigrations` / `rollbackMigrations` 只吃
  「已套用版本清單 + migration 定義」，回傳待執行計畫（或錯誤），
  不碰資料庫，可離線測試排序/冪等/缺漏。
- **執行**：`migrateUp` / `migrateDown` / `migrationStatus` 經
  `Executor`（真實 `Conn` 或 mock）；每個 migration 在自己的交易內
  執行（DDL + 版本表寫入原子化，SQLite DDL 可交易）。
- migration 的 up/down 是 SQL 語句陣列（DDL 為主）；需要參數化 DML
  時改用 `DB.Orm` builder 手動執行，不在本模組範圍。 -/

namespace DB

/-- 一個 migration：版本號遞增、up/down 各為 SQL 語句陣列。 -/
structure Migration where
  version : Nat
  name : String
  up : Array String
  down : Array String
  deriving Repr, Inhabited

/-- 版本表 DDL。 -/
def schemaMigrationsDdl : String :=
  "CREATE TABLE IF NOT EXISTS \"schema_migrations\" (\n" ++
  "  \"version\" INTEGER PRIMARY KEY,\n" ++
  "  \"name\" TEXT NOT NULL,\n" ++
  "  \"applied_at\" TEXT NOT NULL DEFAULT (datetime('now'))\n)"

/-- 驗證並依版本排序：版本須 > 0 且不重複。 -/
def validateMigrations (ms : Array Migration) : Except String (Array Migration) := do
  let sorted := ms.qsort (fun a b => a.version < b.version)
  for m in sorted do
    if m.version == 0 then
      throw s!"migration 版本須 > 0（{m.name}）"
  for i in List.range (sorted.size - 1) do
    if sorted[i]!.version == sorted[i + 1]!.version then
      throw s!"migration 版本重複：{sorted[i]!.version}"
  return sorted

/-- 待套用計畫：定義中尚未套用者，依版本升冪。
    已套用但定義缺漏的版本是錯誤（無法確認狀態）。 -/
def pendingMigrations (applied : Array Nat) (ms : Array Migration) :
    Except String (Array Migration) := do
  let sorted ← validateMigrations ms
  for v in applied do
    unless sorted.any (·.version == v) do
      throw s!"已套用版本 {v} 在定義中缺漏"
  return sorted.filter (fun m => !(applied.contains m.version))

/-- 回滾計畫：已套用且版本 > target 者，依版本降冪執行 down。
    target 須為 0（全部回滾）或某個已定義版本。 -/
def rollbackMigrations (applied : Array Nat) (ms : Array Migration) (target : Nat) :
    Except String (Array Migration) := do
  let sorted ← validateMigrations ms
  unless target == 0 || sorted.any (·.version == target) do
    throw s!"回滾目標版本 {target} 未定義"
  for v in applied do
    unless sorted.any (·.version == v) do
      throw s!"已套用版本 {v} 在定義中缺漏，無法回滾"
  let todo := sorted.filter (fun m => applied.contains m.version && m.version > target)
  return todo.reverse

namespace Executor

/-- 確保版本表存在。 -/
def ensureMigrationsTable (e : Executor) : IO Unit := do
  let _ ← e.execSql schemaMigrationsDdl

/-- 已套用版本（升冪）。 -/
def appliedVersions (e : Executor) : IO (Array Nat) := do
  e.ensureMigrationsTable
  let r ← e.query
    "SELECT \"version\" FROM \"schema_migrations\" ORDER BY \"version\"" #[]
  r.rows.mapM fun row => match (row[0]? : Option Value) with
    | some (.int n) => pure n.toNat
    | other => throw (IO.userError s!"schema_migrations 版本欄異常：{repr other}")

/-- 套用單一 migration（交易內：up 語句 + 版本記錄）。 -/
def applyMigration (e : Executor) (m : Migration) : IO Unit :=
  e.transaction fun tx => do
    for sql in m.up do
      let _ ← tx.execSql sql
    let _ ← tx.execSql
      "INSERT INTO \"schema_migrations\" (\"version\", \"name\") VALUES (?, ?)"
      #[.int m.version, .text m.name]

/-- 回滾單一 migration（交易內：down 語句 + 刪除版本記錄）。 -/
def revertMigration (e : Executor) (m : Migration) : IO Unit :=
  e.transaction fun tx => do
    for sql in m.down do
      let _ ← tx.execSql sql
    let _ ← tx.execSql
      "DELETE FROM \"schema_migrations\" WHERE \"version\" = ?" #[.int m.version]

/-- 套用所有待套用 migration，回傳本次套用的版本。重跑冪等（無待套用回傳空）。 -/
def migrateUp (e : Executor) (ms : Array Migration) : IO (Array Nat) := do
  let applied ← e.appliedVersions
  match pendingMigrations applied ms with
  | .error msg => throw (IO.userError msg)
  | .ok plan =>
    for m in plan do
      e.applyMigration m
    return plan.map (·.version)

/-- 回滾到 target 版本（0 = 全部），回傳本次回滾的版本（降冪）。 -/
def migrateDown (e : Executor) (ms : Array Migration) (target : Nat) :
    IO (Array Nat) := do
  let applied ← e.appliedVersions
  match rollbackMigrations applied ms target with
  | .error msg => throw (IO.userError msg)
  | .ok plan =>
    for m in plan do
      e.revertMigration m
    return plan.map (·.version)

/-- 狀態：(已套用版本, 待套用版本)。 -/
def migrationStatus (e : Executor) (ms : Array Migration) :
    IO (Array Nat × Array Nat) := do
  let applied ← e.appliedVersions
  match pendingMigrations applied ms with
  | .error msg => throw (IO.userError msg)
  | .ok plan => return (applied, plan.map (·.version))

end Executor

end DB
