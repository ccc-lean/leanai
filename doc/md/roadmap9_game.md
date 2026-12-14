# web Game 套件藍圖 v2：Phaser／three.js 前端遊戲 + leanai WebSocket 後端

> 本版取代 v1（伺服器權威模擬）藍圖。v1 的 TurnServer/RealtimeServer/
> Game.Gomoku/Game.Pong「伺服器持有遊戲狀態」路線與需求不符，退役（見下表）。

## 定位（誰負責什麼）

| 層 | 技術 | 負責 |
|---|---|---|
| **遊戲本體（前端）** | **Phaser 3**（2D：場景/物理/精靈/輸入）、**three.js**（3D：場景/相機/燈光/材質） | 遊戲邏輯、渲染、輸入、音效——全部在 js/css/html |
| **伺服器（後端）** | leanai `Web`（HTTP/1.1 + WebSocket） | 只做 server：靜態頁面（html/js/css）、WebSocket 房間/配對/轉發、在場名單、聊天、排行榜 |
| **通訊** | WebSocket（JSON 封套） | 前後端唯一通道；伺服器**不懂遊戲語意**，只路由訊息 |
| **工具鏈（可選）** | Node.js / npm / Vite | 開發與打包；預設走零建置（CDN importmap），不上 node 也能跑 |

一句話：**後端是遊戲大廳伺服器（lobby/relay server），不是遊戲主機。**

## 與 v1 交付物的清算

| v1 交付物 | 處置 | 理由 |
|---|---|---|
| `Web.*`（HTTP/WebSocket/Hub/Static/Session/Framework） | ✅ 保留 | 本來就是地基 |
| `Game.Room`/`Lobby`（房間/重連/房主/密碼/廣播，GameCheck 34/34 的一部分） | ✅ 保留 | 正好是新架構的後端核心 |
| `Game.Core`（純函式 `Game` 型別類、seeded RNG） | 📦 保留不接線 | 未來做伺服器端驗證/AI 玩家才用；不在關鍵路徑 |
| `Game.Input`/`Canvas`/`Loop`（單人 tick、伺服器渲染幀） | 📦 保留不接線 | 單人 JSON 幀玩法仍可用，但非主線 |
| `Game.Net` 的 `TurnServer`/`RealtimeServer`（伺服器持遊戲狀態、`legal?` 權威） | ❌ **退役**，由 `Game.Relay` 取代 | 遊戲狀態移到前端；伺服器只轉發 |
| `Game.Gomoku`/`Game.Pong`（伺服器模擬）與 `gomokudemo`/`pongdemo` | ❌ **退役**（git 歷史保留） | 同上 |

## 前端架構（遊戲本體）

```
web/examples/game/<demo>/public/
├── index.html      # importmap（CDN）+ <div id="game"> + <script type="module" src="main.js">
├── main.js         # 遊戲進入點；連 ws、收發封套、餵給場景
├── scenes/*.js     # 遊戲邏輯（Phaser Scene / three.js 場景更新迴圈）
└── style.css
```

- **2D＝Phaser 3**：`new Phaser.Game({ scene })`；Arcade physics；多人群組
  用 Phaser 內建 tween/anim；版本鎖 `phaser@3.90`。
- **3D＝three.js**：ES module；`WebGLRenderer` + `PerspectiveCamera`；
  遠端玩家的物件用 client-side 插值（lerp/slerp）；版本鎖 `three@0.171`。
- **零建置為預設**：`importmap` 指到 CDN（esm.sh/unpkg），後端 `Web.Static`
  直接服務目錄——不裝 node 也能玩。
- **Node.js 可選**：Vite dev server（HMR、打包、壓縮）作為 Phase C 選配；
  產物 `dist/` 交給 `Web.Static` 服務。leanai 後端永遠是 ws 來源，
  vite 只做前端工具，不代理 ws。

## 後端設計（`Game.Relay`，取代 Game.Net 的兩個 Server）

伺服器只維護三件事：**房間成員名單、誰是房主、訊息路由**。

### 封套協定（JSON over WebSocket）

下行（伺服器 → 客戶端）：

| t | 欄位 | 意義 |
|---|---|---|
| `welcome` | player, room, players, host | 加入成功；含自己的 PlayerId 與名單 |
| `join` / `leave` | player, name | 成員異動（廣播） |
| `host` | player | 房主轉移（廣播） |
| `relay` | from, payload | 遊戲訊息轉發（payload 不解讀、不驗證） |

上行（客戶端 → 伺服器）：

| t | 欄位 | 意義 |
|---|---|---|
| `join` | room, name, player? | 加入/重連（重用 Game.Room 的座位重綁） |
| `leave` | — | 離開（斷線也自動 leave） |
| `relay` | to?, payload | `to` 省略＝廣播全房；`to=player`＝單播 |
| `kick` | target | 僅房主（沿用 Room.kick） |

