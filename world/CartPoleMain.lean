import World.WebAnim
import Cli

/-! # cartpole：小車倒立擺的文字／瀏覽器動畫

用法：`lake exe cartpole [--mode ansi|human|none] [--episodes N] [--port P]`

- `--mode ansi`（預設）：終端機文字動畫，`--episodes` 為回合數（預設 3）。
- `--mode human`：瀏覽器動畫（LeanWeb WebSocket），`--port` 為埠號（預設 8766）。
- `--mode none`：不渲染，每回合印一行摘要，`--episodes` 為回合數（預設 3）。

前端資產（按鈕、繪圖 JS）定義在 `World.CartPole`。 -/

open World.WebAnim

def spec : Cli.Command where
  name := "cartpole"
  help := "CartPole（平衡策略）的文字／瀏覽器動畫"
  version := some "1.9.0"
  options := [
    { name := "mode", type := .enum ["ansi", "human", "none"],
      default := some "ansi",
      help := "ansi 終端機文字動畫；human 瀏覽器動畫；none 不渲染只印摘要" },
    { name := "episodes", type := .int, default := some "3",
      help := "回合數（ansi/none）" },
    { name := "port", type := .int, default := some "8766",
      help := "瀏覽器動畫埠號（human）" }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let mode := p.getString "mode" "ansi"
    match mode with
    | "human" =>
      let port := p.getInt "port" 8766
      if port < 0 then
        IO.eprintln "錯誤：--port 需為非負整數"
        return 2
      serveAnimation "CartPole-v1" "CartPole（平衡策略）" 480 240
        World.CartPole.buttons World.CartPole.drawJs port.toNat
      pure 0
    | "ansi" | "none" =>
      let episodes := p.getInt "episodes" 3
      if episodes < 0 then
        IO.eprintln "錯誤：--episodes 需為非負整數"
        return 2
      let env ← World.make "CartPole-v1" (renderMode := mode)
      runTextEpisodes env episodes.toNat
      pure 0
    | _ =>
      IO.eprintln s!"錯誤：未知的 --mode {mode}"
      pure 2
