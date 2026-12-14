import Game

/-! # Phaser 多人走位（2D，模式 B）：`lake exe phaserdemo [port]`

遊戲本體在 `phaser-demo/public/`（index.html + main.js + scenes/game.js，
Phaser 3 經 CDN importmap 載入）；後端只有 `Game.Page.serveRelay`：
靜態檔 + WebSocket 轉發。方向鍵／WASD 移動，開兩個分頁互見。
-/

def main (args : List String) : IO Unit := do
  let port := (args.head? >>= (·.toNat?)).getD 8090
  let openBrowser := !(args.contains "nobrowser")
  Game.Page.serveRelay "web/gaming/examples/phaser-demo/public" "main" 8 port openBrowser
