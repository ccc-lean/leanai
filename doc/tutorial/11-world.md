# 第 11 章：強化學習環境與 PPO（`world/` + `model/ppo/`）

> **對應 Python 套件**：Gymnasium（`gym.make`／`reset`／`step`）＋
> Stable-Baselines3 的 PPO。環境 ID、動作編號、參數名都刻意對齊 gym。
>
> **學完能做什麼**：在 Lean 裡跑 FrozenLake（凍湖）與 CartPole（小車倒立擺）
> 兩個經典環境——純函數版逐步模擬、gym 風格的 `World.make` 物件、
> 終端機／瀏覽器檢視器——並用 PPO 訓練代理人、評估與播放已存檔的策略。

## 核心概念：環境、代理人、獎勵

強化學習的迴圈只有一句話：**代理人看狀態、選動作、環境回新狀態與獎勵**，
重複到回合結束。代理人的目標是讓累計獎勵最大。

- **FrozenLake-v1**：4×4 冰湖，從左上走到右下目標得 1 分，掉進洞結束得 0 分。
  難點是冰面**打滑**（預設）：你想往右，實際可能往右、往下或往上
  （各 1/3）。動作：0 左、1 下、2 右、3 上。
- **CartPole-v1**：小車上立一根竿，每步只能左推或右推（動作 0／1），
  竿倒超過 12° 或車出界（|x| > 2.4）就結束；撐住一步得 1 分，上限 500 步。
  觀測是 `(x, ẋ, θ, θ̇)` 四個浮點數。

leanai 的設計分三層，由內而外：

1. **純函數環境**（`World.FrozenLake`／`World.CartPole`）：`step` 接收狀態與
   動作、回傳新狀態，不做 IO。隨機性（打滑）由呼叫端傳入，所以完全可重現、
   可測試。
2. **gym 風格物件**（`World.make`）：有內部狀態的環境，`reset`／`step`／
   `render`，和 Python 的 `gym.make(id, render_mode=...)` 同形狀。
3. **PPO 訓練器**（`model/ppo/`，執行檔 `world_ppo`）：tanh actor-critic +
   GAE + 裁切機率比率，離散與連續動作都支援，跑在 IRNN 自動微分引擎上。

其他 Gymnasium 環境（Pong、Walker2d、Humanoid 等）經 Python 橋接執行
（`World.Gym`），需要 Python + `gymnasium` 等套件，見 11.4。

## 11.1 純函數版：一步一步走

直覺：狀態就是一個值，`step` 就是函數。想重現任何一局，把動作序列
餵進去即可——`world/Demo.lean` 就是這樣示範的。

```lean
import World
open World.FrozenLake (defaultGrid)

def main : IO Unit := do
  IO.println (World.FrozenLake.render defaultGrid ⟨0, 0⟩)
  -- 從 (列2, 行3) 往下走進目標
  let r := World.FrozenLake.step defaultGrid ⟨2, 3⟩ .down
  IO.println s!"state={r.state} reward={r.reward} done={r.done}"
```

預期輸出：

```
P F F F
F H F H
F F F H
H F F G
state=(列 3, 行 3) reward=1.000000 done=true
```

地圖符號：`P` 是代理人、`S` 起點、`F` 安全冰面、`H` 洞、`G` 目標。
`step` 回傳 `StepResult`（`state`／`reward`／`done`）；動作是
`.left/.down/.right/.up`。打滑版用 `stepSlippery grid state action k`，
其中 `k : Nat` 決定實際方向（0 原方向、1 順時針、2 逆時針）——
隨機數由你傳入，函數本身是確定的。

CartPole 同理：`World.CartPole.init` 是初始狀態（全零），
`World.CartPole.step state .right` 推一步，
`World.CartPole.isDone state steps` 判斷結束，
`World.CartPole.render state steps` 畫文字畫面，
內建的 `policyBalance` 是一個能撐滿 500 步的手寫平衡策略，
可以當作「好策略長什麼樣」的參照。

直接跑完整示範（在 leanai 根目錄）：

