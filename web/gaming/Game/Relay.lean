import Game.Core
import Game.Room
import Web
import Std.Sync

/-! # Game.Relay：遊戲大廳／轉發伺服器（roadmap9 v2 #V3）

後端是 **lobby/relay server，不是遊戲主機**：遊戲邏輯在前端（Phaser 3／
three.js），伺服器只維護房間成員、房主、訊息路由——`payload` 不解讀、不驗證。

下行封套：
- `{"t":"welcome","room","player","players":[..],"host":pid}`
- `{"t":"join","player","name"}`／`{"t":"leave","player"}`（廣播）
- `{"t":"host","player"}`（房主轉移，廣播）
- `{"t":"relay","from",payload}`（遊戲訊息：廣播或單播）

上行封套：
- `{"t":"join","room","name","player"?}`（`player` 有值＝重連：座位還在就重綁；
  已移除但 id 空閒則重用該 id——客戶端應自存 PlayerId，如 localStorage）
- `{"t":"leave"}`、`{"t":"kick","target"}`（僅房主）
- `{"t":"relay","to"?,payload}`（`to` 省略＝廣播全房；`to`=PlayerId 單播）

防護：payload 經 `Json.compress` 後長度 ≤ `maxPayload`（預設 4KB），超限丟棄
並回 `error`；房間人數與密碼沿用 `Game.Room`。同步模式（全員廣播／房主權威）
由前端實現，後端無感（見 roadmap9 v2 的 D2）。
-/

namespace Game
open Lean

/-! ## 下行封套 -/

def relayWelcome (room : String) (pid : PlayerId) (players : Array PlayerId)
    (host : PlayerId) : Json :=
  Json.mkObj [("t", "welcome"), ("room", room), ("player", pid),
    ("players", .arr (players.map (fun p => toJson p))),
    ("host", host)]

def relayJoin (pid : PlayerId) (name : String) : Json :=
  Json.mkObj [("t", "join"), ("player", pid), ("name", name)]

def relayLeave (pid : PlayerId) : Json :=
  Json.mkObj [("t", "leave"), ("player", pid)]

def relayHost (pid : PlayerId) : Json :=
  Json.mkObj [("t", "host"), ("player", pid)]

def relayMsg (sender : PlayerId) (payload : Json) : Json :=
  Json.mkObj [("t", "relay"), ("from", sender), ("payload", payload)]

def relayError (message : String) : Json :=
  Json.mkObj [("t", "error"), ("message", message)]

def scoresMsg (top : Array (String × Nat)) : Json :=
  let pairs := top.map (fun p => Json.mkObj [("name", p.1), ("score", p.2)])
  Json.mkObj [("t", "scores"), ("top", Json.arr pairs)]

/-! ## 上行封套 -/

inductive RelayUplink where
  | join (room : String) (name : String) (player? : Option PlayerId)
  | leave
  | kick (target : PlayerId)
  | relay (to? : Option PlayerId) (payload : Json)
  | score (name : String) (score : Nat)
  deriving BEq

/-- 解析上行文字；格式錯誤回 none（忽略）。 -/
def RelayUplink.parse? (s : String) : Option RelayUplink := do
  let j ← (Json.parse s).toOption
  match (j.getObjValAs? String "t").toOption with
  | some "join" =>
    let room ← (j.getObjValAs? String "room").toOption
    let name := (j.getObjValAs? String "name").toOption.getD "P"
    let player? := match j.getObjVal? "player" with
      | .ok v => v.getNat? |> Except.toOption
      | _ => none
    return .join room name player?
  | some "leave" => return .leave
  | some "kick" =>
    let target ← (j.getObjValAs? Nat "target").toOption
    return .kick target
  | some "relay" =>
    let to? := match j.getObjVal? "to" with
      | .ok v => v.getNat? |> Except.toOption
      | _ => none
    let payload := match j.getObjVal? "payload" with
      | .ok v => v
      | _ => Json.null
    return .relay to? payload
  | some "score" =>
    let name := (j.getObjValAs? String "name").toOption.getD "P"
    let score := (j.getObjValAs? Nat "score").toOption.getD 0
    return .score name score
  | _ => none

/-! ## RelayServer -/

structure RelayServer where
  lobby : Lobby
  maxPayload : Nat := 4096
  /-- 記分板（客戶端自報，伺服器只保存排序；下行 `scores` 廣播）。 -/
  scores : Std.Mutex (Array (String × Nat))

namespace RelayServer

