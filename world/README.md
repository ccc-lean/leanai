# world: Reinforcement Learning Environments (gym-style)

[English](README.md) | [繁體中文](README.tw.md)

A reinforcement learning environment library similar to Python's `gym` package. All environments provide `step` (single-step transition), `reward` (reward), and a text-based `render` (rendered as a string), which can be inspected with `#eval` or in the terminal; there is also `World.Animate`, which displays animations in the browser via the WebSocket of the vendored `web/` package ([LeanWeb](https://github.com/ccc-lean/leanweb)).

## Contents

| Module | Environment | Description |
|---|---|---|
| `World.FrozenLake` | Frozen Lake | The 4x4 default map of gym `FrozenLake-v1`: walk from S to G; falling into H means failure; supports slippery tiles (`stepSlippery`, a 1/3 chance of deviating from the original direction) |
| `World.CartPole` | Cart-Pole | The classic mechanics of gym `CartPole-v1` (Euler discretization): push the cart to keep the pole upright; the episode ends when the cart leaves the track (|x| > 2.4), the pole tips more than 12 degrees, or the step count reaches 500; each surviving step earns 1 point |
| `World.Gym` | Gymnasium (Python bridge) | Pong (`Pong-v4`, ALE), Walker2d (`Walker2d-v5`), Humanoid (`Humanoid-v5`), and any other Gymnasium env, run by Python through `gym_bridge.py`; see the section below |

## Usage Example

```lean
import World

open World.FrozenLake (defaultGrid)

-- 凍湖：不打滑單步轉移
#eval World.FrozenLake.render defaultGrid ⟨0, 0⟩
#eval World.FrozenLake.step defaultGrid ⟨0, 0⟩ .right

-- 小車倒立擺：力學模擬
#eval World.CartPole.render World.CartPole.init 0
#eval World.CartPole.step World.CartPole.init .right
```

## Inspection Commands

```bash
# from the repository root
lake env lean world/Demo.lean   # text demo (routes, slipping, balancing, render_mode)

# random-policy simulation (default 5 episodes)
lake exe world 5
```

## gym Style: `World.make` and `render_mode` (`World.Env`)

`World/Env.lean` provides environment objects corresponding to `gym.make(id, render_mode=...)`:

```lean
import World.Env

-- 文字模式（預設 "ansi"）
let env ← World.make "CartPole-v1" (renderMode := "ansi") (seed := some 7)
env.reset
let (reward, done) ← env.step 1     -- 0=左推、1=右推
IO.println (← env.render)           -- 文字畫面（含步數與結果）

-- 動畫模式："human" 的 render 回傳 JSON 狀態幀
let env2 ← World.make "FrozenLake-v1" (renderMode := "human")
env2.reset
IO.println (← env2.render)
```

