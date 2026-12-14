import Web.App
import Web.Params
import Web.Session
import Web.OpenApi
import Web.Static
import Web.Observability
import Crypto.Base64
import Lean.Data.Json

/-! # Web.Framework：FastAPI 式的框架門面（roadmap8 #8）

既有的 `Web.App` 已有路由（`:參數`／`*萬用`）、群組、中介層、CORS、
型別化參數（`Web.Params`）、簽章 session（`Web.Session`）、OpenAPI 產生器
（`Web.OpenApi`）。本模組在它們之上提供「寫一個 app」的門面：

- 路由註冊同時收集文件：`{id:int}` 型別化路徑段自動驗證（422）並進
  OpenAPI；`mountDocs` 一行掛上 `/openapi.json` 與 `/docs`（Swagger UI）。
- HTML 模板（`{{var}}` 跳脫、`{{{var}}}` 原始、`{{#each}}`、`{{#if}}`）。
- 認證中介層（Bearer／Basic／API key）、access log、recover。
- session 易用層：簽章 cookie（既有）與 server-side store 兩種。
- `dispatch`：不開 socket 直接分派請求（測試用）。

```lean
import Web.Framework
open Web

def app : Framework :=
  (Framework.new "todo" "1.0.0")
  |>.get "/items/{id:int}" (fun c => do
      let id ← c.requireParam Nat "id"
      return Response.jsonOf (Lean.Json.mkObj [("id", Lean.toJson id)]))
    { summary := some "取得單一項目" }
  |>.mountDocs

def main : IO Unit := app.run 8080
```
-/

namespace Web
open Lean

/-- HTML 跳脫（`& < > " '`）。 -/
def escapeHtml (s : String) : String :=
  s.replace "&" "&amp;" |>.replace "<" "&lt;" |>.replace ">" "&gt;"
    |>.replace "\"" "&quot;" |>.replace "'" "&#39;"

/-! ## JSON schema（OpenAPI 用） -/

/-- 型別 → JSON Schema。FastAPI 式文件自動產生的基礎。 -/
class JsonSchema (α : Type) where
  schema : Json

export JsonSchema (schema)

namespace JsonSchema

instance : JsonSchema String where
  schema := Json.mkObj [("type", toJson "string")]
instance : JsonSchema Nat where
  schema := Json.mkObj [("type", toJson "integer"), ("minimum", toJson 0)]
instance : JsonSchema Int where
  schema := Json.mkObj [("type", toJson "integer")]
instance : JsonSchema Float where
  schema := Json.mkObj [("type", toJson "number")]
instance : JsonSchema Bool where
  schema := Json.mkObj [("type", toJson "boolean")]
instance : JsonSchema Json where
  schema := Json.mkObj []
instance [JsonSchema α] : JsonSchema (Array α) where
  schema := Json.mkObj [("type", toJson "array"), ("items", JsonSchema.schema (α := α))]
instance [JsonSchema α] : JsonSchema (List α) where
  schema := Json.mkObj [("type", toJson "array"), ("items", JsonSchema.schema (α := α))]
instance [JsonSchema α] : JsonSchema (Option α) where
  schema := Json.mkObj [("anyOf", toJson #[JsonSchema.schema (α := α),
    Json.mkObj [("type", toJson "null")]])]

end JsonSchema

/-- 型別化 query 參數的文件描述（給 `RouteSpec.query`）。 -/
def queryParam (α : Type) [JsonSchema α] (name : String)
    (required : Bool := false) (description : Option String := none) : Parameter :=
  { name := name, location := "query", required := required,
    schema := JsonSchema.schema (α := α), description := description }

/-! ## 模板

子集（刻意小而可預測）：
- `{{path}}`：HTML 跳脫後插入；`{{{path}}}`：原始插入。
- `{{#each path}} … {{/each}}`：path 為陣列時逐項渲染；內部 `{{this}}`、
  `{{this.field}}`、`{{field}}`（項目為物件時）、`{{@index}}` 可用。
