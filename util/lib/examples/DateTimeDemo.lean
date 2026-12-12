import Lib.DateTime

/-
  DateTimeDemo — Lib.DateTime 示範（Python datetime 式）。
  執行：lake env lean --run lib/examples/DateTimeDemo.lean
-/

open Lib.DateTime

def main : IO Unit := do
  let now ← nowUtc
  let taipei := now.toOffset TzOffset.taipei
  IO.println s!"UTC 現在：{now}"
  IO.println s!"台北時間：{taipei.toIsoStringOffset TzOffset.taipei}"
  IO.println (taipei.strftime "今天是 %Y 年 %m 月 %d 日（%A），今年第 %j 天")
  let deadline := (DateTime.mk? 2027 1 1 0 0 0).get!
  IO.println s!"距離 2027 新年還有 {deadline - taipei}"
  let parsed := DateTime.parseIso "2026-12-12T09:53:00+08:00"
  IO.println s!"解析 ISO（含偏移，正規化回 UTC）：{parsed}"
  let birthday := (Date.mk? 2000 2 29).get!
  IO.println s!"2000-02-29 是星期{birthday.weekday}（Mon=0），ordinal {birthday.toOrdinal}"
  IO.println s!"加 10000 天：{birthday + TimeDelta.ofDays 10000}"
