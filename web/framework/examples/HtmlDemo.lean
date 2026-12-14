import Web.Html

open Web.Html

/-- 去頭尾空白（Lean core 無 String.trim）。 -/
def trimWS (s : String) : String :=
  let cs := s.toList
  let cs := cs.dropWhile Char.isWhitespace
  let cs := cs.reverse.dropWhile Char.isWhitespace |>.reverse
  String.ofList cs

/-- 示範：解析 Hacker News 首頁快照，抽故事標題與分數。
    用法（repo root 執行）：HtmlDemo [hn.html 路徑] -/
def main (args : List String) : IO UInt32 := do
  let path := args.head?.getD "web/framework/examples/hn.html"
  let html ← IO.FS.readFile path
  let doc := parse html
  match doc.select ".titleline > a", doc.select ".score" with
  | .ok links, .ok scores =>
    IO.println s!"titles: {links.size}"
    let mut i := 0
    for a in links do
      i := i + 1
      IO.println s!"{i}. {trimWS a.textContent} | {a.attr "href" |>.getD ""}"
    IO.println s!"scores: {scores.size}"
    i := 0
    for s in scores do
      i := i + 1
      IO.println s!"{i}. {trimWS s.textContent}"
    return 0
  | .error e, _ => IO.eprintln s!"selector 錯誤：{e}"; return 1
  | _, .error e => IO.eprintln s!"selector 錯誤：{e}"; return 1
