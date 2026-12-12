import Lean.Data.Json

/-! # 資料庫值型別

對應 SQL 的基本型別（blob 之後加入）。與 JSON 的轉換即為
Lean ↔ Rust（sqlx）之間的參數與結果編碼。 -/

namespace DB
open Lean

inductive Value where
  | null
  | int (n : Int)
  | real (x : Float)
  | text (s : String)
  deriving Repr, DecidableEq, Inhabited

def Value.toJson : Value → Json
  | .null => Json.null
  | .int n => Lean.toJson n
  | .real x => Lean.toJson x
  | .text s => Lean.toJson s

def Value.ofJson (j : Json) : Value :=
  match j with
  | .null => .null
  | .bool b => .int (if b then 1 else 0)
  | .num n =>
    let f := n.toFloat
    if f.floor == f && Float.abs f < 9.0e15 then .int f.toUInt64.toNat
    else .real f
  | .str s => .text s
  | _ => .null

/-- SQL 字面值（僅供 DDL 的 `DEFAULT` 等無法用參數的位置；
    一般查詢值一律走 `?` 參數綁定，不要用這個拼 SQL）。 -/
def Value.toSqlLiteral : Value → String
  | .null => "NULL"
  | .int n => toString n
  | .real x => toString x
  | .text s => "'" ++ s.replace "'" "''" ++ "'"

end DB
