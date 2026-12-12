import World.FrozenLake
import World.CartPole
import World.Env

open World.FrozenLake (defaultGrid)
open World.CartPole (init policyBalance)

/-- 凍湖：依動作序列逐步走，印出每步地圖。 -/
def lakeTrace (g : World.FrozenLake.Grid) (s0 : World.FrozenLake.State)
    (as : List World.FrozenLake.Action) : String :=
  Id.run do
    let mut s := s0
    let mut out := World.FrozenLake.render g s ++ "\n"
    for i in [0:as.length] do
      let r := World.FrozenLake.step g s as[i]!
      out := out ++ s!"動作 {as[i]!} → 獎勵 {r.reward} 結束 {r.done}\n"
              ++ World.FrozenLake.render g r.state ++ "\n"
      s := r.state
      if r.done then break
    return out

/-- 小車倒立擺：依策略走 n 步，只印出前 maxRender 步的畫面，結束時印摘要。 -/
def cartTrace (n : Nat) (maxRender : Nat)
    (act : World.CartPole.State → Nat → World.CartPole.Action) : String :=
  Id.run do
    let mut s := init
    let mut total : Float := 0
    let mut out := World.CartPole.render s 0 ++ "\n"
    for t in [0:n] do
      s := World.CartPole.step s (act s t)
      total := total + 1.0
      if t < maxRender then
        out := out ++ World.CartPole.render s (t + 1) ++ "\n"
      if World.CartPole.isDone s (t + 1) then
        out := out ++ s!"回合結束於第 {t + 1} 步，累計獎勵 {total}\n"
        break
    return out

-- 凍湖預設地圖
#eval IO.println (World.FrozenLake.render defaultGrid ⟨0, 0⟩)

-- 成功路線：右 右 下 下 下 右，到達目標得 1.0
#eval IO.println (lakeTrace defaultGrid ⟨0, 0⟩ [.right, .right, .down, .down, .down, .right])

-- 失敗路線：右 下，掉進洞
#eval IO.println (lakeTrace defaultGrid ⟨0, 0⟩ [.right, .down])

-- 打滑：k 決定實際方向（0 原方向、1 順時針、2 逆時針）
#eval IO.println (World.FrozenLake.stepSlippery defaultGrid ⟨0, 0⟩ .down 0).state
#eval IO.println (World.FrozenLake.stepSlippery defaultGrid ⟨0, 0⟩ .down 1).state
#eval IO.println (World.FrozenLake.stepSlippery defaultGrid ⟨0, 0⟩ .down 2).state

-- 小車倒立擺：一直向右推，車撞牆或竿倒而結束
#eval IO.println (cartTrace 100 8 (fun _ _ => .right))

-- 小車倒立擺：平衡策略，可撐滿 500 步
#eval IO.println (cartTrace 500 8 (fun s _ => policyBalance s))

-- ── gym 風格：World.make + render_mode ──

/-- `renderMode = "ansi"`（預設）：render 回傳文字畫面。 -/
def envDemo : IO Unit := do
  let env ← World.make "CartPole-v1" (renderMode := "ansi") (seed := some 7)
  env.reset
  for _ in [0:2] do
    let (r, _) ← env.step 1   -- 0=左推、1=右推
    IO.println (← env.render)
    IO.println s!"reward = {r}"
  -- 打滑版凍湖；isSlippery := false 對應 gym 的 is_slippery=False
  let lake ← World.make "FrozenLake-v1" (seed := some 3)
  lake.reset
  let _ ← lake.step 2
  IO.println (← lake.render)
  let lake2 ← World.make "FrozenLake-v1" (isSlippery := false)
  lake2.reset
  let _ ← lake2.step 2
  IO.println (← lake2.render)
  -- 未知環境或 render_mode 會像 gym 一樣報錯
  try
    let _ ← World.make "CartPole-v1" (renderMode := "canvas")
  catch e => IO.println s!"錯誤（如預期）：{e}"
  try
    let _ ← World.make "LunarLander-v2"
  catch e => IO.println s!"錯誤（如預期）：{e}"

#eval envDemo

/-- `renderMode = "human"`：render 回傳 JSON 幀（`World.Animate` 的 WebSocket 直接送瀏覽器）。 -/
def humanFrameDemo : IO Unit := do
  let env ← World.make "CartPole-v1" (renderMode := "human") (seed := none)
  env.reset
  let _ ← env.step 1
  IO.println (← env.render)

#eval humanFrameDemo
