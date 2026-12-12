# 第 8 章：Web 與 HTML 解析（`web/`）

> **對應 Python 套件**：Flask／FastAPI（伺服器）＋ `requests`（客戶端）＋
> BeautifulSoup（HTML 解析）＋ 簡易爬蟲（Scrapy 的入門版）。
>
> **學完能做什麼**：用 Lean 開一個 HTTP 伺服器（路由、參數、JSON、WebSocket）、
> 用 Lean 抓網頁、爬站內連結，並用 CSS selector 從 HTML 裡抽出你要的資料
> （例如 Hacker News 首頁的 30 則標題）。

## 核心概念：三件事，一個套件

寫 Web 程式其實只有三個角色：

1. **伺服器**：有人連進來問「`/hello/world` 是什麼？」，你回答一段文字或 HTML。
   leanai 的 `Web.App` 就是做這件事的：你把「路徑 → 處理函數」一條條登記好，
   剩下的 TCP 連線、HTTP 解析、keep-alive 都由它處理。
2. **客戶端**：反過來，你去問別人的伺服器要網頁。`Web.Client.get` 就像
   Python 的 `requests.get`，支援 HTTPS、重導向、逾時。
3. **解析器**：抓回來的 HTML 是一大串字串，你真正想要的是裡面的標題、連結、
   價格。`Web.Html` 把 HTML 解析成一棵 DOM 樹，再讓你用 CSS selector
   （就是你在瀏覽器開發者工具裡看過的那種 `.titleline > a`）把節點挑出來，
   和 BeautifulSoup 的 `soup.select(...)` 是同一個想法。

這三塊都在 `web/` 目錄下，`import Web` 一次全進來。伺服器與客戶端是
HTTP/1.1 + WebSocket（RFC 6455）；HTTPS 需要 Rust（rustls）後端，
先執行一次 `sh web/tls/build.sh`（需要 cargo）。HTML 解析是純 Lean、
無相依，不需要任何後端。

## 8.1 伺服器：路由就是一張對照表

直覺：`App` 是一張「路徑 → 處理函數」的表，用管線 `|>` 一條條往上加。
路徑裡的 `:name` 是參數，處理函數用 `c.param? "name"` 把它拿出來；
`c.req` 是原始請求（query 字串、body、header 都在裡面）。

```lean
import Web
open Web

def app : App :=
  App.empty
  |>.get "/" (fun _ => pure (Response.html "<h1>hi</h1>"))
  |>.get "/hello/:name" (fun c =>
      pure (Response.text s!"hello, {(c.param? "name").getD "?"}!"))
  |>.get "/search" (fun c =>
      pure (Response.text s!"q={(c.req.queryParam? "q").getD ""}"))
  |>.post "/echo" (fun c =>
      pure (Response.bytes c.req.body "application/octet-stream"))

def main : IO Unit := app.run 8080
```

逐段看：

- `App.empty` 是空表；`.get 路徑 處理函數`、`.post ...` 各加一條路由，
  回傳新的 `App`（不可變，和 Python 的 decorator 註冊不同，這裡是函數式組裝）。
- 處理函數的型別是 `Ctx → IO Response`：拿到上下文 `c`，回傳一個 `Response`。
  `Response.text`／`Response.html`／`Response.bytes` 是三種最常用的回應，
  都可以再帶狀態碼，例如 `Response.text "not found" 404`。
- `c.param? "name"` 回傳 `Option String`——參數可能不存在，所以要用
  `.getD "?"` 給預設值。這是 Lean 和 Python 最大的手感差異：**可能失敗的
  查詢一律回 `Option`，逼你先想好失敗時怎麼辦**。
- `app.run 8080` 開始監聽。跑起來後瀏覽器開 `http://127.0.0.1:8080/hello/world`
  就會看到 `hello, world!`。

完整版範例在 `web/examples/Demo.lean`（串流、SSE、WebSocket 回顯、中介層）
與 `web/examples/WebApp.lean`（留言板：REST + 表單 + WebSocket 廣播 +
session/CSRF）。中介層（middleware）就是「包住處理函數的函數」，例如記錄
每個請求：

```lean
def logging : Middleware := fun next ctx => do
  let r ← next ctx
  IO.println s!"{ctx.req.method} {ctx.req.path} -> {r.status}"
  return r
-- 用法：App.empty |>.use logging |>.get ...
```

