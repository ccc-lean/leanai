# web Game 套件藍圖：用 leanai 自家 Web 框架做網頁遊戲

接續 [`roadmap8_muse.md`](roadmap8_muse.md)（#8 Web 框架層已交付）。
本藍圖為 `./web/` 規劃一個 **Game 套件**：以 `Web`（HTTP/1.1 + WebSocket + Hub +
Framework + Session）為地基，加上遊戲迴圈、房間、輸入/渲染協定，讓「用 Lean 寫一個
可玩、可多人、規則可驗證的網頁遊戲」變成幾十行程式碼的事。

狀態：**提案，待使用者確認**（確認後依「建議執行順序」推進；每項完成後在本文件
標記 ✅ 與驗證證據，比照 roadmap7/8 作法）。

## 定位與動機

- **零件已齊，缺組裝層**：`Web.App`/`Web.Framework`（路由、中介層、靜態檔）、
  `Web.WebSocket`（RFC 6455）、`Web.Hub`（廣播）、`Web.Json`（訊息編解碼）、
  `Web.Session`（重連身份）都在，但每做一個遊戲都要重寫：WebSocket 升級、
  前端 canvas 頁、輸入事件 JSON 協定、tick 迴圈、房間管理。
  `ai/world/World/WebAnim.lean` 已經把這套「伺服器 JSON 幀 → 前端 canvas」
  做了一次（FrozenLake/CartPole 動畫），但寫死在 world 裡、單人單向。
  本套件把它**抽成通用層**，並補上多人、輸入、房間。
- **Python 對應**：類似 `pygame`（迴圈/輸入/渲染）× `websockets`（多人）×
  Phaser 的「伺服器權威」子集；leanai 的差異化在 Phase C——
  **規則引擎是純函式，可以定理化**（合法手、不變量、結束性、重放一致性）。
- **現有使用者先受益**：`ai/world` 的 WebAnim 可遷移到本套件（Phase C），
  `ai/game/gomoku` 這類既有遊戲邏輯可免費獲得網頁版（Phase C）。

## 規劃原則

- **伺服器權威（authoritative server）為預設**：所有狀態與合法性檢查在 Lean 端，
  前端只送輸入、收渲染幀。單人/多人同一條路，天然防作弊、天然可重放。
- **前端零建置**：沿用 `web/examples/webapp` 的做法——純 JS 檔由 `Web.Static`
  直接服務，不引入 npm/打包器；遊戲頁面用 `Web.Framework` 模板或自帶模板產生。
- **協定先設計、遊戲其次**：輸入/渲染/房間三個協定是套件主體；
  Snake、五子棋等只是範例與測試載體。
- **可驗證函式庫隨項目附帶**（roadmap7 #12 慣例）：核心規則至少一條
  `#print axioms` 乾淨的定理（如「非法輸入不改變狀態」）。
- **規模標記**：S（1–2 個工作階段）、M（3–6 個）、L（7 個以上或需先寫設計文件）。
- **誠實標記未驗證面**：瀏覽器端體驗（canvas、輸入延遲、音效）VM 驗不到，
  各項「驗證方式」明寫哪些是 `lake env lean --run` 可自動驗、哪些需使用者在
  Mac 瀏覽器手動確認。

## 落點與建置

```
web/
├── Game.lean            # 根模組（import Web + 各 Game 子模組）
├── Game/
│   ├── Core.lean        # 狀態、輸入、step、RNG、計分
│   ├── Canvas.lean      # 渲染協定（JSON 幀）+ 前端 game.js
│   ├── Input.lean       # 輸入事件協定（鍵盤/滑鼠/觸控/自訂按鈕）
│   ├── Loop.lean        # 伺服器固定步長 tick 迴圈、暫停/速度
│   ├── Room.lean        # 房間/大廳：加入、離開、旁觀、重連、ready
│   ├── Net.lean         # 訊息封套（seq/type/payload）、回合制 vs 即時分派
│   └── Bots.lean        # 伺服器端 AI 玩家（接 world 策略 / gomoku）
├── examples/game/       # Snake、2048、Pong、五子棋、多人 Pong
└── tests/GameCheck.lean # 協定/房間/tick 自動檢查（lake env lean --run）
```

- `lakefile.lean`：新增 `lean_lib Game where srcDir := "web"`（根模組 `Game.lean`），
  依賴既有 `Web` lib；`lean_exe` 依需要加 `snake`、`multipong` 等。