```bash
lake env lean world/Demo.lean
```

## 11.2 gym 風格：`World.make`

寫訓練迴圈或互動程式時，有狀態的物件比較順手：

```lean
import World

def main : IO Unit := do
  let env ← World.make "CartPole-v1" (renderMode := "ansi") (seed := some 7)
  env.reset
  let (reward, done) ← env.step 1   -- 0 = 左推，1 = 右推
  IO.println (← env.render)
  IO.println s!"reward={reward} done={done}"
```

預期輸出：

```
                    o
|                   C                   |
x = 0.000000  θ = 0.000000  步數 1
reward=1.000000 done=false
```

`env.step` 回傳 `(獎勵, 是否結束)`；回合結束後再 `step` 會擲出錯誤，
要先 `env.reset`。`renderMode` 三種：`"ansi"` 文字畫面（預設）、
`"human"` 回傳 JSON 狀態幀（給瀏覽器動畫用）、`"none"` 空字串。
FrozenLake 可加 `(isSlippery := false)` 得到確定性版本
（對應 gym 的 `is_slippery=False`）；未知的環境 ID 或 render 模式會擲錯。

命令列檢視器（不寫程式就能看）：

```bash
lake exe world --episodes 5            # 兩環境隨機策略模擬
lake exe cartpole --mode ansi          # 終端機動畫（預設）
lake exe frozenlake --mode none --episodes 5   # 只印每回合摘要
lake exe cartpole --mode human         # 瀏覽器動畫 http://127.0.0.1:8766/
```

`human` 模式需要 TLS 函式庫，先 `sh web/tls/build.sh` 建一次（需要 cargo）；
`frozenlake` 預設埠 8765、`cartpole` 8766，可用 `--port` 改。

## 11.3 PPO：訓練代理人

直覺：PPO 讓代理人先用目前策略玩很多局（rollout），再用「哪些動作
比平均好」來微調策略網路，但每步調整幅度有上限（裁切），避免一口氣
改壞。leanai 的實作同時支援離散（CartPole、FrozenLake、Pong）與
連續動作（Walker2d、Humanoid），依環境動作空間自動選擇路徑。

```bash
# 訓練 3 分鐘（預設 --mode train）
lake exe world_ppo --env CartPole-v1 --minutes 3
# 確定性評估已存檔策略（不顯示畫面）
lake exe world_ppo --env CartPole-v1 --mode eval --episodes 100
# 播放：每步顯示畫面
lake exe world_ppo --env CartPole-v1 --mode play --episodes 3
# 梯度檢查（連續與離散各一）
lake exe world_ppo --selftest
```

存檔預設在 `model/weights/<環境>_ppo.bin`，例如
`model/weights/cartpole_ppo.bin`、`model/weights/frozenlake_ppo.bin`、
`model/weights/walker2d_ppo.bin`（倉庫裡已有這三個訓練好的權重，
可以直接 `--mode eval`／`play` 看效果）。訓練每分鐘與結束時各存一次，
中斷後加 `--resume` 接續（環境與 `--hidden` 須與存檔相符）；
`--save 路徑` 可改存檔位置。存檔含策略、優化器狀態、正規化統計與
已用時間，是二進位資料。

常用訓練參數（括號內為預設）：`--minutes`（10）時間預算、
`--lr`（3e-4，線性衰減到 10%）、`--rollout`（2048）每次更新取樣步數、
`--epochs`（10）、`--minibatch`（64）、`--hidden`（64）隱藏層寬度、
`--seed`（0）、`--no-obs-norm` 關閉觀測正規化
（FrozenLake 的 one-hot 觀測不需要，建議關閉）。

實測參考（未調參、單次執行）：CartPole 訓練 3 分鐘後，確定性策略
100 回合評估全部撐滿 500 步（隨機策略平均約 21 步）；
打滑 FrozenLake 訓練 4 分鐘，200 回合成功率 68%
（此地圖最佳策略約 74%）。