防護：payload 大小上限（如 4KB）、每連線速率上限、房間人數上限——
全部沿用/包裝 `Web.Security` 限流與 `Room` 容量。

### 兩種同步模式（前端擇一實現，後端無感）

- **模式 B「全員廣播」**（預設、最簡）：每個客戶端模擬**自己的**物件，
  以 ~10Hz 送 `relay{payload:{pos,...}}`，伺服器廣播；各端渲染他人時做插值。
  適合走位型/動作型小遊戲；無中央裁判。
- **模式 A「房主權威」**：房主（首位加入者）跑遊戲模擬，其他客戶端送
  `relay{to:host}` 的操作事件；房主送 `relay` 的世界狀態快照給全房。
  適合需要一致規則的遊戲（如桌遊）；防作弊能力＝房主可信。

## 目錄結構（調整後）

```
web/
├── Game.lean            # 根模組
├── Game/
│   ├── Core.lean        # （保留，不接線）
│   ├── Room.lean        # ✅ 房間/大廳（後端核心）
│   ├── Relay.lean       # 🆕 封套 + RelayServer（取代 Net.lean）
│   └── Page.lean        # 🆕 遊戲頁組裝：靜態目錄 + ws 端點 + importmap 模板
├── examples/game/
│   ├── phaser-demo/     # 🆕 2D：Phaser 多人走位（模式 B）
│   │   └── public/{index.html,main.js,scenes/game.js,style.css}
│   ├── three-demo/      # 🆕 3D：three.js 共享場景（模式 B）
│   │   └── public/{index.html,main.js,world.js,style.css}
│   └── Snake.lean       # （保留：單人 JSON 幀玩法）
└── tests/GameCheck.lean
```

`Game.Page`：`serveGame (dir) (wsHandler) (port)` 一行起一個遊戲站
（`/` → index.html、`/assets/*` → 靜態、`/ws` → Relay、內建 importmap 模板）。

## 版本計畫

| # | 項目 | 規模 | 驗收 |
|---|---|---|---|
| V3 | `Game.Relay`（封套/RelayServer/房主/單播廣播/上限）+ 退役 v1 權威碼 ✅ | M | `GameCheck`：路由/房主轉移/斷線清理/上限；**瀏覽器手動**：兩分頁互見 |
| V4 | `Game.Page` + phaser-demo（2D，模式 B）：移動同步、遠端玩家插值 ✅ | M | `GameCheck` 頁面組裝；Mac 瀏覽器：兩分頁各控一角、位移平滑 |
| V5 | three-demo（3D，模式 B）：共享場景、遠端物件插值（OrbitControls 併入 V7 選配）✅ | M | 同上（3D 版） |
| V6 | 完整小遊戲：Phaser 多人貪食蛇（模式 A，房主權威）+ 聊天 + 排行榜 ✅ | M | 房主斷線→房主轉移→遊戲續行；分數入榜 |
| V7 | （選配）Vite/node 打包路線 | S | 設定檔交付 ✅（`npm install` 需網路，未在此環境執行；跑通列為後續） |

### V3 交付註記（2026-12-14）✅

- `web/Game/Relay.lean`：`RelayUplink`（join/leave/kick/relay）、下行封套
  （welcome/join/leave/host/relay/error）、`RelayServer.handle`（連線身份
  `(房間, 玩家)` 由 recv 迴圈攜帶）、`onDisconnect`（斷線清理：leave +
  房主轉移廣播 + roster）、payload 上限（`Json.compress` 後位元組數）。
- 退役：`Game/Net.lean`、`Game/Gomoku.lean`、`Game/Pong.lean` 與
  `gomokudemo`/`pongdemo` exe 自工作樹移除（git 歷史保留）。
- 語意補丁：`Room.join` 在座位已移除但 id 空閒時**重用 hint 的 PlayerId**——
  客戶端自存的 id（localStorage）跨斷線穩定。
- 驗證：`GameCheck.lean` 47/47（relay 12 項：welcome/廣播/單播跳過非成員/
  超限拒絕/僅房主可踢/leave 房主轉移/重連重用 id/斷線清理/封套解析）。

### V4 交付註記（2026-12-14）✅

- `web/Game/Page.lean`：`Page.serveRelay (dir) (room) (capacity) (port)` 一行
  起遊戲站（`/*path` → `Web.serveFileConditional` 服務目錄、`/ws` → Relay）、
  `Page.serve`（自訂 ws handler 版）。
