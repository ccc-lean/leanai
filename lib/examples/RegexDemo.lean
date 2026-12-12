import Lib.Regex

/-
  RegexDemo — Lib.Regex 示範：log 解析、email/日期擷取、sub/split。
  執行：lake env lean --run lib/examples/RegexDemo.lean
-/

open Lib.Regex

def main : IO Unit := do
  let rx (pat : String) : Regex := (compile pat).toOption.get!

  -- log 解析：具名群組
  let logLine := "2026-12-12 10:17:21 [WARN] disk usage at 87%"
  let logRx := rx "^(?P<date>\\d{4}-\\d{2}-\\d{2}) (?P<time>\\d{2}:\\d{2}:\\d{2}) \\[(?P<level>\\w+)\\] (?P<msg>.*)$"
  match logRx.search logLine with
  | some m =>
    IO.println s!"date={m.groupNamed "date"} time={m.groupNamed "time"} \
      level={m.groupNamed "level"} msg={m.groupNamed "msg"}"
  | none => IO.println "log parse failed"

  -- email 擷取
  let text := "聯絡 alice@example.com 或 bob.smith@lean-lang.org，勿寄 spam@"
  IO.println s!"emails: {(rx "[\\w.]+@[\\w-]+(?:\\.[\\w-]+)+").findAll text}"

  -- 日期格式轉換（sub + 反向參照）
  IO.println s!"date swap: {(rx "(\\d{4})-(\\d{2})-(\\d{2})").sub "\\3/\\2/\\1" "到期日 2026-12-31"}"

  -- split：多種分隔符，保留擷取群組
  IO.println s!"split: {(rx "\\s*[,;]\\s*").split "a, b;c , d"}"
  IO.println s!"split keep sep: {(rx "([,;])").split "a,b;c"}"

  -- 重複詞偵測（backreference）
  let dup := rx "\\b(\\w+) \\1\\b"
  IO.println s!"dup word: {(dup.search "the the cat").map (·.group 1)}"

  -- 懶惰量詞：擷取 HTML 標籤內容
  IO.println s!"tags: {(rx "<(\\w+)>(.*?)</\\1>").findAllGroups "<b>粗</b> 與 <i>斜</i>"}"