其他伺服器功能（都在 `Web` 模組裡，細節見 `web/README.tw.md`）：
路由群組 `App.group`、CORS `App.cors`、靜態檔案（`Web.Static`，含
ETag/304、Range）、簽章 cookie session 與 CSRF（`Web.Session`／
`Web.Security`）、JSON 回應（`Web.Json`）、OpenAPI 產生器（`Web.OpenApi`）、
WebSocket 廣播中心（`Web.Hub`）。

## 8.2 客戶端與爬蟲：把網頁抓回來

`Web.Client.getText` 是最短路徑：給 URL，回傳內文文字。
`Web.Client.get` 則回傳 `Reply`，可以看狀態碼與 header。

```lean
import Web

def fetchTitles : IO Unit := do
  let html ← Web.Client.getText "https://news.ycombinator.com/"
  let doc := Web.Html.parse html
  match doc.select ".titleline > a" with
  | .ok links => for a in links do IO.println a.textContent
  | .error e => IO.eprintln e
```

注意 `doc.select` 回傳 `Except String (Array Node)`：selector 語法寫錯時
回 `.error 訊息`，而不是丟例外。HTTPS 需要先建 TLS 後端
（`sh web/tls/build.sh`）；純 HTTP 不需要。

爬蟲 `Web.Client.crawl` 則是「從一個種子頁出發，沿站內連結一頁頁抓」，
預設只追同一個 host，並可設定頁數上限與每頁間隔（禮貌爬取）：

```lean
def crawlExample : IO Unit := do
  match Web.Url.parse "https://example.org/" with
  | .error e => IO.eprintln e
  | .ok seed =>
    let pages ← Web.Client.crawl seed 10 {} (delayMs := 200)
      (onPage := fun p => IO.println s!"{p.url} {p.status} links={p.links}")
    IO.println s!"共 {pages.size} 頁"
```

`crawl` 的簽名是 `crawl (seed : Url) (maxPages : Nat) (opts : Options)
(sameHost := true) (delayMs := 0) (onPage := ...)`，回傳每頁的
`PageInfo`（`url`、`status`、`bytes`、`links`）。`Options` 可以設定
`timeoutMs`（預設 10000）、`maxRedirects`（預設 5）、`userAgent` 與
額外 header。

## 8.3 HTML 解析：DOM 樹 + CSS selector

直覺：HTML 是一棵樹。`<ul><li>蘋果</li></ul>` 解析後，`ul` 節點有一個
`li` 子節點，`li` 底下掛著文字節點「蘋果」。`Web.Html.parse` 把字串變成
這棵樹（根節點標籤是 `#document`），**永不失敗**——真實世界的 HTML
到處是沒關閉的標籤，解析器是容錯的：void 元素（`br`、`img` 等）不用關、
`li`/`p`/`tr`/`td` 會自動關閉、註解與 doctype 直接跳過、
`&amp;` 這類 entity 會解碼。壞掉的 HTML 不會 crash。

```lean
import Web.Html
open Web.Html

def main : IO Unit := do
  let doc := parse "<ul><li class='item'>蘋果</li><li class='item'>香蕉 &amp; 梨</li></ul>"
  match doc.select "li.item" with
  | .ok items => for it in items do IO.println it.textContent
  | .error e => IO.eprintln e
```

預期輸出：

```
蘋果
香蕉 & 梨
```

`li.item` 的意思是「class 含 `item` 的 `li` 元素」。`textContent` 遞迴串接
節點底下所有文字（BeautifulSoup 的 `get_text()`），entity 已解碼。

支援的 selector 子集：`tag`、`.class`、`#id`、`tag.class`、`tag#id`、`*`、
後代（空白，如 `div a`）、子代（`>`，如 `.titleline > a`）、
`[attr]`、`[attr=value]`、逗號群組（聯集、文件順序、不重複）。
不支援 pseudo-class（`:first-child` 等）、兄弟 combinator（`+`/`~`）
與屬性運算子（`^=`、`$=` 等）——寫了會得到 `.error`，不會默默給錯答案。