想在程式裡呼叫訓練器，入口在 `model/ppo/PPO.lean`：
`PPO.train (cfg : PPO.Cfg) (log : String → IO Unit)` 與
`PPO.evaluate savePath episodes render log`，
`PPO.defaultSave env` 給預設存檔路徑；`Cfg` 欄位與上面 CLI 參數一一對應。

## 11.4 其他 Gymnasium 環境（Python 橋接）

`World.Gym.make` 先查原生註冊表（CartPole、FrozenLake），
找不到就走 Python 橋接（子行程，stdin/stdout 每行一個 JSON）：

```lean
import World.Gym
open World.Gym

def example : IO Unit := do
  let env ← make "Walker2d-v5" (seed := 1)
  let obs ← env.reset (seed := some 1)                  -- 17 個浮點數
  let r ← env.step (.continuous #[0.1, 0, 0, 0, 0, 0])
  env.close
```

離散動作為 `Action.discrete a`，連續為 `Action.continuous xs`；
觀測是扁平 `Array Float`。執行需要 Python 與 `gymnasium`
（Walker2d／Humanoid 另需 `mujoco`，Pong 需 `ale-py`），
直譯器預設 `python3`，可用環境變數 `WORLD_PYTHON` 指定；
請在儲存庫根目錄執行（橋接腳本以相對路徑尋找）。
命令列版是 `lake exe gymenv --env Walker2d-v5 --episodes 5`。

## 常用 API 表

| 用途 | API／指令 | 說明 |
|---|---|---|
| 凍湖純函數 | `World.FrozenLake.step grid state action` | 回 `StepResult`；`stepSlippery ... k` 打滑版 |
| 凍湖地圖 | `World.FrozenLake.defaultGrid`、`render grid state` | 4×4 預設圖 |
| 倒立擺純函數 | `World.CartPole.init`、`step state .left/.right`、`isDone`、`render` | `policyBalance` 手寫策略 |
| gym 物件 | `World.make id (renderMode := "ansi") (seed := some n)` | FrozenLake 可加 `isSlippery` |
| 環境操作 | `env.reset`、`env.step a` → `(獎勵, 結束)`、`env.render` | 動作 `Nat` |
| 檢視器 | `lake exe cartpole/frozenlake --mode ansi\|human\|none` | human 需先建 TLS 後端 |
| 隨機模擬 | `lake exe world --episodes N`、`lake exe gymenv --env ID` | |
| PPO 訓練 | `lake exe world_ppo --env ID --minutes M [--resume]` | 存 `model/weights/<環境>_ppo.bin` |
| PPO 評估／播放 | `--mode eval`／`--mode play` | 確定性策略 |
| PPO 程式介面 | `PPO.train cfg log`、`PPO.evaluate path episodes render log` | `model/ppo/PPO.lean` |
| 橋接環境 | `World.Gym.make id`、`env.reset/step/close` | 需 Python + gymnasium |

## 練習

1. **走出凍湖**：用純函數 `step` 驗證動作序列
   `[.right, .right, .down, .down, .down, .right]` 能到達目標得 1 分，
   再找一條更短的成功路線。提示：`world/Demo.lean` 的 `lakeTrace`
   已示範如何逐步印出；注意 `(1,1)`、`(1,3)`、`(2,3)`、`(3,0)` 是洞。
2. **隨機策略有多差**：跑 `lake exe world --episodes 20`，
   看 CartPole 隨機策略平均撐幾步，再和 `--mode eval` 的訓練後策略比。
3. **訓練自己的代理人**：`lake exe world_ppo --env FrozenLake-v1
   --minutes 2 --no-obs-norm --save /tmp/my_lake_ppo.bin`，
   再用 `--mode eval --save /tmp/my_lake_ppo.bin` 評估成功率。
   提示：用 `--save` 指向暫存路徑，就不會覆蓋倉庫裡的權重。

## 下一步

- 上一章：[10-graph.md](10-graph.md)
- 下一章：[12-gui-image-ffmpeg.md](12-gui-image-ffmpeg.md)
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
