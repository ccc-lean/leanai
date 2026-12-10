import World.WebAnim
import World.Cli

/-! # frozenlake：凍湖（打滑版）的文字／瀏覽器動畫

用法：`lake exe frozenlake [--mode ansi|human|none] [--episodes N] [--port P]`

- `--mode ansi`（預設）：終端機文字動畫，`--episodes` 為回合數（預設 3）。
- `--mode human`：瀏覽器動畫（LeanWeb WebSocket），`--port` 為埠號（預設 8765）。
- `--mode none`：不渲染，每回合印一行摘要，`--episodes` 為回合數（預設 3）。

前端資產（按鈕、繪圖 JS）定義在 `World.FrozenLake`。 -/

open World.WebAnim World.Cli

def usage : String :=
  "用法：lake exe frozenlake [--mode ansi|human|none] [--episodes N] [--port P]\n" ++
  "  --mode ansi    終端機文字動畫（預設）；--episodes 回合數（預設 3）\n" ++
  "  --mode human   瀏覽器動畫；--port 埠號（預設 8765）\n" ++
  "  --mode none    不渲染，每回合印一行摘要；--episodes 回合數（預設 3）"

def main (args : List String) : IO UInt32 :=
  runCli usage args ["--mode", "--episodes", "--port"] do
    let mode := str args "--mode" "ansi"
    match mode with
    | "human" =>
      let port ← nat args "--port" 8765
      serveAnimation "FrozenLake-v1" "FrozenLake（打滑版）" 320 320
        World.FrozenLake.buttons World.FrozenLake.drawJs port
      pure 0
    | "ansi" | "none" =>
      let episodes ← nat args "--episodes" 3
      let env ← World.make "FrozenLake-v1" (renderMode := mode)
      runTextEpisodes env episodes
      pure 0
    | _ =>
      IO.eprintln s!"錯誤：未知的 --mode {mode}"
      pure 1
