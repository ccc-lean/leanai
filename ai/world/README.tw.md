# world：強化學習環境

[English](README.md) | [繁體中文](README.tw.md)

`world` 是仿照 Python `gym` 的強化學習環境庫，提供：

- **環境**：以純 Lean 實作的 CartPole、FrozenLake；其餘 Gymnasium 環境（Pong、Walker2d、Humanoid 等）經 Python 橋接執行。
- **PPO 訓練器**：同時支援離散與連續動作空間。
- **命令列工具**：在終端機或瀏覽器中觀看環境。

## 快速開始

```bash
# 在儲存庫根目錄執行
lake env lean ai/world/examples/Demo.lean                        # 純 Lean 環境的文字示範
lake exe world --episodes 5                          # 隨機策略模擬
lake exe cartpole --mode ansi                        # 在終端機看平衡策略
lake exe world_ppo --env CartPole-v1 --minutes 3     # 訓練 PPO 代理人 3 分鐘
lake exe world_ppo --env CartPole-v1 --mode eval     # 評估已存檔的代理人
```

## 環境

| 環境 | 實作 | 觀測 | 動作 | 回合上限 |
|---|---|---|---|---|
| `CartPole-v1` | 純 Lean（`World.CartPole`） | `(x, ẋ, θ, θ̇)` | 0 = 左推，1 = 右推 | 500 步；`\|x\| > 2.4` 或 `\|θ\| > 12°` 時結束 |
| `FrozenLake-v1` | 純 Lean（`World.FrozenLake`） | 格子位置的 one-hot（16 維） | 0 左、1 下、2 右、3 上 | 100 步；預設打滑 |
| `Pong-v4` | Python 橋接（ALE） | 預設為 RAM 位元組（128 維） | 6 個離散動作 | Gymnasium 預設 |
| `Walker2d-v5` | Python 橋接（MuJoCo） | 17 個浮點數 | 6 個連續動作 | Gymnasium 預設 |
| `Humanoid-v5` | Python 橋接（MuJoCo） | 348 個浮點數 | 17 個連續動作 | Gymnasium 預設 |

`CartPole-v1` 與 `FrozenLake-v1` 以原生方式註冊，優先於橋接。其他 ID 會交給 Gymnasium。

## 命令列慣例

本目錄的所有執行檔遵循相同規則：

- 參數寫成 `--名稱 值`，名稱用 kebab-case。`--resume` 這類開關不帶值。
- 沒有位置參數。環境以 `--env <id>` 指定；固定環境的 `cartpole`、`frozenlake` 除外。
- `--help` 印出用法並以 0 結束。
- 遇到未知參數、缺少值或數字格式錯誤時，印出錯誤並以 1 結束。

| 執行檔 | 用途 | 參數（括號內為預設值） |
|---|---|---|
| `lake exe world` | 凍湖與小車倒立擺的隨機策略模擬 | `--episodes`（5）、`--seed`（0） |
| `lake exe cartpole` | 小車倒立擺的檢視器 | `--mode` ansi \| human \| none（ansi）、`--episodes`（3）、`--port`（8766） |
| `lake exe frozenlake` | 凍湖的檢視器 | `--mode` ansi \| human \| none（ansi）、`--episodes`（3）、`--port`（8765） |
| `lake exe gymenv` | 任意環境的隨機策略執行器 | `--env`（必填）、`--episodes`（1）、`--seed`（0）、`--max-steps`（1000）、`--opt key=value`（可重複） |
| `lake exe world_ppo` | PPO 訓練、評估、播放 | `--env`（必填）、`--mode` train \| eval \| play（train），另有下方的訓練參數；`--selftest` |

### 檢視器模式

`cartpole` 與 `frozenlake` 共用同樣的三種模式：