節點本身也有一組查詢方法，不必經過 selector：`node.attr "href"`
（回 `Option String`）、`node.textContent`、`node.children`、
`node.findByTag "a"`、`node.findByClass "score"`、`node.findById "hnmain"`、
`node.selectFirst "..."`（只取第一個）。

## 8.4 完整範例：抽 Hacker News 標題

`web/examples/HtmlDemo.lean` 附了一份 HN 首頁快照 `web/examples/hn.html`，
離線就能跑。在 leanai 根目錄執行（需先 `lake build Web`）：

```bash
lake env lean --run web/examples/HtmlDemo.lean
```

核心只有三行——解析、選標題連結、選分數：

```lean
let doc := parse html
match doc.select ".titleline > a", doc.select ".score" with
| .ok links, .ok scores =>
  IO.println s!"titles: {links.size}"
  for a in links do
    IO.println s!"{trimWS a.textContent} | {a.attr "href" |>.getD ""}"
  ...
```

`.titleline > a` 是「class 為 `titleline` 的元素的**直接子元素** `a`」——
HN 的每則故事標題就是這樣包的。用 `>` 而不是空白很重要：空白（後代）
會連標題旁邊的站點連結一起抓進來。

實際輸出（節錄，快照內容）：

```
titles: 30
1. GPT-6.3 Astra | https://openai.com/index/introducing-gpt-6-3-astra/
2. Cosmopolitan v5.0 | https://github.com/jart/cosmopolitan/releases/tag/5.0.0
3. Portable Markdown – A PDF Alternative | https://portablemarkdown.com
...
30. Designing fault-tolerant industrial networks: Lessons learned the hard way | https://iiotjob.com/blog/designing-fault-tolerant-industrial-networks-lessons-only-senior-engineers-learn
scores: 30
1. 1105 points
2. 96 points
...
```

抽出的 30 則標題與 30 個分數，經與 BeautifulSoup 對同一份快照抽取的結果
逐行比對，完全一致。解析器的測試在 `web/tests/HtmlCheck.lean`。

## 常用 API 表

| 用途 | API | 說明 |
|---|---|---|
| 建伺服器 | `App.empty \|>.get "/p/:x" handler` | `.post/.put/.delete/.ws/.use/.group/.cors` 同理 |
| 啟動 | `app.run (port : UInt16)` | 可再帶 `ServerConfig` |
| 路徑參數 | `c.param? "name"` | `Option String` |
| Query／表單 | `c.req.queryParam? "q"`、`c.req.formParam? "f"` | `Option String` |
| 回應 | `Response.text/html/bytes/redirect` | 可帶狀態碼；`Response.streaming`、`Response.sse` 做串流 |
| 抓網頁 | `Web.Client.getText url`、`Web.Client.get url` | 後者回 `Reply`（`.status`、`.text`） |
| 送資料 | `Web.Client.post url body`、`Web.Client.request method url` | body 是 `ByteArray` |
| 爬蟲 | `Web.Client.crawl seed maxPages opts` | 預設同 host；`delayMs`、`onPage` 可選 |
| 解析 HTML | `Web.Html.parse html` | 永不失敗，回 DOM 根節點 |
| CSS 查詢 | `doc.select ".a > b"`、`doc.selectFirst "#id"` | 回 `Except String ...` |
| 節點查詢 | `node.textContent`、`node.attr "href"`、`node.findByTag/Class/Id` | `attr` 回 `Option String` |

## 練習

1. **改路由**：在 8.1 的 `app` 加一條 `GET /add/:a/:b`，回傳兩數之和。
   提示：`((c.param? "a").bind String.toNat?).getD 0` 把參數轉成 `Nat`
   （`Demo.lean` 的 `/page/:n` 就是這樣寫的）。
2. **抽連結**：用 `hn.html` 快照，印出所有 `a` 元素的 `href` 中
   以 `https://` 開頭的那些。提示：`doc.findByTag "a"`，再用
   `filterMap (·.attr "href")` 與 `String.startsWith`。
3. **selector 偵錯**：試著 `doc.select "li..item"` 與 `doc.select "a:hover"`，
   看看 `.error` 訊息長什麼樣。提示：pseudo-class 不在支援子集內。

## 下一步

- 上一章：[07-models.md](07-models.md)
- 下一章：[09-db.md](09-db.md)——抓回來的資料存進 SQLite
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