- 文件：`web/README.md`/`README.tw.md` 模組表加 Game 段落，根 README 一句話帶過。

## 決策點

- **D1 函式庫邊界**：(a) 塞進 `Web` lib 作為 `Web.Game.*` 子模組，還是
  (b) 獨立 `lean_lib Game`（命名空間 `Game`，import Web）。
  傾向 (b)：與 leanai「一套件一命名空間」慣例一致（Tensor/RStat/RPlot…），
  邊界清楚，且 `ai/world` 遷移時只 import `Game`。
- **D2 渲染協定**：JSON 形狀列表（rect/circle/text/grid/sprite + 顏色/座標）
  vs 全量重繪 vs diff patch。傾向：每幀全量 JSON 形狀列表（WebAnim 已驗證可行、
  前端實作最簡），行有餘力再加 sprite id 快取；不做 diff patch（複雜度不值）。
- **D3 tick 所有權**：伺服器固定步長 tick（20–60 Hz）推給所有房間，
  回合制遊戲不跑 tick 只等輸入。傾向：`Game.Loop` 供可選 tick，
  回合制走 `Game.Net` 的事件驅動路徑，兩者共用輸入協定。

## 總覽

| # | 項目 | 階段 | 規模 | 落點 | 一句話理由 |
|---|---|---|---|---|---|
| 1 | Game.Core（狀態/輸入/step/RNG）✅ | A 基礎 | S | `web/Game/Core.lean` | 一切遊戲的純函式核心 |
| 2 | Game.Canvas（渲染協定 + 前端）✅ | A 基礎 | M | `web/Game/Canvas.lean` | 從 WebAnim 抽出、通用化 |
| 3 | Game.Input + Game.Loop + Snake 範例 ✅ | A 基礎 | M | `Input/Loop.lean`、`examples/game/` | 單人可玩，套件第一次端到端 |
| 4 | Game.Room（房間/大廳/重連） | B 多人 | M | `web/Game/Room.lean` | 多人的最小完整抽象 |
| 5 | Game.Net（封套、回合/即時分派） | B 多人 | M | `web/Game/Net.lean` | 五子棋與多人 Pong 同框架 |
| 6 | 計分板 + 房內聊天 | B 多人 | S | `Room.lean`、util/db 選配 | 完整遊戲體驗的最後一塊 |
| 7 | 規則定理化（合法手/不變量/重放） | C 差異化 | M | `Core.lean`、`tests/` | Python 做不到的 Lean 主場 |
| 8 | Bots + world/WebAnim 遷移 | C 差異化 | M | `web/Game/Bots.lean`、`ai/world/` | 既有資產免費上瀏覽器 |
| 9 | 外觀強化（sprite/音效/主題） | C 選配 | S | `Canvas.lean`、`util/image` | 「能玩」到「想玩」 |

---

## Phase A：基礎（單人、端到端）

### 1. Game.Core — 規模 S ✅（2026-12-14）

- **交付**：`web/Game/Core.lean`——`Game` 型別類（`State`/`Input`/`initial`/
  `step`/`stepIdle`/`legal?`/`view`/`over`，均純函式）、splitMix64 seeded RNG
  （`next`/`below`/`belowMany`，對照 Python 參考值一致）、`Shape` 渲染原語、
  `play` 摺疊。定理：`Game.play_cons`（axioms: propext）、`Rng.below_lt`
  （axioms: propext, Quot.sound）。
- **驗證**：`lake build Game` 過；`web/tests/GameCheck.lean`
  （`lake env lean --run`）8/8：splitMix64 seed0/seed1 對照 Python、
  1000 次抽樣界內、RNG 純度、play 摺疊與 `play_cons`、同 seed 決定性。
  實作筆記：型別類投影 `Game.State`/`Game.Input` 吃 α 位置、`step`/`initial`
  的 self 為 instance-implicit；測試端需先用具體型別（`List (Option Bool)`）
  再賦予投影型別，instance 合成（BEq/OfNat on `Game.State Counter`）不會
  自動展開投影，以具名中間值繞過。

- **動機**：遊戲＝`state → input → state` 的純函式折疊；先把型別鑄好，
  後面所有協定/迴圈/定理都掛在這個介面上。
- **範圍**：
  - In：`Game` 型別類（`State`、`Input`、`step : State → Input → State`、
    `view : State → List Shape`（形狀委給 #2）、`over : State → Option 結果`）、
    seeded RNG（`Rng`：`splitMix64`，純函式，state 內攜帶）、計分/玩家 id 型別。
  - Out：IO（tick 迴圈歸 #3）、網路（歸 #5）、繪圖原語定義可先佔位。
