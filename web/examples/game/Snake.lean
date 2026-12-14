import Game

/-! # Snake 瀏覽器版：`lake exe snakedemo [port]`
    規則引擎在 `Game.Snake`（`Game` instance，可測試、可重放）。 -/

open Game

def main (args : List String) : IO Unit := do
  let port := (args.head? >>= (·.toNat?)).getD 8790
  Game.serveSolo (g := SnakeGame) "Snake" port 120 (cols * cell) (rows * cell) snakeDecode