- `{{#if path}} … {{else}} … {{/if}}`：false／null／0／""／[] 為假。
- `{{! 註解}}`。
- path 以 `.` 分段查 JSON 物件；查不到渲染為空字串（不報錯）。
- 不支援：巢狀路徑的 `../`、helper、partial、空白控制（`{{~`）。 -/

namespace Template

private inductive Tok where
  | txt (s : String)
  | varTok (path : String) (raw : Bool)
  | openEach (path : String)
  | openIf (path : String)
  | els
  | closeEach
  | closeIf
  deriving Inhabited

private partial def tokenize (s : String) : Except String (List Tok) := do
  match s.splitOn "{{" with
  | [] => return []
  | [only] => return if only.isEmpty then [] else [Tok.txt only]
  | head :: rest =>
    let joined := "{{".intercalate rest
    if joined.startsWith "{" then
      -- {{{path}}}
      match (joined.drop 1).toString.splitOn "}}}" with
      | path :: tail =>
        let rest' ← tokenize ("}}}".intercalate tail)
        return ((if head.isEmpty then [] else [Tok.txt head]) ++
          [Tok.varTok (trimStr path) true] ++ rest' : List Tok)
      | [] => throw "template: unclosed {{{"
    else
      match joined.splitOn "}}" with
      | tag :: tail =>
        let tag := trimStr tag
        let tok? : Option Tok :=
          if tag.startsWith "!" then none
          else if tag.startsWith "#each " then some (.openEach (trimStr (tag.drop 6).toString))
          else if tag.startsWith "#if " then some (.openIf (trimStr (tag.drop 4).toString))
          else if tag == "else" then some .els
          else if tag == "/each" then some .closeEach
          else if tag == "/if" then some .closeIf
          else some (.varTok tag false)
        let rest' ← tokenize ("}}".intercalate tail)
        return ((if head.isEmpty then [] else [Tok.txt head]) ++
          (match tok? with | some t => [t] | none => []) ++ rest' : List Tok)
      | [] => throw "template: unclosed {{"

private def lookupPath (ctx : Json) (vars : List (String × Json)) (path : String) :
    Option Json :=
  match path.splitOn "." with
  | [] => none
  | first :: rest =>
    let start : Option Json :=
      if first == "this" then some ctx
      else match vars.find? (·.1 == first) with
        | some (_, v) => some v
        | none => (ctx.getObjVal? first).toOption
    rest.foldl (fun acc k => acc.bind fun j => (j.getObjVal? k).toOption) start

private def display : Json → String
  | .str s => s
  | .num n => toString n
  | .bool b => toString b
  | .null => ""
  | j => Json.compress j

private def truthy : Option Json → Bool
  | none => false
  | some .null => false
  | some (.bool b) => b
  | some (.str s) => !s.isEmpty
  | some (.arr a) => !a.isEmpty
  | some (.num n) => n != 0
  | some _ => true

/-- 渲染 token 串直到遇到 else/close（回傳渲染結果與剩餘 token）。
    `stop` 決定哪些 token 會停下並被消耗。 -/
private partial def renderToks (ctx : Json) (vars : List (String × Json)) :
    List Tok → Except String (String × List Tok)
  | [] => return ("", [])
  | .txt s :: rest => do
      let (out, rest') ← renderToks ctx vars rest
      return (s ++ out, rest')
  | .varTok path raw :: rest => do
      let v := (lookupPath ctx vars path).map display |>.getD ""
      let (out, rest') ← renderToks ctx vars rest
      return ((if raw then v else escapeHtml v) ++ out, rest')
  | .openEach path :: rest => do
      -- 先收集 inner token（處理巢狀），再逐項渲染
      let (inner, rest') ← collectBlock rest 0
      let items : Array Json := match lookupPath ctx vars path with
        | some (.arr a) => a
        | _ => #[]
      let mut out := ""
      let mut i := 0
      for item in items do
        let (s, _) ← renderToks item (("@index", toJson i) :: vars) inner
        out := out ++ s
        i := i + 1
      let (tail, rest'') ← renderToks ctx vars rest'
      return (out ++ tail, rest'')
  | .openIf path :: rest => do
      let (thenToks, elseToks, rest') ← collectIf rest 0
      let (s, _) ← renderToks ctx vars
        (if truthy (lookupPath ctx vars path) then thenToks else elseToks)
      let (tail, rest'') ← renderToks ctx vars rest'
      return (s ++ tail, rest'')
  | .els :: _ => throw "template: unexpected {{else}}"
  | .closeEach :: _ => throw "template: unexpected {{/each}}"
  | .closeIf :: _ => throw "template: unexpected {{/if}}"
where
  /-- 收集到配對的 close 為止（depth 計巢狀同類區塊；each/if 混巢以總深度計）。 -/
  collectBlock : List Tok → Nat → Except String (List Tok × List Tok)
    | [], _ => throw "template: unclosed block"
    | .closeEach :: rest, 0 => return ([], rest)
    | .closeIf :: rest, 0 => return ([], rest)
    | (t@(.openEach _)) :: rest, d => do
        let (inner, rest') ← collectBlock rest (d + 1)
        return (t :: inner, rest')
    | (t@(.openIf _)) :: rest, d => do
        let (inner, rest') ← collectBlock rest (d + 1)
        return (t :: inner, rest')
    | (t@.closeEach) :: rest, d + 1 => do
        let (inner, rest') ← collectBlock rest d
        return (t :: inner, rest')
    | (t@.closeIf) :: rest, d + 1 => do
        let (inner, rest') ← collectBlock rest d
        return (t :: inner, rest')
    | t :: rest, d => do
        let (inner, rest') ← collectBlock rest d
        return (t :: inner, rest')
  collectIf : List Tok → Nat → Except String (List Tok × List Tok × List Tok)
    | [], _ => throw "template: unclosed {{#if}}"
    | .closeIf :: rest, 0 => return ([], [], rest)
    | .els :: rest, 0 => do
        let (elseToks, rest') ← collectBlock rest 0
        return ([], elseToks, rest')
    | (t@(.openEach _)) :: rest, d => do
        let (a, b, rest') ← collectIf rest (d + 1)
        return (t :: a, b, rest')
    | (t@(.openIf _)) :: rest, d => do
        let (a, b, rest') ← collectIf rest (d + 1)
        return (t :: a, b, rest')
    | (t@.closeEach) :: rest, d + 1 => do
        let (a, b, rest') ← collectIf rest d
        return (t :: a, b, rest')
    | (t@.closeIf) :: rest, d + 1 => do
        let (a, b, rest') ← collectIf rest d
        return (t :: a, b, rest')
    | t :: rest, d => do
        let (a, b, rest') ← collectIf rest d
        return (t :: a, b, rest')

/-- 以 JSON 物件為上下文渲染模板。 -/
def render (tmpl : String) (ctx : Json) : Except String String := do
  let toks ← tokenize tmpl
  let (out, _) ← renderToks ctx [] toks
  return out

/-- 以鍵值清單為上下文渲染模板。 -/
def renderVars (tmpl : String) (vars : List (String × Json)) : Except String String :=
  render tmpl (Json.mkObj vars)

end Template

/-- 模板回應；模板錯誤轉 500（統一錯誤格式）。 -/
def Response.template (tmpl : String) (ctx : Json) (status : Nat := 200) : IO Response :=
  match Template.render tmpl ctx with
  | .ok html => return Response.html html status
  | .error e => throwHttpError 500 "template_error" e

def Response.templateVars (tmpl : String) (vars : List (String × Json))
    (status : Nat := 200) : IO Response :=
  Response.template tmpl (Json.mkObj vars) status

/-- 201 Created + JSON。 -/
def Response.created [ToJson α] (a : α) : Response := Response.jsonOf a 201

/-- 204 No Content。 -/
def Response.noContent : Response := { status := 204 }

/-! ## Ctx 輔助（typed body/form/header） -/

namespace Ctx

/-- 型別化 JSON body（失敗 422）。 -/
def body (α : Type) [FromJson α] (c : Ctx) : IO α := c.req.requireBody α

/-- 型別化表單欄位（失敗 422）。 -/
def requireForm (α : Type) [FromParam α] (c : Ctx) (name : String) : IO α :=
  match c.req.formParam? name with
  | none => throwHttpError 422 "missing_form" s!"missing form field '{name}'"
  | some raw =>
    match fromParam (α := α) raw with
    | .ok a => return a
    | .error e => throwHttpError 422 "invalid_form" s!"invalid form field '{name}': {e}"

/-- 必填標頭（缺少 400）。 -/
def requireHeader (c : Ctx) (name : String) : IO String :=
  match c.req.header? name with
  | some v => return v
  | none => throwHttpError 400 "missing_header" s!"missing header '{name}'"

end Ctx

/-! ## 中介層：access log、recover、認證 -/

/-- Access log：`[web] GET /path -> 200 (3ms)` 寫到 stderr。 -/
def accessLog : Middleware := fun next ctx => do
  let t0 ← IO.monoMsNow
  let resp ← next ctx
  let t1 ← IO.monoMsNow
  IO.eprintln s!"[web] {ctx.req.method} {ctx.req.path} -> {resp.status} ({t1 - t0}ms)"
  return resp

/-- 把 handler 例外轉成統一格式錯誤（`throwHttpError` 保留狀態碼，其餘 500）。
    分派層已做同樣的事；此中介層供在群組內提早攔截或自訂外層行為時用。 -/
def recover : Middleware := fun next ctx => do
  try
    next ctx
  catch e =>
    match parseHttpError e.toString with
    | some (status, code, message) =>
      return Response.error ctx.req.requestId status code message
    | none =>
      IO.eprintln s!"[web] handler error: {e}"
      return Response.error ctx.req.requestId 500 (errorCodeOf 500) "Internal Server Error"

private def unauthorized (ctx : Ctx) (scheme : String) : Response :=
  (Response.error ctx.req.requestId 401 "unauthorized" "authentication required")
    |>.withHeader "www-authenticate" scheme

/-- Bearer token 認證：`check` 驗證 token，失敗回 401。 -/
def bearerAuth (check : String → IO Bool) : Middleware := fun next ctx => do
  match ctx.req.header? "authorization" with
  | some v =>
    if v.startsWith "Bearer " then
      if ← check (trimStr (v.drop 7).toString) then next ctx
      else return unauthorized ctx "Bearer"
    else return unauthorized ctx "Bearer"
  | none => return unauthorized ctx "Bearer"

/-- API key 認證（自訂標頭，預設 `x-api-key`）。 -/
def apiKeyAuth (check : String → IO Bool) (headerName : String := "x-api-key") :
    Middleware := fun next ctx => do
  match ctx.req.header? headerName with
  | some v => if ← check v then next ctx else return unauthorized ctx "ApiKey"
  | none => return unauthorized ctx "ApiKey"

private def b64Decode (s : String) : Option String := do
  let bytes ← Crypto.base64UrlDecode (s.replace "+" "-" |>.replace "/" "_")
  String.fromUTF8? bytes

/-- HTTP Basic 認證：`check user password`，失敗回 401。 -/
def basicAuth (check : String → String → IO Bool) (realm : String := "leanai") :
    Middleware := fun next ctx => do
  let fail := unauthorized ctx s!"Basic realm=\"{realm}\""
  match ctx.req.header? "authorization" with
  | some v =>
    if !v.startsWith "Basic " then return fail
    match b64Decode (trimStr (v.drop 6).toString) with
    | some creds =>
      match creds.splitOn ":" with
      | user :: rest =>
        if ← check user (":".intercalate rest) then next ctx else return fail
      | [] => return fail
    | none => return fail
  | none => return fail

/-! ## Session 易用層

兩種：簽章 cookie（`Web.Session`，無狀態、資料在 cookie 內）與
server-side store（cookie 只帶隨機 id，資料在伺服器記憶體；重啟即失效）。 -/

/-- 讀取簽章 session（無效/過期回 none）。 -/
def Ctx.session? (cfg : SessionConfig) (c : Ctx) : IO (Option Json) :=
  Session.load cfg c.req

/-- 在回應寫入簽章 session cookie。 -/
def Response.withSession (cfg : SessionConfig) (data : List (String × Json))
    (resp : Response) : IO Response :=
  Session.save cfg data resp

/-- 清除簽章 session cookie。 -/
def Response.clearSession (cfg : SessionConfig) (resp : Response) : Response :=
  Session.clear cfg resp

/-- Server-side session store（記憶體）。 -/
structure ServerSessions where
  state : Std.Mutex (List (String × List (String × Json)))
  cookieName : String := "leanai_session"
  maxAgeSec : Nat := 86400
  path : String := "/"

namespace ServerSessions

def new (cookieName : String := "leanai_session") (maxAgeSec : Nat := 86400) :
    IO ServerSessions := do
  return { state := ← Std.Mutex.new [], cookieName := cookieName, maxAgeSec := maxAgeSec }

/-- 依 cookie 載入 session；沒有或 id 不存在時建立新的（隨機 id、空資料）。
    回傳 (id, 資料, 是否新建)。新建時呼叫端應以 `Response.withServerSession`
    把 cookie 寫回回應。 -/
def loadOrCreate (s : ServerSessions) (req : Request) :
    IO (String × List (String × Json) × Bool) := do
  let existing := req.cookie? s.cookieName
  s.state.atomically do
    let store ← get
    match existing.bind fun id => (store.find? (·.1 == id)).map fun p => (id, p.2) with
    | some (id, data) => return (id, data, false)
    | none =>
      let id ← newRequestId
      set ((id, []) :: store)
      return (id, [], true)

/-- 登記一筆 session（id 由呼叫端以 `newRequestId` 產生）。 -/
def put (s : ServerSessions) (id : String) (data : List (String × Json)) : IO Unit :=
  s.state.atomically do
    let store ← get
    set ((id, data) :: store.filter (·.1 != id))

def get? (s : ServerSessions) (id : String) : IO (Option (List (String × Json))) :=
  s.state.atomically do
    let store ← get
    return (store.find? (·.1 == id)).map (·.2)

def destroy (s : ServerSessions) (id : String) : IO Unit :=
  s.state.atomically do
    let store ← get
    set (store.filter (·.1 != id))

/-- 完整流程：載入或建立 session，回傳 (id, 資料)；回應請加
    `Response.withServerSession` 把 cookie 寫回（既有 id 重發無妨）。 -/
def load (s : ServerSessions) (req : Request) :
    IO (String × List (String × Json)) := do
  let (id, data, _) ← s.loadOrCreate req
  return (id, data)

end ServerSessions

/-- 在回應寫入 server-side session cookie（HttpOnly、SameSite=Lax）。 -/
def Response.withServerSession (s : ServerSessions) (id : String) (resp : Response) :
    Response :=
  resp.withHeader "set-cookie"
    s!"{s.cookieName}={id}; Path={s.path}; Max-Age={s.maxAgeSec}; HttpOnly; SameSite=Lax"

/-- 清除 server-side session cookie。 -/
def Response.clearServerSession (s : ServerSessions) (resp : Response) : Response :=
  resp.withHeader "set-cookie"
    s!"{s.cookieName}=; Path={s.path}; Max-Age=0; HttpOnly; SameSite=Lax"

/-! ## 路由文件與 Framework 門面 -/

/-- 一條路由的文件規格（註冊時提供，自動進 OpenAPI）。 -/
structure RouteSpec where
  summary : Option String := none
  tags : Array String := #[]
  /-- query 參數描述（用 `queryParam` 建）。 -/
  query : Array Parameter := #[]
  /-- request body 的 JSON Schema（有值時文件含 requestBody）。 -/
  bodySchema : Option Json := none
  bodyContentType : String := "application/json"
  responseSchema : Option Json := none
  responseStatus : Nat := 200
  responseDescription : String := "OK"

/-- 解析後的路徑段：正規化 pattern 與型別化參數 (name, typeName)。 -/
private structure ParsedPattern where
  pattern : String
  typed : List (String × String)
  params : List (String × String)  -- (name, typeName) 含未型別化（typeName = "string"）

/-- `{id}`／`{id:int}`／`{rest:path}` 與既有 `:id`／`*rest` 都接受，
    正規化為 App 的 `:id`／`*rest`。 -/
private def parseFrameworkPattern (pat : String) : ParsedPattern := Id.run do
  let mut segs : List String := []
  let mut typed : List (String × String) := []
  let mut params : List (String × String) := []
  for seg in parsePattern pat do
    if seg.startsWith "{" && seg.endsWith "}" then
      let inner := ((seg.drop 1).dropEnd 1).toString
      match inner.splitOn ":" with
      | [name] =>
        segs := segs ++ [":" ++ name]
        params := params ++ [(name, "string")]
      | [name, "path"] =>
        segs := segs ++ ["*" ++ name]
        params := params ++ [(name, "string")]
      | [name, ty] =>
        segs := segs ++ [":" ++ name]
        typed := typed ++ [(name, ty)]
        params := params ++ [(name, ty)]
      | _ =>
        segs := segs ++ [seg]
    else if seg.startsWith ":" then
      segs := segs ++ [seg]
      params := params ++ [((seg.drop 1).toString, "string")]
    else if seg.startsWith "*" then
      segs := segs ++ [seg]
      params := params ++ [((seg.drop 1).toString, "string")]
    else
      segs := segs ++ [seg]
  return { pattern := "/" ++ "/".intercalate segs, typed := typed, params := params }

private def schemaOfTypeName : String → Json
  | "int" => JsonSchema.schema (α := Int)
  | "nat" => JsonSchema.schema (α := Nat)
  | "float" | "number" => JsonSchema.schema (α := Float)
  | "bool" => JsonSchema.schema (α := Bool)
  | _ => JsonSchema.schema (α := String)

/-- 型別化路徑參數驗證：進 handler 前先驗，失敗 422（統一錯誤格式）。 -/
private def validateTyped (typed : List (String × String)) (h : Handler) : Handler :=
  fun ctx => do
    for (name, ty) in typed do
      let raw := (ctx.param? name).getD ""
      let ok : Bool := match ty with
        | "int" => raw.toInt?.isSome
        | "nat" => raw.toNat?.isSome
        | "float" | "number" => (fromParam (α := Float) raw).toOption.isSome
        | "bool" => (fromParam (α := Bool) raw).toOption.isSome
        | _ => true
      if !ok then
        throwHttpError 422 "invalid_param"
          s!"invalid path parameter '{name}': '{raw}' is not a valid {ty}"
    h ctx

/-- FastAPI 式應用門面：路由註冊同時收集 OpenAPI 文件。 -/
structure Framework where
  title : String := "leanai app"
  version : String := "0.1.0"
  description : Option String := none
  app : App := {}
  docs : Array RouteDoc := #[]

namespace Framework

def new (title : String := "leanai app") (version : String := "0.1.0")
    (description : Option String := none) : Framework :=
  { title := title, version := version, description := description }

def use (fw : Framework) (m : Middleware) : Framework :=
  { fw with app := fw.app.use m }

def cors (fw : Framework) (origins : Array String) : Framework :=
  { fw with app := fw.app.cors origins }

def static (fw : Framework) (base root : String) : Framework :=
  { fw with app := fw.app.static base root }

def ws (fw : Framework) (pat : String) (h : WSHandler) : Framework :=
  { fw with app := fw.app.ws pat h }

/-- 註冊路由（pattern 支援 `{id:int}` 等型別段）並收集文件。 -/
def route (fw : Framework) (method pat : String) (h : Handler)
    (spec : RouteSpec := {}) : Framework :=
  let parsed := parseFrameworkPattern pat
  let pathParams : Array Parameter := parsed.params.toArray.map fun (name, ty) =>
    { name := name, location := "path", required := true, schema := schemaOfTypeName ty }
  let doc : RouteDoc :=
    { method := method, pattern := parsed.pattern,
      op := { summary := spec.summary, tags := spec.tags,
              parameters := pathParams ++ spec.query,
              requestBody := spec.bodySchema.map fun s => (spec.bodyContentType, s),
              responses := #[(spec.responseStatus,
                { description := spec.responseDescription,
                  schema := spec.responseSchema })] } }
  { fw with
    app := fw.app.addRoute method parsed.pattern (validateTyped parsed.typed h),
    docs := fw.docs.push doc }

def get (fw : Framework) (pat : String) (h : Handler) (spec : RouteSpec := {}) :
    Framework := fw.route "GET" pat h spec
def post (fw : Framework) (pat : String) (h : Handler) (spec : RouteSpec := {}) :
    Framework := fw.route "POST" pat h spec
def put (fw : Framework) (pat : String) (h : Handler) (spec : RouteSpec := {}) :
    Framework := fw.route "PUT" pat h spec
def delete (fw : Framework) (pat : String) (h : Handler) (spec : RouteSpec := {}) :
    Framework := fw.route "DELETE" pat h spec
def patch (fw : Framework) (pat : String) (h : Handler) (spec : RouteSpec := {}) :
    Framework := fw.route "PATCH" pat h spec

/-- 路由群組：prefix + 群組中介層（`build` 內以 `use` 註冊者只套用到群組路由）。 -/
def group (fw : Framework) (pre : String) (build : Framework → Framework) : Framework :=
  let sub := build (Framework.new fw.title fw.version)
  let preNorm := (parseFrameworkPattern pre).pattern
  let docs := sub.docs.map fun d =>
    { d with pattern := (if preNorm == "/" then "" else preNorm) ++
        (if d.pattern == "/" then "" else d.pattern) }
  { fw with
    app := fw.app.group pre (fun _ => sub.app),
    docs := fw.docs ++ docs }

/-- 產生 OpenAPI 3.0 JSON（由註冊時收集的文件）。 -/
def openApi (fw : Framework) (servers : Array String := #[]) : Json :=
  openApiJson { title := fw.title, version := fw.version, description := fw.description }
    fw.app fw.docs servers

/-- 掛上 `/openapi.json` 與 `/docs`（Swagger UI）。文件路由本身不進 spec。 -/
def mountDocs (fw : Framework) (specPath : String := "/openapi.json")
    (docsPath : String := "/docs") : Framework :=
  let spec := fw.openApi
  { fw with app := fw.app
      |>.get specPath (fun _ => pure (Response.json spec))
      |>.get docsPath (fun _ => pure (OpenApi.ui specPath)) }

/-- 不開 socket 直接分派（測試／嵌入用）。 -/
def dispatch (fw : Framework) (req : Request) : IO Response :=
  dispatchHTTP fw.app req

/-- 啟動伺服器（預設綁 127.0.0.1）。 -/
def run (fw : Framework) (port : UInt16) (config : ServerConfig := {})
    (host : Std.Net.IPv4Addr := Std.Net.IPv4Addr.ofParts 127 0 0 1) : IO Unit :=
  fw.app.run port config host

end Framework

end Web
