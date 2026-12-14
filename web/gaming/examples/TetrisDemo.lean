import Game

/-! # 2D 俄羅斯方塊（單人競賽）：`lake exe tetrisdemo [port] [nobrowser]`

遊戲本體在 `phaser-tetris-demo/public/`（Phaser 3，本地 vendor）。
後端只收 game over 分數（`score` 封套）並廣播共享排行榜。
-/

def main (args : List String) : IO Unit := do
  let port := (args.head? >>= (·.toNat?)).getD 8097
  let openBrowser := !(args.contains "nobrowser")
  Game.Page.serveRelay "web/gaming/examples/phaser-tetris-demo/public" "main" 32 port openBrowser
