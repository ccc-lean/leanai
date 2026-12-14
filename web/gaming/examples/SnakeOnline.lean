import Game

/-! # 多人貪食蛇（模式 A：房主權威）：`lake exe snakeonline [port] [nobrowser]`

遊戲本體在 `phaser-snake-demo/public/`：房主（首位加入者）在瀏覽器裡跑模擬、
廣播快照；其他玩家送輸入、收快照渲染。房主離開 → 伺服器廣播轉移 →
新房主重新開局。聊天走 relay、記分板走伺服器 `score` 封套（同名取最高）。
-/

def main (args : List String) : IO Unit := do
  let port := (args.head? >>= (·.toNat?)).getD 8091
  let openBrowser := !(args.contains "nobrowser")
  Game.Page.serveRelay "web/gaming/examples/phaser-snake-demo/public" "main" 8 port openBrowser
