import Web
import Game.Core
import Game.Input
import Game.Canvas
import Game.Loop
import Game.Snake
import Game.Room
import Game.Relay
import Game.Page

/-! web Game 套件（roadmap9 v2）：以 `Web` 為地基的網頁遊戲工具箱。

**遊戲邏輯在前端**（Phaser 3＝2D、three.js＝3D，js/css/html）；
後端只做 server：房間、配對、WebSocket 轉發（`Game.Room`/`Game.Relay`）。

- `Game.Room`／`Game.Relay`／`Game.Page`：多人後端＝大廳 + 訊息轉發 + 遊戲站組裝
- `Game.Core`／`Input`／`Canvas`／`Loop`／`Snake`：單人 JSON 幀玩法（保留）
- 依 [`roadmap9_game.md`](../doc/md/roadmap9_game.md)（v2）推進。
-/

namespace Game
end Game
