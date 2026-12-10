# world：強化學習環境（gym 風格）

[English](README.md) | [繁體中文](README.tw.md)

類似 Python `gym` 套件的強化學習環境庫。所有環境都提供 `step`（單步轉移）、`reward`（獎勵）與文字版 `render`（渲染成字串），可用 `#eval` 或終端機檢查；另有 `World.Animate` 透過內嵌 `web/` 套件（[LeanWeb](https://github.com/ccc-lean/leanweb)）的 WebSocket 把動畫顯示在瀏覽器上。

## 內容

| 模組 | 環境 | 說明 |
|---|---|---|
| `World.FrozenLake` | 凍湖 | gym `FrozenLake-v1` 的 4x4 預設地圖：從 S 走到 G，掉進 H 即失敗；支援打滑（`stepSlippery`，1/3 機率偏離原方向） |
| `World.CartPole` | 小車倒立擺 | gym `CartPole-v1` 的經典力學（Euler 離散化）：推車保持竿直立，車出軌（|x| > 2.4）、竿倒超過 12 度或步數達 500 步則結束，每存活一步得 1 分 |
| `World.Gym` | Gymnasium（Python 橋接） | Pong（`Pong-v4`，ALE）、Walker2d（`Walker2d-v5`）、Humanoid（`Humanoid-v5`）等，經 `gym_bridge.py` 由 Python 執行；見下方一節 |

## 使用範例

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

## 檢查指令

```bash
# 在儲存庫根目錄執行
lake env lean world/Demo.lean   # 文字示範（路線、打滑、平衡策略、render_mode）

# 隨機策略模擬（預設 5 回合）
lake exe world 5
```

## gym 風格：`World.make` 與 `render_mode`（`World.Env`）

`World/Env.lean` 提供對應 `gym.make(id, render_mode=...)` 的環境物件：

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

| render_mode | `env.render` 的輸出 |
|---|---|
| `"ansi"`（預設） | 文字畫面（`#eval`／終端機檢查） |
| `"human"` | JSON 狀態幀（`World.Animate` 的 WebSocket 直接送瀏覽器 canvas） |
| `"none"` | 空字串 |

其他對應：`isSlippery := false` 即 `gym.make("FrozenLake-v1", is_slippery=False)`；
`seed := some n` 設定 `IO` 亂數種子；未知環境或 render_mode 會擲出例外（同 gym）。
環境有內部狀態：`reset` 重開回合、`step` 回傳（獎勵、是否結束）、
回合結束後再 `step` 會擲出錯誤、`policy` 提供預設策略（動畫迴圈用）、
`close` 保留介面。

## 透過 Python 橋接的 Gymnasium 環境（`World.Gym`）

Pong（Atari，ALE）以及 MuJoCo 的 Walker2d、Humanoid 是以 Python 版 Gymnasium 實作，因此 `World.Gym` 以子行程執行：
`world/gym_bridge.py` 透過 stdin／stdout 以 JSON 行協定回應（一行請求、一行回應）。

前置需求（Python）：`gymnasium`、`mujoco`（Walker2d／Humanoid）、`ale-py`（Pong）。直譯器預設為 `python3`，
可用環境變數 `WORLD_PYTHON` 指定（例如 `WORLD_PYTHON=~/.venv/bin/python3`）。需在儲存庫根目錄執行。

```lean
import World.Gym
open World.Gym

let env ← make "Walker2d-v5" (seed := 1)
let obs ← env.reset (seed := some 1)          -- 17 個浮點數
let r ← env.step (.continuous #[0.1, 0, 0, 0, 0, 0])
env.close
```

- 離散動作：`Action.discrete a`（Pong 有 6 個動作）。連續動作：`Action.continuous xs`（Walker2d 6 維、Humanoid 17 維），每維需在 `Space.box` 的邊界內。
- 觀測為扁平的 `Array Float`，`Env.obsShape` 給出形狀（Pong RAM 128、Walker2d 17、Humanoid 348）。
- `make id options` 會把 `options` 傳給 `gymnasium.make`。Pong 預設用 RAM 觀測（128 位元組）；`obs_type=rgb` 會得到 210×160×3 的畫面，但每步約 10 萬個數字，經 JSON 傳輸很慢。

```bash
lake exe gymenv Pong-v4 3 1 2000                       # 3 回合隨機策略，seed 1，最多 2000 步
lake exe gymenv Walker2d-v5 5 1 1000
lake exe gymenv Humanoid-v5 5 1 1000
```

注意：Pong 使用 `v4`，因為目前安裝的 `ale-py` 0.12 只註冊 `Pong-v0`／`v4`（0.28.1 文件中的 `v5` 在此無法使用）；
`v4` 沒有 sticky actions。Walker2d 與 Humanoid 使用 `v5`（目前文件版本）。目前只提供隨機策略示範；
瀏覽器動畫（`World.Animate`）尚未支援這些環境。

## 原生 Gym 環境與 PPO（`World.Gym`、`World.PPO`、`world_ppo`）

`World.Gym.make` 先查原生註冊表，找不到才走 Python 橋接。原生（純 Lean）實作：`CartPole-v1`（觀測 `(x, ẋ, θ, θ̇)`，2 個離散動作）
與 `FrozenLake-v1`（one-hot 位置，4 個動作，預設打滑，可用 `is_slippery=false` 關閉）。其餘環境皆經橋接。

`world_ppo` 可在上述環境訓練 PPO 代理人（tanh actor-critic、GAE、裁切比率、線上觀測／回報正規化），
離散與連續動作都支援：

```bash
lake exe world_ppo --env CartPole-v1 --minutes 3
lake exe world_ppo --env CartPole-v1 --eval --episodes 100    # 確定性策略，不顯示畫面
lake exe world_ppo --env FrozenLake-v1 --minutes 4 --no-obs-norm
lake exe world_ppo --env Walker2d-v5 --resume --minutes 30   # 從存檔接續
lake exe world_ppo --env CartPole-v1 --play --episodes 3     # 每步顯示畫面
lake exe world_ppo selftest                                  # 梯度檢查（連續與離散）
```

存檔預設為目前目錄下的 `<環境>_ppo.bin`（例如 `cartpole_ppo.bin`），可用 `--save` 指定。
每分鐘與結束時各存一次，因此中斷後可用 `--resume` 接續。

實測結果（各跑一次，未調參）：CartPole-v1 訓練 3 分鐘，貪婪策略在 100/100 回合都撐滿 500 步；
FrozenLake-v1（打滑）訓練 4 分鐘，200 回合成功率 68%（最佳策略約 74%）。

## 執行檔：`render_mode` 由命令列決定

兩個環境各有獨立執行檔（共用 `World/WebAnim.lean` 的呈現工具），用法相同：

```bash
sh leanweb/tls/build.sh   # 前置：leanweb 的 TLS 後端（需 Rust；只需一次）

# 在儲存庫根目錄執行
lake exe frozenlake [render_mode] [參數]
lake exe cartpole   [render_mode] [參數]
```

| render_mode | 行為 | 第二參數 |
|---|---|---|
| `ansi`（預設） | 終端機文字動畫（ANSI 清屏碼逐幀重繪） | 回合數（預設 3） |
| `human` | 瀏覽器動畫：啟動 LeanWeb WebSocket 伺服器、自動開瀏覽器，canvas 逐幀繪製 | 埠號（FrozenLake 預設 8765、CartPole 8766） |
| `none` | 不渲染，每回合結束印一行摘要（步數、累計獎勵、結果） | 回合數（預設 3） |

範例：

```bash
lake exe cartpole ansi 1          # 終端機看平衡策略（可撐滿 500 步）
lake exe frozenlake none 5        # 只看 5 回合的統計（通常掉進洞）
lake exe cartpole human 8766      # 瀏覽器動畫（http://127.0.0.1:8766/）
lake exe frozenlake human         # 瀏覽器動畫（http://127.0.0.1:8765/）
```

`human` 模式的頁面按鈕透過 WebSocket 送 JSON 指令 `{"cmd": "..."}`：
`restart`（重開回合）、`pause`（暫停／繼續）、`slow`／`fast`（放慢／加快）。
伺服器以 `World.make id (renderMode := "human")` 建立環境，通用動畫迴圈為
「`env.render` 送幀 → `env.step (← env.policy)` → …」；每條連線有獨立的環境物件，
斷線時傳送迴圈結束；瀏覽器斷線後會自動重連。

## 設計說明

- 環境是純函式：`step : State → Action → StepResult`，方便測試與重現。
- 打滑與隨機策略所需的亂數由呼叫端傳入（凍湖的 `stepSlippery` 收一個 `k : Nat`；執行檔用 `IO.rand` 產生），函式庫本身不碰 `IO`。
- 兩個環境都有 `render` 把狀態畫成 ASCII 文字：凍湖用 `P` 標示代理人位置，倒立擺用 `C`（車）與 `o`（竿尖）在 41 欄寬的軌道上呈現。
