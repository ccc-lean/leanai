import Game.Relay
import Game.Loop
import Web

/-! # Game.Page：遊戲站組裝（roadmap9 v2 #V4）

一個遊戲＝一個目錄（`index.html` + `main.js` + `scenes/*.js` + `style.css`，
遊戲邏輯全在前端）+ 一行 `Game.Page.serveRelay`：
`/` 與 `/*path` 由 `Web.Static` 服務該目錄、`/ws` 接 `Game.Relay`。

CDN importmap（放進 `index.html`，版本鎖）：

```html
<script type="importmap">
{ "imports": { "phaser": "https://esm.sh/phaser@3.90.0",
               "three": "https://esm.sh/three@0.171.0" } }
</script>
```
-/

namespace Game
open Lean

namespace Page

/-- 起一個多人遊戲站：`dir` 的靜態檔 + `/ws` 接 `RelayServer`（固定房間）。

例如（`web/gaming/examples/phaser-demo`）：
```
Game.Page.serveRelay "web/gaming/examples/phaser-demo/public" "main" 8 8090
``` -/
def serveRelay (dir : String) (room : String) (capacity : Nat) (port : Nat)
    (openBrowser : Bool := true) : IO Unit := do
  let srv ← RelayServer.new
  srv.ensureRoom room capacity
  let app := Web.App.empty
    |>.get "/*path" (fun c => do
      let rel := (c.param? "path").getD ""
      let rel := if rel == "" || rel == "/" then "index.html" else rel
      Web.serveFileConditional (System.FilePath.mk dir) c.req rel)
    |>.ws "/ws" srv.handleConn
  let url := s!"http://127.0.0.1:{port}/"
  IO.println s!"Game（{room}）：開啟 {url}"
  if openBrowser then tryOpenBrowser url
  app.run port.toUInt16

/-- 起一個遊戲站但 ws 端點自訂（進階：自己接 Relay 或其他 handler）。 -/
def serve (dir : String) (wsHandler : Web.WSHandler) (port : Nat)
    (openBrowser : Bool := true) : IO Unit := do
  let app := Web.App.empty
    |>.get "/*path" (fun c => do
      let rel := (c.param? "path").getD ""
      let rel := if rel == "" || rel == "/" then "index.html" else rel
      Web.serveFileConditional (System.FilePath.mk dir) c.req rel)
    |>.ws "/ws" wsHandler
  let url := s!"http://127.0.0.1:{port}/"
  IO.println s!"Game：開啟 {url}"
  if openBrowser then tryOpenBrowser url
  app.run port.toUInt16

end Page

end Game
