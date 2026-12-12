import DB.Value
import DB.Conn
import DB.Core
import DB.Orm
import DB.Migration

/-! # db：SQLAlchemy 風格的資料庫套件

以 Rust（sqlx + tokio）為驅動層，透過 C ABI FFI 呼叫（見 `rs/` 與 `build.sh`）。
目前支援 SQLite（內嵌編譯，無需系統安裝）；PostgreSQL 之後以同一介面加入
（`rs/` 加 feature 與驅動分支，Lean 端 API 不變）。 -/
