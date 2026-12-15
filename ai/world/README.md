# world: Reinforcement Learning Environments

[English](README.md) | [繁體中文](README.tw.md)

`world` is a reinforcement-learning environment library modeled on Python's `gym`. It provides:

- **Environments** in pure Lean (CartPole, FrozenLake) and, through a Python bridge, any Gymnasium environment (Pong, Walker2d, Humanoid, ...).
- **A PPO trainer** that works on both discrete and continuous action spaces.
- **Command-line tools** for watching environments in the terminal or in a browser.

## Quick start

```bash
# from the repository root
lake env lean ai/world/examples/Demo.lean                        # text demo of the pure-Lean environments
lake exe world --episodes 5                          # random-policy simulation
lake exe cartpole --mode ansi                        # watch a balancing policy in the terminal
lake exe world_ppo --env CartPole-v1 --minutes 3     # train a PPO agent for 3 minutes
lake exe world_ppo --env CartPole-v1 --mode eval     # evaluate the saved agent
```

## Environments

| Environment | Implementation | Observation | Actions | Episode limit |
|---|---|---|---|---|
| `CartPole-v1` | Pure Lean (`World.CartPole`) | `(x, ẋ, θ, θ̇)` | 0 = push left, 1 = push right | 500 steps; ends when `\|x\| > 2.4` or `\|θ\| > 12°` |
| `FrozenLake-v1` | Pure Lean (`World.FrozenLake`) | one-hot grid position (16) | 0 left, 1 down, 2 right, 3 up | 100 steps; slippery by default |
| `Pong-v4` | Python bridge (ALE) | RAM bytes (128) by default | 6 discrete | Gymnasium default |
| `Walker2d-v5` | Python bridge (MuJoCo) | 17 floats | 6 continuous | Gymnasium default |
| `Humanoid-v5` | Python bridge (MuJoCo) | 348 floats | 17 continuous | Gymnasium default |

`CartPole-v1` and `FrozenLake-v1` are registered natively and take precedence over the bridge. Any other ID is sent to Gymnasium.

## Command-line conventions

All executables in this directory follow the same rules:

- Options are written `--name value`, with kebab-case names. Switches such as `--resume` take no value.
- There are no positional arguments. Environments are selected with `--env <id>`, except for the fixed-environment viewers `cartpole` and `frozenlake`.
- `--help` prints the usage and exits with code 0.
- An unknown option, a missing value, or a malformed number prints an error and exits with code 1.

| Executable | Purpose | Options (default in parentheses) |
|---|---|---|
| `lake exe world` | Random-policy simulation of FrozenLake and CartPole | `--episodes` (5), `--seed` (0) |
| `lake exe cartpole` | CartPole viewer | `--mode` ansi \| human \| none (ansi), `--episodes` (3), `--port` (8766) |
| `lake exe frozenlake` | FrozenLake viewer | `--mode` ansi \| human \| none (ansi), `--episodes` (3), `--port` (8765) |
| `lake exe gymenv` | Random-policy runner for any environment | `--env` (required), `--episodes` (1), `--seed` (0), `--max-steps` (1000), `--opt key=value` (repeatable) |
| `lake exe world_ppo` | PPO training, evaluation, playback | `--env` (required), `--mode` train \| eval \| play (train), plus the training options below; `--selftest` |

### Viewer modes

`cartpole` and `frozenlake` share the same three modes:

| `--mode` | Output |
|---|---|
| `ansi` (default) | Text animation in the terminal, redrawn frame by frame |
| `human` | Browser animation at `http://127.0.0.1:<port>/`, served over LeanWeb's WebSocket. The browser opens automatically. |
| `none` | No rendering. One summary line per episode. |

In `human` mode the page buttons send JSON commands over the WebSocket: `restart` starts a new episode, `pause` pauses or resumes, and `slow` and `fast` change the speed. Each connection gets its own environment, and the browser reconnects automatically after a disconnect.

The `human` mode needs the TLS library, built once with `sh web/framework/tls/build.sh` (requires Rust/cargo).

```bash
lake exe cartpole --mode human                       # http://127.0.0.1:8766/
lake exe frozenlake --mode human --port 9000         # http://127.0.0.1:9000/
lake exe frozenlake --mode none --episodes 5         # five episodes, summaries only
```

### Gymnasium runner: `gymenv`

```bash
lake exe gymenv --env Pong-v4 --episodes 3 --seed 1 --max-steps 2000
lake exe gymenv --env Walker2d-v5 --episodes 5 --max-steps 1000
lake exe gymenv --env Humanoid-v5 --opt healthy_z_range=1
```

`--opt key=value` passes options to `gymnasium.make`. Values that look like integers or `true`/`false` are converted; everything else is a string. Floating-point values are not supported yet, so use the defaults for those.

Pong defaults to RAM observations (128 bytes). Pass `--opt obs_type=rgb` for the 210×160×3 screen, which is about 100,000 numbers per step and slow over JSON.

## PPO: `world_ppo`

`world_ppo` trains a PPO agent with a tanh actor-critic, generalized advantage estimation (GAE), the clipped probability ratio, and running normalization of observations and returns. Discrete and continuous actions are both supported; the trainer picks the path from the environment's action space.

### Modes

