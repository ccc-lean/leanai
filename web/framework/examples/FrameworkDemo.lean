import Web.Framework

/-! Web 框架層 demo（roadmap8 #8）：小型 CRUD + HTML 模板頁 + session 計數
    + Bearer 認證 + 自動 OpenAPI 文件。

    執行：`lake exe frameworkdemo [port=8080]`
    - `GET  /`            HTML 頁面（模板渲染項目列表）
    - `GET  /items`       JSON 列表
    - `POST /items`       新增（JSON body，201）
    - `GET  /items/{id}`  單筆（型別化路徑參數）
    - `DELETE /items/{id}` 刪除（需 `Authorization: Bearer demo-token`）
    - `GET  /counter`     server-side session 計數
    - `GET  /docs`        Swagger UI；`GET /openapi.json` 規格 -/

open Web Lean

structure Item where
  id : Nat
  name : String
  qty : Nat
  deriving ToJson, FromJson

structure NewItem where
  name : String
  qty : Nat
  deriving FromJson

def pageTemplate : String :=
  "<!doctype html><html><head><meta charset=\"utf-8\"><title>{{title}}</title></head>" ++
  "<body><h1>{{title}}</h1>" ++
  "{{#if items}}<ul>{{#each items}}<li>#{{id}} {{name}} × {{qty}}</li>{{/each}}</ul>" ++
  "{{else}}<p>尚無項目，用 POST /items 新增。</p>{{/if}}" ++
  "<p><a href=\"/docs\">API 文件</a></p></body></html>"

def main (args : List String) : IO Unit := do
  let port := ((args.headD "8080").toNat?.getD 8080).toUInt16
  let items ← IO.mkRef (#[({ id := 1, name := "apple", qty := 3 } : Item),
                          ({ id := 2, name := "banana", qty := 5 } : Item)])
  let nextId ← IO.mkRef 3
  let sessions ← ServerSessions.new
  let app : Framework :=
    (Framework.new "leanai framework demo" "1.0.0"
      (some "roadmap8 #8：FastAPI 式框架層 demo"))
    |>.use accessLog
    |>.get "/" (fun _ => do
        let xs ← items.get
        Response.templateVars pageTemplate
          [("title", toJson "項目列表"), ("items", toJson xs)])
    |>.get "/items" (fun _ => do
        return Response.jsonOf (← items.get))
      { summary := some "項目列表", tags := #["items"] }
    |>.post "/items" (fun c => do
        let ni ← c.body NewItem
        if ni.name.isEmpty then
          throwHttpError 422 "invalid_input" "name is required"
        let id ← nextId.modifyGet fun n => (n, n + 1)
        let item : Item := { id := id, name := ni.name, qty := ni.qty }
        items.modify (·.push item)
        return Response.created item)
      { summary := some "新增項目", tags := #["items"],
        bodySchema := some (Json.mkObj [("type", toJson "object"),
          ("required", toJson #["name", "qty"]),
          ("properties", Json.mkObj [
            ("name", JsonSchema.schema (α := String)),
            ("qty", JsonSchema.schema (α := Nat))])]),
        responseStatus := 201, responseDescription := "已建立" }
    |>.get "/items/{id:nat}" (fun c => do
        let id ← c.requireParam Nat "id"
        match (← items.get).find? (·.id == id) with
        | some item => return Response.jsonOf item
        | none => throwHttpError 404 "not_found" s!"item {id} not found")
      { summary := some "取得單一項目", tags := #["items"] }
    |>.group "/admin" (fun g => g
        |>.use (bearerAuth (fun tok => pure (tok == "demo-token")))
        |>.delete "/items/{id:nat}" (fun c => do
            let id ← c.requireParam Nat "id"
            items.modify (·.filter (·.id != id))
            return Response.noContent)
          { summary := some "刪除項目（需 Bearer token）", tags := #["items"],
            responseStatus := 204, responseDescription := "已刪除" })
    |>.get "/counter" (fun c => do
        let (sid, data) ← sessions.load c.req
        let n := ((data.find? (·.1 == "n")).bind fun p =>
          (p.2.getNat?).toOption).getD 0
        sessions.put sid [("n", toJson (n + 1))]
        return (Response.jsonOf (Json.mkObj [("count", toJson (n + 1))]))
          |>.withServerSession sessions sid)
      { summary := some "session 計數", tags := #["demo"] }
    |>.mountDocs
  IO.println s!"leanai framework demo: http://127.0.0.1:{port}/  (docs: /docs, Ctrl-C 結束)"
  app.run port
