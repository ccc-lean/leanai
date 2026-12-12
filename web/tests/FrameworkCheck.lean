import Web.Framework

open Web Lean

/-- 測試小框架：收集 (名稱, 是否通過)。 -/
structure Tally where
  total : Nat := 0
  failed : Nat := 0

def check (t : Tally) (name : String) (cond : Bool) : IO Tally := do
  if cond then
    IO.println s!"PASS {name}"
    return { t with total := t.total + 1 }
  else
    IO.println s!"FAIL {name}"
    return { t with total := t.total + 1, failed := t.failed + 1 }

def req (method path : String) (query : String := "")
    (headers : Array (String × String) := #[]) (body : String := "") : Request :=
  { method := method, path := path, query := query, version := "HTTP/1.1",
    headers := headers, body := body.toUTF8 }

def bodyStr (r : Response) : String := (String.fromUTF8? r.body).getD ""

def contains (hay needle : String) : Bool :=
  (hay.splitOn needle).length > 1

structure Item where
  name : String
  qty : Nat
  deriving ToJson, FromJson

def main : IO UInt32 := do
  let mut t : Tally := {}
  let sessions ← ServerSessions.new
  let fw : Framework :=
    (Framework.new "test" "1.0.0")
    |>.use recover
    |>.get "/users/{id:int}" (fun c => do
        let id ← c.requireParam Int "id"
        return Response.jsonOf (Json.mkObj [("id", toJson id)]))
      { summary := some "get user", tags := #["users"],
        query := #[queryParam Bool "verbose"],
        responseSchema := some (Json.mkObj [("type", toJson "object")]) }
    |>.get "/hello/:name" (fun c =>
        pure (Response.text s!"hello {(c.param? "name").getD "?"}"))
    |>.get "/files/{rest:path}" (fun c =>
        pure (Response.text ((c.param? "rest").getD "")))
    |>.post "/items" (fun c => do
        let item ← c.body Item
        return Response.created item)
      { summary := some "create item",
        bodySchema := some (Json.mkObj [("type", toJson "object")]) }
    |>.get "/search" (fun c => do
        let q ← c.requireQuery String "q"
        let limit ← c.queryOr Nat "limit" 10
        let ratio ← c.queryOpt Float "ratio"
        return Response.jsonOf (Json.mkObj [
          ("q", toJson q), ("limit", toJson limit),
          ("ratio", toJson ratio)]))
    |>.group "/api" (fun g => g
        |>.use (bearerAuth (fun tok => pure (tok == "sekret")))
        |>.get "/me" (fun _ => pure (Response.jsonOf
            (Json.mkObj [("user", toJson "alice")]))))
    |>.get "/counter" (fun c => do
        let (id, data) ← sessions.load c.req
        let n := ((data.find? (·.1 == "n")).bind fun p =>
          (p.2.getNat?).toOption).getD 0
        sessions.put id [("n", toJson (n + 1))]
        return (Response.jsonOf (Json.mkObj [("count", toJson (n + 1))]))
          |>.withServerSession sessions id)
    |>.get "/boom" (fun _ => throw (IO.userError "boom"))
    |>.mountDocs

  -- 路由與型別化 path 參數
  let r ← fw.dispatch (req "GET" "/users/42")
  t ← check t "typed path param 200" (r.status == 200 && contains (bodyStr r) "\"id\":42")
  let r ← fw.dispatch (req "GET" "/users/abc")
  t ← check t "typed path param invalid 422" (r.status == 422)
  let r ← fw.dispatch (req "GET" "/hello/world")
  t ← check t "legacy :param" (r.status == 200 && bodyStr r == "hello world")
  let r ← fw.dispatch (req "GET" "/files/a/b/c.txt")
  t ← check t "wildcard {rest:path}" (bodyStr r == "a/b/c.txt")
  let r ← fw.dispatch (req "GET" "/nope")
  t ← check t "404" (r.status == 404)
  let r ← fw.dispatch (req "POST" "/users/1")
  t ← check t "405" (r.status == 405)

  -- JSON body 型別化
  let r ← fw.dispatch (req "POST" "/items" ""
    #[("content-type", "application/json")] "{\"name\":\"pen\",\"qty\":3}")
  t ← check t "json body 201" (r.status == 201 && contains (bodyStr r) "\"pen\"")
  let r ← fw.dispatch (req "POST" "/items" ""
    #[("content-type", "application/json")] "{\"name\":1}")
  t ← check t "json body invalid 422" (r.status == 422)

  -- query 型別化
  let r ← fw.dispatch (req "GET" "/search" "q=lean&limit=5&ratio=1.5")
  t ← check t "query typed" (r.status == 200 && contains (bodyStr r) "\"limit\":5"
    && contains (bodyStr r) "1.5")
  let r ← fw.dispatch (req "GET" "/search" "limit=5")
  t ← check t "query missing 422" (r.status == 422)
  let r ← fw.dispatch (req "GET" "/search" "q=x&limit=abc")
  t ← check t "query invalid 422" (r.status == 422)

  -- 認證中介層（群組）
  let r ← fw.dispatch (req "GET" "/api/me")
  t ← check t "bearer missing 401" (r.status == 401)
  let r ← fw.dispatch (req "GET" "/api/me" "" #[("authorization", "Bearer sekret")])
  t ← check t "bearer ok" (r.status == 200 && contains (bodyStr r) "alice")
  let r ← fw.dispatch (req "GET" "/api/me" "" #[("authorization", "Bearer wrong")])
  t ← check t "bearer wrong 401" (r.status == 401)

  -- 例外 → 500 JSON
  let r ← fw.dispatch (req "GET" "/boom")
  t ← check t "exception 500 json" (r.status == 500 && contains (bodyStr r) "internal_error")

  -- server-side session 往返
  let r1 ← fw.dispatch (req "GET" "/counter")
  let cookie := (r1.header? "set-cookie").getD ""
  t ← check t "session set-cookie" (contains cookie "leanai_session=")
  let sid := ((cookie.splitOn ";").headD "").splitOn "=" |>.getD 1 ""
  let r2 ← fw.dispatch (req "GET" "/counter" ""
    #[("cookie", s!"leanai_session={sid}")])
  t ← check t "session counter persists"
    (contains (bodyStr r1) "\"count\":1" && contains (bodyStr r2) "\"count\":2")

  -- 簽章 session 往返
  let cfg : SessionConfig := { secret := "test-secret-test-secret-123456".toUTF8 }
  let resp ← (Response.text "ok").withSession cfg [("user", toJson "bob")]
  let cookie := (resp.header? "set-cookie").getD ""
  let value := ((cookie.splitOn ";").headD "").splitOn "=" |>.getD 1 ""
  let loaded ← Session.load cfg (req "GET" "/" "" #[("cookie", s!"leanweb_session={value}")])
  t ← check t "signed session round-trip"
    (match loaded with
     | some j => (j.getObjValAs? String "user").toOption == some "bob"
     | none => false)
  let tampered ← Session.load cfg
    (req "GET" "/" "" #[("cookie", s!"leanweb_session={value}x")])
  t ← check t "signed session tamper rejected" tampered.isNone

  -- 模板
  let ctx := Json.mkObj [
    ("name", toJson "<b>Alice</b>"),
    ("items", toJson #[Json.mkObj [("title", toJson "one")],
                       Json.mkObj [("title", toJson "two")]]),
    ("admin", toJson true)]
  t ← check t "template escape"
    ((Template.render "hi {{name}}" ctx).toOption == some "hi &lt;b&gt;Alice&lt;/b&gt;")
  t ← check t "template raw"
    ((Template.render "hi {{{name}}}" ctx).toOption == some "hi <b>Alice</b>")
  t ← check t "template each"
    ((Template.render "{{#each items}}{{@index}}:{{title}};{{/each}}" ctx).toOption == some "0:one;1:two;")
  t ← check t "template if"
    ((Template.render "{{#if admin}}yes{{else}}no{{/if}}" ctx).toOption == some "yes")
  t ← check t "template if else"
    ((Template.render "{{#if missing}}yes{{else}}no{{/if}}" ctx).toOption == some "no")
  t ← check t "template nested each/if"
    ((Template.render "{{#each items}}{{#if title}}[{{title}}]{{/if}}{{/each}}" ctx).toOption == some "[one][two]")
  t ← check t "template unclosed error"
    (match Template.render "{{#each items}}x" ctx with | .error _ => true | .ok _ => false)

  -- OpenAPI 自動產生
  let r ← fw.dispatch (req "GET" "/openapi.json")
  let spec := bodyStr r
  t ← check t "openapi served" (r.status == 200 && contains spec "\"openapi\":\"3.0.3\"")
  t ← check t "openapi typed path param"
    (contains spec "\"/users/{id}\"" && contains spec "\"type\":\"integer\"")
  t ← check t "openapi summary+query"
    (contains spec "get user" && contains spec "\"verbose\"")
  t ← check t "openapi requestBody" (contains spec "requestBody")
  let r ← fw.dispatch (req "GET" "/docs")
  t ← check t "docs page" (r.status == 200 && contains (bodyStr r) "swagger-ui")

  -- CORS（既有 App 能力經門面）
  let fw2 := (Framework.new).cors #["*"]
    |>.get "/x" (fun _ => pure (Response.text "x"))
  let r ← fw2.dispatch (req "OPTIONS" "/x" ""
    #[("origin", "http://a.example"),
      ("access-control-request-method", "GET")])
  t ← check t "cors preflight" (r.status == 204)

  IO.println s!"{t.total - t.failed}/{t.total} PASS"
  return if t.failed == 0 then 0 else 1