| render_mode | Output of `env.render` |
|---|---|
| `"ansi"` (default) | Text screen (inspect with `#eval`／in the terminal) |
| `"human"` | JSON state frames (sent straight to the browser canvas via `World.Animate`'s WebSocket) |
| `"none"` | Empty string |

Other correspondences: `isSlippery := false` is `gym.make("FrozenLake-v1", is_slippery=False)`;
`seed := some n` sets the `IO` random seed; unknown environments or render_modes throw an exception (same as gym).
Environments have internal state: `reset` starts a new episode, `step` returns (reward, done),
calling `step` after the episode has ended throws an error, `policy` provides a default policy (used by the animation loop),
and `close` keeps the interface.

## Gymnasium Environments via the Python Bridge (`World.Gym`)

Pong (Atari, ALE) and the MuJoCo tasks Walker2d and Humanoid are implemented in Python Gymnasium, so `World.Gym` runs
them in a child process: `world/gym_bridge.py` answers JSON lines (one request, one response) over stdin/stdout.

Requirements (Python): `gymnasium`, `mujoco` (Walker2d/Humanoid), `ale-py` (Pong). The interpreter is `python3`
unless `WORLD_PYTHON` is set (e.g. `WORLD_PYTHON=~/.venv/bin/python3`). Run from the repository root.

```lean
import World.Gym
open World.Gym

let env ← make "Walker2d-v5" (seed := 1)
let obs ← env.reset (seed := some 1)          -- 17 floats
let r ← env.step (.continuous #[0.1, 0, 0, 0, 0, 0])
env.close
```

- Discrete actions: `Action.discrete a` (Pong: 6 actions). Continuous actions: `Action.continuous xs` (Walker2d 6, Humanoid 17), each within the bounds in `Space.box`.
- Observations are flat `Array Float`; `Env.obsShape` gives the shape (Pong RAM 128, Walker2d 17, Humanoid 348).
- `make id options` passes `options` to `gymnasium.make`. Pong defaults to RAM observations (128 bytes); `obs_type=rgb` gives the 210×160×3 screen but is about 100k numbers per step, so it is slow over JSON.

```bash
lake exe gymenv Pong-v4 3 1 2000                       # 3 random episodes, seed 1, max 2000 steps
lake exe gymenv Walker2d-v5 5 1 1000
lake exe gymenv Humanoid-v5 5 1 1000
```

Notes: the Pong ID is `v4` because the installed `ale-py` 0.12 registers `Pong-v0`/`v4` only (the 0.28.1 docs' `v5` is not
available here); `v4` has no sticky actions. Walker2d and Humanoid are `v5` (the current docs). Only the random-policy
demo is included; the browser animation (`World.Animate`) does not yet support these environments.

## Native Gym Environments and PPO (`World.Gym`, `World.PPO`, `world_ppo`)

`World.Gym.make` checks a native registry first and falls back to the Python bridge otherwise. Native
(pure Lean): `CartPole-v1` (observation `(x, ẋ, θ, θ̇)`, 2 discrete actions) and `FrozenLake-v1`
(one-hot position, 4 actions, slippery by default, `is_slippery=false` available). Everything else is bridged.

`world_ppo` trains a PPO agent (tanh actor-critic, GAE, clipped ratio, running observation/return normalization)
on any of these environments; discrete and continuous actions are both supported:

```bash
lake exe world_ppo --env CartPole-v1 --minutes 3
lake exe world_ppo --env CartPole-v1 --eval --episodes 100    # deterministic policy, no rendering
lake exe world_ppo --env FrozenLake-v1 --minutes 4 --no-obs-norm
lake exe world_ppo --env Walker2d-v5 --resume --minutes 30   # resume from the checkpoint
lake exe world_ppo --env CartPole-v1 --play --episodes 3     # render every step
lake exe world_ppo selftest                                  # gradient check (continuous and discrete)
```

Checkpoints default to `<env>_ppo.bin` (e.g. `cartpole_ppo.bin`) in the current directory; `--save` overrides this.
Saves happen every minute and at the end, so `--resume` continues after an interruption.

Measured results (single run each, not tuned): CartPole-v1, 3 minutes, greedy policy holds 500 steps in
100/100 episodes; FrozenLake-v1 (slippery), 4 minutes, 68% success over 200 episodes (optimal is about 74%).

## Executables: `render_mode` Determined by the Command Line

Each environment has its own executable (sharing the presentation utilities in `World/WebAnim.lean`); usage is the same:

```bash
sh leanweb/tls/build.sh    # requires Rust (cargo); only needed once

# from the repository root
lake exe frozenlake [render_mode] [args]
lake exe cartpole   [render_mode] [args]
```

| render_mode | Behavior | Second argument |
|---|---|---|
| `ansi` (default) | Terminal text animation (ANSI clear-screen codes redraw frame by frame) | Number of episodes (default 3) |
| `human` | Browser animation: starts the LeanWeb WebSocket server, opens the browser automatically, canvas drawn frame by frame | Port (FrozenLake default 8765, CartPole 8766) |
| `none` | No rendering; prints a one-line summary at the end of each episode (steps, cumulative reward, result) | Number of episodes (default 3) |

Examples:

```bash
lake exe cartpole ansi 1          # 終端機看平衡策略（可撐滿 500 步）
lake exe frozenlake none 5        # 只看 5 回合的統計（通常掉進洞）
lake exe cartpole human 8766      # 瀏覽器動畫（http://127.0.0.1:8766/）
lake exe frozenlake human         # 瀏覽器動畫（http://127.0.0.1:8765/）
```

In `human` mode, the page buttons send JSON commands `{"cmd": "..."}` over WebSocket:
`restart` (start a new episode), `pause` (pause／resume), `slow`／`fast` (slower／faster).
The server creates environments with `World.make id (renderMode := "human")`; the generic animation loop is
"`env.render` sends a frame → `env.step (← env.policy)` → …"; each connection has its own environment object,
and the sending loop ends on disconnect; after the browser disconnects it reconnects automatically.

## Design Notes

- Environments are pure functions: `step : State → Action → StepResult`, which makes testing and reproduction easy.
- Random numbers needed for slippery tiles and random policies are passed in by the caller (FrozenLake's `stepSlippery` takes a `k : Nat`; the executables generate it with `IO.rand`); the library itself does not touch `IO`.
- Both environments have a `render` that draws the state as ASCII text: Frozen Lake uses `P` to mark the agent's position, and the cart-pole shows `C` (cart) and `o` (pole tip) on a 41-column-wide track.