- **設計草案**：`step` 一律 pure——RNG 以 state thread through，
  這是 #7 重放定理的前提。`Input` 用 `Lean.Json` 可逆編碼（`ToJson`/`FromJson`），
  讓前端事件與 Bots（#8）共用同一型別。
- **驗證方式**：`tests/GameCheck.lean`：seeded RNG 對照已知 splitMix64 數列、
  `step` 摺疊 N 次與逐一摺疊相同；一條 `#print axioms` 乾淨的
  「同一 seed 同一輸入序列 → 同一狀態」引理。
- **風險/依賴**：無；型類設計要一次到位（#7、#8 都依賴它）。

### 2. Game.Canvas — 規模 M ✅（2026-12-14）

- **交付**：`web/Game/Canvas.lean`——`Shape.encode`（緊湊陣列 JSON：
  `["rect",x,y,w,h,color]` 等）、`Frame`（w/h/stat/shapes/over?）與
  `Frame.send`、單面板頁面模板（`@@HEADING@@`/`@@W@@`/`@@H@@`）與
  內嵌 `clientJs`（canvas 繪製、鍵盤/滑鼠上行、斷線整頁重連、
  `over` 覆蓋層；零建置、由 `/game.js` 服務）。
- **驗證**：`GameCheck.lean` 的 Frame JSON 編碼檢查；
  瀏覽器畫面為 **Mac 手動驗證**（見 #3 的煙霧測試：頁面 200、
  `game.js` 200/2292B、WS 幀含 grid）。
- **實作筆記**：不 `open Web`——`Web.Frame`（WebSocket 訊框）與 `Game.Frame`
  撞名，Web 型別以限定名引用；structinst 欄位值含應用式且跨行時
  會撞 do-notation 版面（解析錯 `unexpected identifier; expected '}'`），
  一律單行或先 `let` 綁定。

### 3. Game.Input + Game.Loop + Snake — 規模 M ✅（2026-12-14）

- **交付**：
  - `web/Game/Input.lean`：`InputEvent`（key/click/cmd）JSON 協定
    （`encode`/`parse?`；`Json.getStr?`/`getNat?` 在 4.36 回 Except）。
  - `web/Game/Loop.lean`：`InputQueue`（Std.Mutex 有界佇列）、`LoopCtl`
    （暫停/重開/速度）、`recvEvents` 接收 fiber、`runSolo` 固定步長 tick
    迴圈（`legal?` 檢查 → `step`/`stepIdle` → 送幀；結束 1.5 秒自動重開）、
    `serveSolo`（頁面 + `/game.js` + `/ws` 一行組裝、自動開瀏覽器）。
  - `web/Game/Snake.lean`：第一個完整遊戲（規則引擎在 lib 內、可測試）：
    反向忽略、撞牆/撞自己死亡、吃食成長並從空格隨機重生、seeded RNG 可重放。
  - `web/examples/game/Snake.lean`（`lake exe snakedemo [port]`，需
    `sh web/tls/build.sh`）。
- **驗證**：`GameCheck.lean` 21/21（輸入協定解析/雜訊拒絕、Frame 編碼、
  Snake 反向/撞牆/吃食/移動/結束）；煙霧測試：HTTP 頁面與 `game.js` 200、
  WS 握手 101、以 Python raw WebSocket 客戶端收到渲染幀（5 個 shapes 含 grid）。
  **瀏覽器手動項**（方向鍵操控、暫停鈕、結束覆蓋層）待使用者 Mac 目視驗收。

- **動機**：`WebAnim.lean` 證明了「伺服器 JSON 幀 → 前端 canvas」可行，
  但模板/按鈕/繪圖 JS 是每執行檔字串拼接。抽成資料驅動的協定 + 一份共用 `game.js`。
- **範圍**：
  - In：`Shape`（rect/circle/line/text/grid/sprite，含顏色/層級/旋轉）、
    `Frame`（形狀列表 + 頂欄狀態列 + 按鈕定義）、`ToJson`；前端
    `web/examples/game/public/game.js`：canvas 繪製、rAF 重繪、
    鍵盤/滑鼠/觸控事件 → JSON 輸入上行、斷線自動重連（帶 session id）；
    `Game.Canvas.servePage`（Framework 路由註冊：頁面 + `/ws` + 靜態檔一行掛好）。
  - Out：diff patch（D2）、音效（#9）、WebGL、精靈動畫表（#9 再說）。