def new (maxPayload : Nat := 4096) : IO RelayServer := do
  let lob ← Lobby.new
  let sc : Std.Mutex (Array (String × Nat)) ← Std.Mutex.new (#[] : Array (String × Nat))
  return { lobby := lob, maxPayload := maxPayload, scores := sc }

/-- 確保固定房名的房間存在（頁面用；冪等）。 -/
def ensureRoom (srv : RelayServer) (id : String) (capacity : Nat) : IO Unit := do
  let _ ← srv.lobby.createWithId id capacity none
  pure ()

private def send (ws : Web.WSConn) (j : Json) : IO Unit :=
  ws.sendText (Json.compress j)

/-- 廣播成員名單（附房主）。 -/
def broadcastRoster (room : Room) : IO Unit := do
  let ps ← room.players
  let h ← room.host
  room.broadcast (Json.compress (Json.mkObj [("t", "roster"),
    ("players", .arr (ps.map (fun p => toJson p))), ("host", h)]))

/-- 處理一則上行；回傳更新後的連線身份 `(房間, 玩家)`。 -/
def handle (srv : RelayServer) (ws : Web.WSConn)
    (session : Option (String × PlayerId)) (up : RelayUplink) :
    IO (Option (String × PlayerId)) := do
  match up with
  | .join roomId name player? =>
    -- 已在房中卻又 join：視為斷線重連，先離開舊身份
    match session with
    | some (_, oldPid) =>
      let some oldRoom ← srv.lobby.get? roomId | pure ()
      let _ ← oldRoom.leave oldPid
    | none => pure ()
    let some room ← srv.lobby.get? roomId | do
      send ws (relayError "找不到房間")
      return none
    match ← room.join ws name player? with
    | none =>
      send ws (relayError "房間已滿，已改為旁觀")
      let _ ← room.spectate ws
      return none
    | some (pid, re) =>
      let ps ← room.players
      let h ← room.host
      send ws (relayWelcome roomId pid ps h)
      unless re do
        room.broadcast (Json.compress (relayJoin pid name))
      broadcastRoster room
      return some (roomId, pid)
  | .leave =>
    match session with
    | some (roomId, pid) =>
      let some room ← srv.lobby.get? roomId | return none
      let h0 ← room.host
      let _ ← room.leave pid
      let h1 ← room.host
      if h0 != h1 then room.broadcast (Json.compress (relayHost h1))
      room.broadcast (Json.compress (relayLeave pid))
      broadcastRoster room
      return none
    | none => return none
  | .score name score =>
    -- 記分板：同名取最高分，降序前 50，廣播前 10
    srv.scores.atomically do
      let d ← get
      let best := match d.find? fun p => p.1 == name with
        | some (_, s0) => max s0 score
        | none => score
      let d2 := d.filter fun p => p.1 != name
      let d3 := (d2.push (name, best)).qsort fun a b => decide (a.2 > b.2)
      set (d3.take 50)
    let top ← srv.scores.atomically do
      let d ← get
      return d.take 10
    match session with
    | some (roomId, _) =>
      let some room ← srv.lobby.get? roomId | return session
      room.broadcast (Json.compress (scoresMsg top))
      return session
    | none => return session
  | .kick target =>
    match session with
    | some (roomId, pid) =>
      let some room ← srv.lobby.get? roomId | return session
      let ok ← room.kick pid target
      if ok then room.broadcast (Json.compress (relayLeave target))
      return session
    | none => return none
  | .relay to? payload =>
    match session with
    | none => return none
    | some (roomId, pid) =>
      let some room ← srv.lobby.get? roomId | return session
      let msg := relayMsg pid payload
      let size := (Json.compress msg).toUTF8.size
      if size > srv.maxPayload then
        send ws (relayError s!"payload 過大（{size} > {srv.maxPayload}）")
        return session
      match to? with
      | none => room.broadcast (Json.compress msg)
      | some target => let _ ← room.sendTo target (Json.compress msg)
      return session

/-- 斷線（或 leave）後的清理：離開房間、房主轉移與 leave 廣播。 -/
def onDisconnect (srv : RelayServer) : Option (String × PlayerId) → IO Unit
  | none => pure ()
  | some (roomId, pid) => do
    let some room ← srv.lobby.get? roomId | pure ()
    let h0 ← room.host
    let _ ← room.leave pid
    let h1 ← room.host
    if h0 != h1 then room.broadcast (Json.compress (relayHost h1))
    room.broadcast (Json.compress (relayLeave pid))
    broadcastRoster room

/-- 收送迴圈；斷線時自動離開房間並廣播。 -/
partial def loop (srv : RelayServer) (ws : Web.WSConn)
    (session : Option (String × PlayerId)) : IO Unit := do
  match ← ws.recv with
  | none =>
    onDisconnect srv session
    pure ()
  | some (.binary _) => loop srv ws session
  | some (.text s) => do
    let session2 ← match RelayUplink.parse? s with
      | none => pure session
      | some up => handle srv ws session up
    loop srv ws session2

/-- WS 端點：`app.ws "/ws" srv.handleConn`。 -/
def handleConn (srv : RelayServer) : Web.WSHandler := fun _ ws => do
  try
    loop srv ws none
  catch _ =>
    pure ()   -- 客戶端斷線（送幀失敗）

end RelayServer

end Game