| `--mode` | 輸出 |
|---|---|
| `ansi`（預設） | 終端機文字動畫，逐幀重繪 |
| `human` | 瀏覽器動畫，位於 `http://127.0.0.1:<埠號>/`，透過 LeanWeb 的 WebSocket 提供。瀏覽器會自動開啟。 |
| `none` | 不渲染，每回合印一行摘要。 |

`human` 模式下，頁面按鈕會透過 WebSocket 送出 JSON 指令：`restart` 重開回合、`pause` 暫停或繼續、`slow` 與 `fast` 調整速度。每條連線有獨立的環境物件，瀏覽器斷線後會自動重連。

`human` 模式需要 TLS 函式庫，請用 `sh web/framework/tls/build.sh` 建置一次（需要 Rust／cargo）。

```bash
lake exe cartpole --mode human                       # http://127.0.0.1:8766/
lake exe frozenlake --mode human --port 9000         # http://127.0.0.1:9000/
lake exe frozenlake --mode none --episodes 5         # 5 回合，只印摘要
```

### Gymnasium 執行器：`gymenv`

```bash
lake exe gymenv --env Pong-v4 --episodes 3 --seed 1 --max-steps 2000
lake exe gymenv --env Walker2d-v5 --episodes 5 --max-steps 1000
lake exe gymenv --env Humanoid-v5 --opt healthy_z_range=1
```

`--opt key=value` 會把選項傳給 `gymnasium.make`。看起來像整數或 `true`／`false` 的值會轉型，其餘為字串。目前不支援浮點數選項，需要時請使用預設值。

Pong 預設使用 RAM 觀測（128 位元組）。若要 210×160×3 的畫面，請加上 `--opt obs_type=rgb`；每步約 10 萬個數字，經 JSON 傳輸會很慢。

## PPO：`world_ppo`

`world_ppo` 以 tanh actor-critic、廣義優勢估計（GAE）、裁切機率比率，以及觀測與回報的線上正規化訓練 PPO 代理人。離散與連續動作都支援，訓練器會依環境的動作空間自動選擇路徑。

### 模式

```bash
lake exe world_ppo --env CartPole-v1 --minutes 3                   # 訓練（預設模式）
lake exe world_ppo --env CartPole-v1 --mode eval --episodes 100    # 確定性評估，不顯示畫面
lake exe world_ppo --env CartPole-v1 --mode play --episodes 3      # 確定性播放，每步顯示畫面
lake exe world_ppo --selftest                                      # 梯度檢查（連續與離散）
```

評估時，離散環境取機率最高的動作，連續環境取平均動作。播放會逐步顯示畫面。

### 訓練參數

| 參數 | 預設 | 說明 |
|---|---|---|
| `--minutes` | 10 | 本次執行的時間預算（分鐘） |
| `--lr` | 3e-4 | 初始學習率，在時間預算內線性衰減到 10% |
| `--rollout` | 2048 | 每次更新取樣的環境步數 |
| `--epochs` | 10 | 每批取樣資料的 PPO 迭代次數 |
| `--minibatch` | 64 | 小批次大小 |
| `--hidden` | 64 | 隱藏層寬度 |
| `--seed` | 0 | 隨機種子 |
| `--resume` | 關 | 從存檔接續訓練。環境與 `--hidden` 必須與存檔相符。 |
| `--no-obs-norm` | 關 | 關閉觀測正規化。FrozenLake 的 one-hot 觀測不需要，建議關閉。 |

### 存檔

`--save 路徑` 指定存檔位置，預設為 `ai/weights/<環境>_ppo.bin`，例如 `ai/weights/cartpole_ppo.bin`。PPO 訓練程式在 `ai/ppo/`，環境本體留在 `ai/world/`。訓練每分鐘與結束時各存一次，因此中斷後可用 `--resume` 接續。評估與播放讀取同一個檔案。

```bash
lake exe world_ppo --env Walker2d-v5 --minutes 30                  # 第一次訓練
lake exe world_ppo --env Walker2d-v5 --minutes 30 --resume         # 之後接續
```