- **設計草案**：訊息方向——下行 `{"t":"frame", ...}`／`{"t":"over", ...}`，
  上行 `{"t":"input", "seq":n, ...}`；seq 讓伺服器可丟棄亂序（#5 沿用）。
  頁面模板沿用 WebAnim 的 `@@…@@` 替換風格但參數化為 `Frame` 欄位。
- **驗證方式**：Shape/Frame JSON 往返測試（`GameCheck.lean`）；
  `HtmlCheck.lean` 風格的模板渲染檢查；瀏覽器畫面與輸入為 **Mac 手動驗證**
  （使用者開 `lake exe snakedemo` 目視）。
- **風險/依賴**：canvas 座標/縮放在前端處理，協定一律用遊戲邏輯座標（格子制），
  避免兩端座標換算 bug 蔓延。

### 3. Game.Input + Game.Loop + Snake 範例 — 規模 M

- **動機**：套件第一次端到端：`lake exe snake` → 開瀏覽器 → 用方向鍵玩。
- **範圍**：
  - In：`Input` 型別與 `game.js` 的預設按鍵映射（方向鍵/WASD/空白/滑鼠點擊）、
    `Loop.tick`（`Std.Mutex` + 固定步長，`Signal.stopRequested` 优雅關停、
    暫停/速度訊息、客戶端延遲上限）；Snake 完整實作（`Game` instance +
    exe，含重開按鈕與分數）。
  - Out：多人（#4/#5）、Bots。
- **設計草案**：tick 迴圈在 IO 拉輸入佇列（`Std.Mutex` 下的 `Array Input`），
  每步 `step` 純套用後廣播 `Frame`；收不到輸入的步長走 `stepIdle`
  （預設＝原 state 過 RNG 一輪，或恆等，由 `Game` 類別聲明）。
- **驗證方式**：`GameCheck.lean`：輸入佇列併發壓入/排空、tick 計數與步長、
  Snake `step` 的碰撞/吃食/結束性質；**瀏覽器手動**：方向鍵操控、
  暫停鍵、關頁後重連分數保留（session）。
- **風險/依賴**：JS 端 rAF 與 WS 收幀的節流（伺服器 30 Hz，前端只畫最新幀）。

## Phase B：多人

### 4. Game.Room — 規模 M

- **動機**：多人遊戲的最小完整抽象：大廳、房間、座位、旁觀、斷線重連。
  `Web.Hub` 只會廣播，不懂得「誰在哪个房間、誰是玩家誰是觀眾」。
- **範圍**：
  - In：`Room`（id、狀態：waiting/playing/over、玩家座位表、旁觀名單、
    每房 Hub）、`Lobby`（`Std.Mutex` 下的房間表：建/列/加入/離開/踢除）、
    重連（`Web.ServerSessions` 綁 player id，斷線保留座位 N 秒）、
    房主制（開局/踢人）、房間人數上限與密碼房。
  - Out：配對演算法（elo/matchmaking——可後續加）、跨機器擴展（單程序即可）。
- **設計草案**：`Lobby` 是 `Std.Mutex (RoomTable)`；每房一個任務跑 #3 的 tick
  或 #5 的事件迴圈；離開房間一律 `Hub.leave` + 座位釋放，避免洩漏。
- **驗證方式**：`GameCheck.lean`：併發建/加入/離開 100 房無死鎖、重連後座位保留、
  滿房拒絕、房主離開轉移；兩個 `WSConn`（參照 `Demo.lean` 的測法）模擬雙人進出房。
- **風險/依賴**：WSConn 關閉時的清理路徑要與 `Web.App` 的 ws 生命週期對齊。

### 5. Game.Net — 規模 M

- **動機**：回合制（五子棋）與即時（多人 Pong）需要同一套上行/下行封套，
  才能共用 #2 前端與 #4 房間；權威伺服器的「非法輸入直接拒絕並回錯誤幀」也定在這。
- **範圍**：
  - In：`Envelope`（`{seq, kind, room, player, payload}`，JSON）、
    伺服器 ack/錯誤回幀、`Game.Net.turnLoop`（回合制：等當前玩家輸入、
    legality 檢查、切手、廣播）、`Game.Net.realtimeLoop`（即時：輸入進該房
    tick 佇列、seq 單調檢查）、時間戳（伺服器時鐘 + 客戶端插值提示）。
  - Out：客戶端預測/回滾（延遲補償的最小版＝插值提示，完整預測不做）、
    加密（既有 TLS 已覆蓋）。
