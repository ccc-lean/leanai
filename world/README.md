# world：強化學習環境（gym 風格）

類似 Python `gym` 套件的強化學習環境庫。所有環境都提供 `step`（單步轉移）、`reward`（獎勵）與文字版 `render`（渲染成字串），可用 `#eval` 或終端機檢查；另有 `World.Animate` 透過 [leanweb](https://github.com/ccc-lean/leanweb) 的 WebSocket 把動畫顯示在瀏覽器上。

## 內容

| 模組 | 環境 | 說明 |
|---|---|---|
| `World.FrozenLake` | 凍湖 | gym `FrozenLake-v1` 的 4x4 預設地圖：從 S 走到 G，掉進 H 即失敗；支援打滑（`stepSlippery`，1/3 機率偏離原方向） |
| `World.CartPole` | 小車倒立擺 | gym `CartPole-v1` 的經典力學（Euler 離散化）：推車保持竿直立，車出軌（|x| > 2.4）、竿倒超過 12 度或步數達 500 步則結束，每存活一步得 1 分 |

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
# 文字示範（凍湖成功／失敗路線、打滑、倒立擺推到底與平衡策略、render_mode）
lake env lean Demo.lean

# 執行檔：隨機策略模擬（預設 5 回合）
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

## 瀏覽器動畫（`World.Animate`，`render_mode="human"`）

前置：`leanweb` 以 git submodule 放在本 repo 的 `leanweb/`，其 TLS 後端需先建置
（即使只用 HTTP，連結時仍需要這些符號）：

```bash
git submodule update --init   # 首次
sh leanweb/tls/build.sh       # 需要 Rust（cargo）
```

啟動：

```bash
cd world
lake build animate
lake exe animate 8765    # 或 ./.lake/build/bin/animate 8765
```

開啟 <http://127.0.0.1:8765/> 可看到兩個即時動畫面板：

| 面板 | WebSocket 端點 | 內容 |
|---|---|---|
| FrozenLake（打滑版） | `/ws/lake` | canvas 繪製 4x4 地圖與代理人；以「朝目標走＋偶爾隨機」的策略逐幀更新（每步 250ms），回合結束顯示結果並自動重開 |
| CartPole（平衡策略） | `/ws/cart` | canvas 繪製小車與倒立竿，以 `policyBalance` 策略逐步模擬（每步 30ms） |

伺服器以 `World.make id (renderMode := "human")` 建立環境，通用動畫迴圈為
「`env.render` 送幀 → `env.step (← env.policy)` → …」。

頁面上的按鈕透過 WebSocket 送出 JSON 指令
`{"cmd": "..."}`：`restart`（重開回合）、`pause`（暫停／繼續）、
`slow`／`fast`（放慢／加快）。伺服器端每條連線有獨立的環境物件，
斷線時傳送迴圈結束。

## 設計說明

- 環境是純函式：`step : State → Action → StepResult`，方便測試與重現。
- 打滑與隨機策略所需的亂數由呼叫端傳入（凍湖的 `stepSlippery` 收一個 `k : Nat`；執行檔用 `IO.rand` 產生），函式庫本身不碰 `IO`。
- 兩個環境都有 `render` 把狀態畫成 ASCII 文字：凍湖用 `P` 標示代理人位置，倒立擺用 `C`（車）與 `o`（竿尖）在 41 欄寬的軌道上呈現。
