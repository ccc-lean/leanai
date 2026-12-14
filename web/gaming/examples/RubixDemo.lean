import Game

/-! # 3D 魔術方塊（共享）：`lake exe rubixdemo [port] [nobrowser]`

遊戲本體在 `three-rubix-demo/public/`（移植自 mintdotgg/mint-playground
rubix-cube 的整數狀態設計：兩倍格座標 + 單位基底朝向，永不飄移）。
後端只轉發：本地拖曳的轉動廣播給全房、打亂/復原/換尺寸以狀態同步傳播、
新加入者由房主送整數狀態快照。
-/

def main (args : List String) : IO Unit := do
  let port := (args.head? >>= (·.toNat?)).getD 8093
  let openBrowser := !(args.contains "nobrowser")
  Game.Page.serveRelay "web/gaming/examples/three-rubix-demo/public" "main" 8 port openBrowser