- **設計草案**：`turnLoop` 與 `realtimeLoop` 都是「收 Envelope → 驗 →
  `step` → 廣播 Frame」的不同驅動方式；合法性檢查只有一份——
  `Game` 類別的 `legal? : State → PlayerId → Input → Bool`。
- **驗證方式**：`GameCheck.lean`：五子棋（用 `ai/game/gomoku/Gomoku.lean`
  的勝負判定移植成 `Game` instance）輪替/非法手拒絕/勝利收尾；
  多人 Pong 雙客戶端輸入交錯不炸；**瀏覽器手動**：兩個分頁對戰五子棋與 Pong。
- **風險/依賴**：#4 房間併發下「當前玩家」的競態（切手期間收到舊手）需以
  回合序號防護。

### 6. 計分板 + 房內聊天 — 規模 S

- **動機**：可玩的遊戲還要留得住成績、聊得了天。
- **範圍**：In：房內聊天（`Hub.broadcast` 一個 kind）、房間/全局排行榜
  （記憶體內，`Game over` 時寫入；`util/db` sqlite 持久化做選配 flag）。
  Out：帳號系統（沿用 `Framework` bearer auth 已足）、防刷（既有 `Security` 限流）。
- **驗證方式**：排行榜排序/併發寫入測試；聊天廣播測試；瀏覽器手動。

## Phase C：Lean 差異化與遷移

### 7. 規則定理化 — 規模 M

- **動機**：Python 遊戲伺服器的規則是「測過的程式」，leanai 的規則可以是
  「證過的程式」。#1 的 pure `step` + `legal?` 使這成為可能。
- **範圍**：In：定理——(a) 合法手才推進：`legal? → step` 後不變量保持
  （分數界、棋盤格值域、玩家序列）；(b) 回合制遊戲在有限手內 `over`
  （如五子棋 225 手上界）；(c) 重放：`foldl step` 對同一 `(seed, inputs)`
  的決定性引理 + 執行期重放檢查器（`GameCheck` 對照錄製檔）。
  Out：不必證明每個範例遊戲——Core + 五子棋規則證到 `#print axioms` 乾淨即可，
  其餘遊戲用測試。
- **驗證方式**：`lake build` 過即定理證畢；`#print axioms` 輸出貼進本文件；
  錄製一局 Snake 重放位元組相同。
- **風險/依賴**：證明成本取決於 #1 的介面設計；若卡關，退一步只做 (a) + 執行期檢查。

### 8. Bots + world/WebAnim 遷移 — 規模 M

- **動機**：既有資產免費上瀏覽器：`ai/world` 的 FrozenLake/CartPole 動畫改跑
  Game.Canvas（單向幀流是本套件的子集）；`ai/game/gomoku` 獲得網頁版對手。
- **範圍**：In：`Game.Bots`（把「策略函式 `State → Input`」包裝成房內虛擬玩家，
  `ai/world` 的隨機/greedy 策略、gomoku 啟發式皆可接）；
  `WebAnim.lean` 改為 Game.Canvas 的薄包裝（介面不變，frozenlake/cartpole exe 不動）。
  Out：PPO 線上推理對戰（權重載入路徑已存在，但列為後續）。
- **驗證方式**：`frozenlake`/`cartpole` exe 既有行為不回歸（瀏覽器手動 + 文字模式）；
  人機五子棋瀏覽器對戰。
- **風險/依賴**：WebAnim 遷移是純內部重構，务必保持兩個 exe 的 CLI 與畫面不變。

### 9. 外觀強化（選配） — 規模 S

- **範圍**：sprite（`util/image` 產生 sprite sheet、Shape 加 sprite id）、
  Web Audio 音效（前端 `game.js` 選配載入）、深/淺主題。
- **驗證方式**：瀏覽器手動。

## 建議執行順序與里程碑

1 → 2 → 3（**M1：單人 Snake 可玩 ✅ 2026-12-14**）→ 4 → 5（**M2：雙人五子棋 + 多人 Pong**）
→ 6（**M3：完整遊戲體驗**）→ 7 → 8（**M4：規則已證明 + world 上瀏覽器**）→ 9（選配）。

每個里程碑的交付物：可重現的 `lake build`/`GameCheck.lean` 輸出、
`web/README` 更新、本文件打勾；瀏覽器項目集中一次請使用者 Mac 目視驗收
（M1、M2、M3 各一次）。
