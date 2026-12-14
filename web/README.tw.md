# web：leanai 的 Web 框架（HTTP/1.1 + WebSocket）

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
| `Web.Client.*` | HTTP(S) 客戶端與爬蟲（`get`／`post`／`request`、重導向、逾時） |
| `Web.Tls.Ffi` | Rust rustls 後端的 FFI（見 `tls/`） |
| `Web.Params` | 型別化 path/query 參數 |
| `Game.*`（roadmap9 v2） | 網頁遊戲：**遊戲邏輯在前端**（Phaser 3＝2D、three.js＝3D，CDN importmap 零建置，Vite 選配），後端只做 WebSocket 大廳——`Game.Room`/`Game.Relay`（房間/房主/重連/廣播/單播/記分板）、`Game.Page.serveRelay` 一行起站。範例：`lake exe phaserdemo`（2D 走位）、`lake exe tetrisdemo`（2D 俄羅斯方塊+排行榜）、`lake exe threedemo`（3D 場景）、`lake exe rubixdemo`（3D 魔術方塊，共享轉動）、`lake exe snakeonline`（房主權威+聊天+排行榜）、`lake exe snakedemo`（單人）。詳見 [`doc/md/roadmap9_game.md`](../doc/md/roadmap9_game.md) v2 |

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

完整範例見 `examples/Demo.lean`（路由、串流、SSE、WebSocket 回顯）與
`examples/WebApp.lean`（留言板：REST + 表單 + WebSocket 廣播 + session/CSRF）。

## 被 leanai 其他套件使用

| 使用者 | 用途 |
|---|---|
| `world`（`World.WebAnim`） | FrozenLake／CartPole 的瀏覽器動畫（HTTP + WebSocket） |
| `agent`（`Agent.LLM`） | LLM 的 HTTPS chat completions 呼叫 |
