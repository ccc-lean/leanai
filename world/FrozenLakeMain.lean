import World.WebAnim

/-! # FrozenLake 執行檔

用法：`lake exe frozenlake [render_mode] [參數]`

- `ansi`（預設）：終端機文字動畫；第二個參數是回合數（預設 3）。
- `human`：瀏覽器動畫（leanweb WebSocket）；第二個參數是埠號（預設 8765）。
- `none`：不渲染，印每回合摘要；第二個參數是回合數（預設 3）。

前端資產（按鈕、繪圖 JS）定義在 `World.FrozenLake`。 -/

open World.WebAnim

def usage : String :=
  "用法：lake exe frozenlake [render_mode] [參數]\n" ++
  "  ansi（預設）：終端機文字動畫；第二參數＝回合數（預設 3）\n" ++
  "  human：瀏覽器動畫；第二參數＝埠號（預設 8765）\n" ++
  "  none：不渲染，印每回合摘要；第二參數＝回合數（預設 3）"

def main (args : List String) : IO Unit := do
  let mode := args.headD "ansi"
  let arg2 := args.getD 1 ""
  match mode with
  | "human" =>
    let port := if arg2.isEmpty then 8765 else arg2.toNat!
    serveAnimation "FrozenLake-v1" "FrozenLake（打滑版）" 320 320
      World.FrozenLake.buttons World.FrozenLake.drawJs port
  | "ansi" | "none" =>
    let episodes := if arg2.isEmpty then 3 else arg2.toNat!
    let env ← World.make "FrozenLake-v1" (renderMode := mode)
    runTextEpisodes env episodes
  | _ => IO.println usage
