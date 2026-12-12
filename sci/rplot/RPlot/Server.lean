import RPlot.Api
import RPlot.Interactive
import Std.Http

namespace RPlot

open Std.Async
open Std.Http
open Std.Http.Server

/-- 把多張圖組成單頁互動 HTML（每張圖一個卡片，標題取自 `Plot.main`；
    hover/zoom/pan/圖例切換見 `RPlot.Interactive`）。 -/
def galleryHtml (title : String) (plots : Array Plot) : String :=
  let cards := plots.map fun p =>
    let heading := if p.main == "" then "" else "<h2>" ++ escapeXml p.main ++ "</h2>"
    "<section>" ++ heading ++ p.toHtml ++ "</section>"
  "<!DOCTYPE html><html lang=\"zh-Hant\"><head><meta charset=\"utf-8\">"
    ++ "<title>" ++ escapeXml title ++ "</title><style>"
    ++ "body{font-family:'PingFang TC','Noto Sans TC','Microsoft JhengHei',sans-serif;"
    ++ "margin:24px;background:#f5f5f5;}"
    ++ "section{background:#fff;border:1px solid #ddd;border-radius:8px;"
    ++ "padding:12px 16px;margin:0 auto 20px;max-width:700px;}"
    ++ "h1{font-size:22px;max-width:700px;margin:0 auto 16px;}"
    ++ "h2{font-size:16px;}</style></head><body><h1>" ++ escapeXml title
    ++ "</h1>" ++ String.join cards.toList ++ "</body></html>"

/-- 以 HTTP 回應傳回 HTML 頁面。 -/
private def htmlResponse (builder : Response.Builder) (html : String) :
    ContextAsync (Response Body.Any) := do
  let r : Response Body.Full ← builder.html html
  return { r with body := .ofBody r.body }

/-- 在預設瀏覽器開啟網址（macOS 用 open、Linux 用 xdg-open、Windows 用 start）。 -/
def openBrowser (url : String) : IO Unit := do
  let tryOpen (cmd : String) (args : Array String) : IO Bool := do
    try
      let child ← IO.Process.spawn { cmd, args }
      let _ ← child.wait
      return true
    catch _ =>
      return false
  if System.Platform.isWindows then
    let _ ← tryOpen "cmd" #["/c", "start", "", url]
    return ()
  if ← tryOpen "open" #[url] then
    return ()
  let _ ← tryOpen "xdg-open" #[url]

/-- 用瀏覽器顯示圖形：在本機啟動 HTTP 伺服器（只回傳這一頁）、自動開啟預設瀏覽器，
    之後持續服務直到 Ctrl-C 結束。等同 matplotlib 的 `plt.show()`。 -/
def showPlots (plots : Array Plot) (port : UInt16 := 8080) (title : String := "RPlot") :
    IO Unit := do
  let html := galleryHtml title plots
  let url := s!"http://localhost:{port}"
  IO.println s!"在瀏覽器開啟 {url}（按 Ctrl-C 結束伺服器）"
  openBrowser url
  let addr : Std.Net.SocketAddress := .v4 ⟨.ofParts 127 0 0 1, port⟩
  let handler := Handler.ofFn fun _ => htmlResponse Response.ok html
  Async.block do
    let server ← serve addr handler
    server.waitShutdown

end RPlot