```bash
lake exe world_ppo --env CartPole-v1 --minutes 3                   # train (default mode)
lake exe world_ppo --env CartPole-v1 --mode eval --episodes 100    # deterministic evaluation, no drawing
lake exe world_ppo --env CartPole-v1 --mode play --episodes 3      # deterministic playback, drawn every step
lake exe world_ppo --selftest                                      # gradient check, continuous and discrete
```

Evaluation picks the most likely action for discrete environments and the mean action for continuous ones. Playback draws every step.

### Training options

| Option | Default | Meaning |
|---|---|---|
| `--minutes` | 10 | Time budget for this run, in minutes |
| `--lr` | 3e-4 | Initial learning rate, decayed linearly to 10% over the budget |
| `--rollout` | 2048 | Environment steps collected per update |
| `--epochs` | 10 | PPO passes over each rollout |
| `--minibatch` | 64 | Minibatch size |
| `--hidden` | 64 | Hidden-layer width |
| `--seed` | 0 | Random seed |
| `--resume` | off | Continue from the checkpoint. The environment and `--hidden` must match the checkpoint. |
| `--no-obs-norm` | off | Turn off observation normalization. Recommended for FrozenLake, whose one-hot observations do not need it. |

### Checkpoints

`--save path` sets the checkpoint file. The default is `ai/weights/<env>_ppo.bin`, for example `ai/weights/cartpole_ppo.bin`. PPO training code lives in `ai/ppo/`; environments stay in `ai/world/`. Training saves once a minute and at the end, so an interrupted run can be continued with `--resume`. Evaluation and playback read the same file.

```bash
lake exe world_ppo --env Walker2d-v5 --minutes 30                  # first session
lake exe world_ppo --env Walker2d-v5 --minutes 30 --resume         # continue later
```

The checkpoint stores the policy, optimizer state, normalization statistics, and elapsed time. Checkpoints contain binary data and are not meant to be committed.

### Measured results

Each result is a single run without tuning:

- **CartPole-v1**, 3 minutes (about 45 updates): the deterministic policy reaches the 500-step cap in 100 of 100 evaluation episodes. Random play averages about 21 steps.
- **FrozenLake-v1** (slippery), 4 minutes: 68% success over 200 evaluation episodes. The optimal policy on this map succeeds about 74% of the time.

## Using the environments from Lean

### Pure-Lean environments

The `World.CartPole` and `World.FrozenLake` modules are pure functions. `step` takes a state and an action and returns the next state, so they are easy to test and reproduce. The slippery FrozenLake transition takes its random number as an argument (`stepSlippery g s a k` with `k : Nat`).

```lean
import World

open World.FrozenLake (defaultGrid)

#eval World.FrozenLake.render defaultGrid ⟨0, 0⟩
#eval World.FrozenLake.step defaultGrid ⟨0, 0⟩ .right
#eval World.CartPole.render World.CartPole.init 0
#eval World.CartPole.step World.CartPole.init .right
```

### Stateful environments: `World.make`

`World.make` creates an environment object with state, similar to `gym.make(id, render_mode=...)`:

```lean
import World.Env

let env ← World.make "CartPole-v1" (renderMode := "ansi") (seed := some 7)
env.reset
let (reward, done) ← env.step 1          -- 0 = push left, 1 = push right
IO.println (← env.render)
```

| `renderMode` | `env.render` returns |
|---|---|
| `"ansi"` (default) | A text frame |
| `"human"` | A JSON state frame, which the browser animation draws |
| `"none"` | An empty string |

Unknown environment IDs and render modes raise an error. `isSlippery := false` gives the deterministic FrozenLake.

### Gymnasium environments: `World.Gym`

`World.Gym.make` checks the native registry first and falls back to the Python bridge:

```lean
import World.Gym
open World.Gym

let env ← make "Walker2d-v5" (seed := 1)
let obs ← env.reset (seed := some 1)                  -- 17 floats
let r ← env.step (.continuous #[0.1, 0, 0, 0, 0, 0])
env.close
```

- A discrete action is `Action.discrete a`. A continuous action is `Action.continuous xs`, with each component inside the bounds given by `Space.box`.
- Observations are flat `Array Float`. `Env.obsShape` gives the shape.
- `make id options seed` passes `options` to `gymnasium.make`.

Running the bridge environments needs Python with `gymnasium`, `mujoco` (for Walker2d and Humanoid), and `ale-py` (for Pong). The interpreter is `python3` unless `WORLD_PYTHON` is set, for example `WORLD_PYTHON=~/.venv/bin/python3`. Run commands from the repository root, because the bridge script is located by a relative path.

Pong is pinned to `Pong-v4`. The installed `ale-py` 0.12 registers `Pong-v0` and `Pong-v4` only, so the `v5` name from the current documentation is not available here. `v4` has no sticky actions.

## Design notes

- Environments are pure functions where possible, which keeps tests and reproductions simple. Randomness is passed in by the caller. The pure modules never perform IO.
- Each render is plain ASCII text. FrozenLake marks the agent with `P`. CartPole draws the cart as `C` and the pole tip as `o` on a 41-column track.
- The bridge is a child process that speaks one JSON object per line over stdin and stdout. ALE's C-level output is redirected to stderr so it cannot corrupt the protocol.
- The PPO trainer runs on the IRNN autograd engine on the CPU and is checked by finite-difference gradient tests.