存檔包含策略、優化器狀態、正規化統計與已用時間。存檔是二進位資料，不建議放進版本控制。

### 實測結果

以下各為一次未調參的執行結果：

- **CartPole-v1**，訓練 3 分鐘（約 45 次更新）：確定性策略在 100 回合評估中，全部撐滿 500 步上限。隨機策略平均約 21 步。
- **FrozenLake-v1**（打滑），訓練 4 分鐘：200 回合評估的成功率為 68%。此地圖的最佳策略成功率約 74%。

## 在 Lean 中使用環境

### 純 Lean 環境

`World.CartPole` 與 `World.FrozenLake` 兩個模組是純函式。`step` 接收狀態與動作，回傳下一個狀態，方便測試與重現。打滑的凍湖轉移由呼叫端傳入隨機數（`stepSlippery g s a k`，`k : Nat`）。

```lean
import World

open World.FrozenLake (defaultGrid)

#eval World.FrozenLake.render defaultGrid ⟨0, 0⟩
#eval World.FrozenLake.step defaultGrid ⟨0, 0⟩ .right
#eval World.CartPole.render World.CartPole.init 0
#eval World.CartPole.step World.CartPole.init .right
```

### 有狀態的環境：`World.make`

`World.make` 建立一個帶狀態的環境物件，類似 `gym.make(id, render_mode=...)`：

```lean
import World.Env

let env ← World.make "CartPole-v1" (renderMode := "ansi") (seed := some 7)
env.reset
let (reward, done) ← env.step 1          -- 0 = 左推，1 = 右推
IO.println (← env.render)
```

| `renderMode` | `env.render` 的回傳值 |
|---|---|
| `"ansi"`（預設） | 文字畫面 |
| `"human"` | JSON 狀態幀，由瀏覽器動畫繪製 |
| `"none"` | 空字串 |

未知的環境 ID 或 render 模式會擲出錯誤。`isSlippery := false` 會得到確定性的凍湖。

### Gymnasium 環境：`World.Gym`

`World.Gym.make` 先查原生註冊表，找不到再走 Python 橋接：

```lean
import World.Gym
open World.Gym

let env ← make "Walker2d-v5" (seed := 1)
let obs ← env.reset (seed := some 1)                  -- 17 個浮點數
let r ← env.step (.continuous #[0.1, 0, 0, 0, 0, 0])
env.close
```

- 離散動作為 `Action.discrete a`；連續動作為 `Action.continuous xs`，每個分量需在 `Space.box` 給定的範圍內。
- 觀測是扁平的 `Array Float`，`Env.obsShape` 給出形狀。
- `make id options seed` 會把 `options` 傳給 `gymnasium.make`。

執行橋接環境需要 Python，並安裝 `gymnasium`、`mujoco`（Walker2d、Humanoid 用）與 `ale-py`（Pong 用）。直譯器預設為 `python3`，可用 `WORLD_PYTHON` 指定，例如 `WORLD_PYTHON=~/.venv/bin/python3`。請在儲存庫根目錄執行，因為橋接腳本是以相對路徑找到的。

Pong 固定使用 `Pong-v4`。目前安裝的 `ale-py` 0.12 只註冊 `Pong-v0` 與 `Pong-v4`，因此文件中的 `v5` 在此無法使用。`v4` 沒有 sticky actions。

## 設計說明

- 環境盡可能做成純函式，方便測試與重現。隨機性由呼叫端傳入，純函式模組不做任何 IO。
- 渲染都是純 ASCII 文字：凍湖用 `P` 標示代理人，倒立擺在 41 欄的軌道上以 `C` 表示車、`o` 表示竿尖。
- 橋接是子行程，透過 stdin／stdout 以每行一個 JSON 物件溝通。ALE 的 C 層輸出會被導向 stderr，避免破壞協定。
- PPO 訓練器跑在 IRNN 的自動微分引擎上（CPU），並以有限差分的梯度測試驗證。
