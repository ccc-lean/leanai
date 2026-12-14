import Game

/-! # three.js 共享場景（3D，模式 B）：`lake exe threedemo [port] [nobrowser]`

遊戲本體在 `three-demo/public/`（three.js ES module 經 CDN importmap）；
後端只有 `Game.Page.serveRelay`：靜態檔 + WebSocket 轉發。
方向鍵／WASD 移動你的立方體，遠端玩家 client-side 插值。
-/

def main (args : List String) : IO Unit := do
  let port := (args.head? >>= (·.toNat?)).getD 8094
  let openBrowser := !(args.contains "nobrowser")
  Game.Page.serveRelay "web/gaming/examples/three-demo/public" "main" 8 port openBrowser
