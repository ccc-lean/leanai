# web: leanai 的 Web 框架（HTTP/1.1 + WebSocket）

[English](README.md) | [繁體中文](README.tw.md)

leanai 自家的網頁框架：HTTP/1.1 伺服器（路由、中介層、靜態檔案、session、CORS、限流、
串流/SSE）、WebSocket（RFC 6455）、HTTP 客戶端（含 HTTPS 與爬蟲），以及 Rust（rustls）
後端的 TLS。為 `world` 的瀏覽器動畫與 `agent` 的 LLM HTTPS 客戶端提供基礎。

## 模組

| 模組 | 內容 |
|---|---|
| `Web.App` | 路由（`:參數`、萬用字元、群組）、中介層、HTTP 分派、WebSocket 升級 |
| `Web.Web.Http` | HTTP/1.1 請求解析與回應序列化（chunked、keep-alive） |
| `Web.Web.Net` | TCP 封裝、accept 迴圈、逾時、連線上限、TLS 串流 |
| `Web.Web.WebSocket` | 握手、訊框讀寫、分片、控制訊框 |
| `Web.Web.Hub` | WebSocket 廣播中心 |
| `Web.Web.Json` | JSON 回應與請求解析 |
| `Web.Web.Static` | 靜態檔案、ETag/304、Range |
| `Web.Web.Session`／`Security` | 簽章 cookie session、CSRF、安全標頭、限流 |
| `Web.Web.Observability` | JSON 日誌、request id、Prometheus 指標 |
| `Web.Web.OpenApi` | OpenAPI spec 產生器與 Swagger UI |
| `Web.Client.*` | HTTP(S) 客戶端與爬蟲（`get`/`post`/`request`、重導向、逾時） |
| `Web.Tls.Ffi` | Rust rustls 後端的 FFI（見 `tls/`） |
| `Web.Params` | 型別化 path/query 參數 |
| `Game.*` (roadmap9 v2) | Web games: **game logic lives in the frontend** (Phaser 3 for 2D, three.js for 3D; CDN importmap, zero-build; Vite optional), backend is a WebSocket lobby only — `Game.Room`/`Game.Relay` (rooms, host, reconnect, broadcast/unicast, scoreboard), `Game.Page.serveRelay` one-line hosting. Demos: `lake exe phaserdemo` (2D broadcast), `lake exe threedemo` (3D), `lake exe snakeonline` (host-authoritative + chat + leaderboard), `lake exe snakedemo` (single-player JSON frames). See [`doc/md/roadmap9_game.md`](../doc/md/roadmap9_game.md) v2 |
| `Web.Framework` | FastAPI 式門面：`{id:int}` 型別路由 + 自動 OpenAPI/`/docs`、HTML 模板、auth 中介層、server-side session |

## 建置

```bash
# 函式庫（純 Lean，從儲存庫根目錄）
lake build Web

# TLS 後端（Rust；只有連結使用 HTTPS/執行檔時需要）
sh web/tls/build.sh
```

## 使用範例

```lean
import Web
open Web

def app : App :=
  App.empty
  |>.get "/hello/:name" (fun c => pure (Response.text s!"hello, {(c.param? "name").getD "?"}!"))
  |>.ws "/ws" (fun _ ws => echoLoop ws)

def main : IO Unit := app.run 8080
```

完整範例見 `examples/Demo.lean`（路由、串流、SSE、WebSocket 回顯）、
`examples/WebApp.lean`（留言板：REST + 表單 + WebSocket 廣播 + session/CSRF）與
`examples/FrameworkDemo.lean`（框架層 CRUD + 模板 + session + auth + 自動文件；
`lake exe frameworkdemo [port]`，需先 `sh web/tls/build.sh`）。

## 框架層（Web.Framework，roadmap8 #8）

FastAPI 式：路由註冊同時收集文件，型別化路徑段自動驗證（422）並進 OpenAPI。

```lean
import Web.Framework
open Web

def app : Framework :=
  (Framework.new "todo" "1.0.0")
  |>.use accessLog
  |>.get "/items/{id:nat}" (fun c => do
      let id ← c.requireParam Nat "id"
      return Response.jsonOf (Lean.Json.mkObj [("id", Lean.toJson id)]))
    { summary := some "取得單一項目", tags := #["items"] }
  |>.group "/admin" (fun g => g
      |>.use (bearerAuth (fun tok => pure (tok == "demo-token")))
      |>.delete "/items/{id:nat}" (fun _ => pure Response.noContent))
  |>.mountDocs   -- /openapi.json + /docs（Swagger UI）

def main : IO Unit := app.run 8080
```

- 路徑段：`{id}`、`{id:int|nat|float|bool}`（進 handler 前驗證）、`{rest:path}`
  萬用；既有 `:id`／`*rest` 亦可。群組 `group "/api" (fun g => …)` 帶 prefix
  與群組中介層。
- 型別化輸入：`c.requireParam`／`c.requireQuery`／`c.queryOr`／`c.body α`
  （JSON）／`c.requireForm`，失敗一律 422 統一錯誤格式。
- 模板：`Response.templateVars tmpl vars`，`{{var}}` 跳脫、`{{{var}}}` 原始、
  `{{#each items}}…{{@index}}…{{/each}}`、`{{#if}}…{{else}}…{{/if}}`。
- 中介層：`accessLog`、`recover`、`bearerAuth`／`basicAuth`／`apiKeyAuth`，
  以及既有 CORS（`Framework.cors`）、CSRF、安全標頭、限流、結構化日誌。
- Session 兩種：簽章 cookie（`Response.withSession`／`Ctx.session?`）與
  server-side store（`ServerSessions`，cookie 只帶隨機 id）。
- 測試：`Framework.dispatch` 不開 socket 直接分派；
  `web/tests/FrameworkCheck.lean`（32 項，`lake env lean --run`）。
- 第一個使用者：`util/notebook` 的 colab 模式路由已遷移到此門面。

## 被 leanai 其他套件使用

| 使用者 | 用途 |
|---|---|
| `world`（`World.WebAnim`） | FrozenLake／CartPole 的瀏覽器動畫（HTTP + WebSocket） |
| `agent`（`Agent.LLM`） | LLM 的 HTTPS chat completions 呼叫 |
| `util/notebook`（colab） | cell notebook 的 HTTP 路由（`Web.Framework`） |