- `web/examples/game/phaser-demo/public/`：index.html（importmap →
  `esm.sh/phaser@3.90.0`）、main.js（ws 封套 + welcome/relay/leave 分派）、
  `scenes/game.js`（本機即時移動 + 10Hz relay 廣播 + 遠端玩家 0.18 插值 +
  leave 移除）、style.css。遊戲邏輯 100% 在前端 JS。
- `lake exe phaserdemo [port] [nobrowser]`。
- 驗證：頁面/main.js/scene/css 200、無此檔 404；Python raw WS E2E：
  welcome(host/player 正確)、join/roster 廣播、relay 廣播與單播
  （from/payload 無誤）、斷線 → leave。**Mac 手動**：兩分頁互見與插值平滑度。

### V5 交付註記（2026-12-14）✅

- `web/examples/game/three-demo/public/`：index.html（importmap →
  `esm.sh/three@0.171.0`）、main.js（ws 封套分派）、`world.js`
  （場景/燈光/網格地板、本機立方體即時移動、10Hz relay 廣播、
  遠端立方體位置+朝向 client-side 插值、leave 移除）、style.css。
- `lake exe threedemo [port] [nobrowser]`。
- 驗證：頁面/main.js/world.js 200；Python raw WS E2E：welcome、relay
  （from/payload 無誤）。**Mac 手動**：3D 畫面與插值。

### V6 交付註記（2026-12-14）✅

- `Game.Relay` 記分板：上行 `{"t":"score","name","score"}` → 同名取最高、
  降序存前 50、廣播前 10（下行 `{"t":"scores","top":[..]}`）。
  誠實標記：分數由客戶端自報（demo 用途；防偽需模式 A 的房主簽章或伺服器驗證）。
- `web/examples/game/phaser-snake-demo/public/`：Phaser 多人貪食蛇——
  房主（首位加入者）在瀏覽器跑模擬（8Hz tick、輸入/回頭/碰撞/吃食/重生）、
  廣播快照；其他玩家 `relay{to:host}` 送輸入、渲染快照；
  聊天（relay，名字客戶端自報）+ 排行榜（伺服器 scores 廣播）UI。
  房主離開 → 伺服器 host 轉移 → 新房主重新開局。
- `lake exe snakeonline [port] [nobrowser]`。
- 驗證：`GameCheck.lean` 49/49（記分板 3 項）；Python raw WS E2E
  （快照 relay / 輸入到房主 / scores / chat / 房主遷移）。
  **Mac 手動**：雙分對戰、房主關頁後另一分頁接手。
- 教訓：測試用 raw WS 客戶端必須支援 126/127 擴充長度幀
  （快照 payload > 125B；v1/v3 的煙霧測試剛好都沒超過）。

### V7 交付註記（2026-12-14）✅（設定檔）

- `web/examples/game/phaser-demo/{package.json,vite.config.js}`：
  `npm run dev`（HMR + `/ws` 代理到 leanai 後端）、`npm run build`
  （產物 `dist/`，把 `Game.Page.serveRelay` 的 dir 指過去即可上線）。
  `npm install` 需網路，未在此環境執行——跑通與 three.js 效能基準列為後續。

## 決策點

- **D1 模組歸屬**：Relay 放 `Game.Relay`（獨立於舊 `Game.Net`），Net 檔案整個刪除。
  傾向：是——命名誠實（relay 不是 net）。
- **D2 預設模式**：phaser/three demo 都用模式 B（無裁判、最少後端）；
  模式 A 在 V6 的貪食蛇示範。傾向：是。
- **D3 退役方式**：v1 權威碼（Net/Gomoku/Pong/兩 exe）直接自工作樹移除、
  git 歷史保留；README 標記「單人 Snake 仍走 Game.Loop」。傾向：是。
- **D4 CDN 來源**：✅ 已改為**本地 vendor**（2026-12-14 修「畫面出不來」時執行）：
  `phaser@3.90.0/dist/phaser.esm.js`（自包含，7.8MB）與
  `three@0.171.0/build/{three.module.js,three.core.js}` 由 jsdelivr 下載放入
  `public/vendor/`，importmap 指向本地——離線可玩、無 CDN 延遲。
  另：三個 demo 的 `main.js` 加 `window.onerror` → 狀態列顯示 JS 錯誤。

## 驗證原則（沿襲）

- 後端一切可自動驗：`lake env lean --run web/tests/GameCheck.lean`。
- 前端體感（畫面/延遲/插值）**誠實標記為 Mac 手動驗收**；
  可自動化的只有：頁面 200、js/css 200、WS 握手與封套往返
  （Python raw WebSocket 客戶端腳本，比照 v1 煙霧測試）。
- 每版 commit、更新本文件打勾與 `web/README`。
