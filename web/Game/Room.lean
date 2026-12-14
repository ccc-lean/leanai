import Game.Core
import Game.Input
import Web
import Std.Sync

/-! # Game.Room：房間／大廳（roadmap9 #4）

多人遊戲的最小完整抽象：`Lobby`（房間表：建/列/找/GC）與 `Room`
（座位表、旁觀、房主、密碼、廣播）。以 `PlayerId` 為身份：
- 重連＝帶原 `PlayerId` 再 join，對上既有座位就重綁連線（座位保留到房間消失，
  不做計時驅逐——離開房間的 GC 以 `Lobby.gc` 清空房為準）；
- `playerId` 遞增不重用，座位順序即加入順序；
- 廣播時對送不出去（斷線/慢）的連線直接剪除，座位自動清出。
-/

namespace Game

/-! ## 座位與房間狀態 -/

/-- 一個玩家座位：`ws` 是當前連線（重連時重綁）。 -/
structure Seat where
  player : PlayerId
  name : String
  ws : Web.WSConn

/-- 房間的共享狀態（全部在 `Room.state` 這把鎖下）。 -/
structure RoomData where
  capacity : Nat := 2
  password : Option String := none
  host : PlayerId := 0
  nextPlayer : PlayerId := 0
  seats : Array Seat := #[]
  spectators : Array (Nat × Web.WSConn) := #[]
  playing : Bool := false
  nextSpectator : Nat := 0

structure Room where
  id : String
  state : Std.Mutex RoomData

namespace Room

private def trySend (ws : Web.WSConn) (msg : String) : IO Bool := do
  try
    ws.sendText msg
    return true
  catch _ =>
    return false

/-- 建立房間。 -/
def create (id : String) (capacity : Nat) (password : Option String) : IO Room := do
  return { id := id, state := ← Std.Mutex.new { capacity := capacity, password := password } }

/-- 目前座位上的玩家 id。 -/
def players (r : Room) : IO (Array PlayerId) :=
  r.state.atomically do
    let d ← get
    return d.seats.map (·.player)

/-- 座位數。 -/
def size (r : Room) : IO Nat :=
  r.state.atomically do
    let d ← get
    return d.seats.size

def playing (r : Room) : IO Bool :=
  r.state.atomically do
    let d ← get
    return d.playing

def setPlaying (r : Room) (b : Bool) : IO Unit :=
  r.state.atomically do
    let d ← get
    set { d with playing := b }

def host (r : Room) : IO PlayerId :=
  r.state.atomically do
    let d ← get
    return d.host

/-- 容量。 -/
def capacity (r : Room) : IO Nat :=
  r.state.atomically do
    let d ← get
    return d.capacity

/-- 是否已空（無玩家也無旁觀）。 -/
def isEmpty (r : Room) : IO Bool :=
  r.state.atomically do
    let d ← get
    return d.seats.isEmpty && d.spectators.isEmpty

/-- 加入：`hint` 為重連（對上既有座位就重綁連線）；密碼房需正確密碼。
    回傳 `(playerId, isReconnect)`；滿房／密碼錯／重連目標不存在且滿房回 none。 -/
def join (r : Room) (ws : Web.WSConn) (name : String)
    (hint : Option PlayerId) (password : Option String := none) :
    IO (Option (PlayerId × Bool)) :=
  r.state.atomically do
    let d ← get
    if d.password != password then
      return none
    let seat? : Option Nat := match hint with
      | some pid => d.seats.findIdx? fun s => s.player == pid
      | none => none
    match seat?, hint with
    | some i, some pid =>
      let seats' := d.seats.mapIdx fun j s =>
        if j == i then { player := pid, name := name, ws := ws } else s
      set { d with seats := seats' }
      return some (pid, true)
    | _, _ =>
      if d.seats.size >= d.capacity then
        return none
      -- hint 指向的座位已被移除（離開後重連）：若該 id 無人使用則重用，
      -- 讓客戶端自存的 PlayerId（如 localStorage）跨斷線穩定。
      let pid := match hint with
        | some h => if d.seats.any fun s => s.player == h then d.nextPlayer else h
        | none => d.nextPlayer
      set { d with seats := d.seats.push { player := pid, name := name, ws := ws }, nextPlayer := max d.nextPlayer (pid + 1) }
      return some (pid, false)

/-- 旁觀：回傳旁觀 id。 -/
def spectate (r : Room) (ws : Web.WSConn) : IO Nat :=
  r.state.atomically do
    let d ← get
    let sid := d.nextSpectator
    set { d with spectators := d.spectators.push (sid, ws), nextSpectator := sid + 1 }
    return sid

/-- 離開（玩家或旁觀者皆用此；旁觀 id 與玩家 id 共用空間的過濾）。
    房主離開時轉移給最資深的剩餘玩家。回傳房間是否已空。 -/
def leave (r : Room) (player : PlayerId) : IO Bool :=
  r.state.atomically do
    let d ← get
    let seats := d.seats.filter fun s => s.player != player
    let d1 := { d with seats := seats }
    let d2 := match seats[0]? with
      | some s => if player == d.host then { d1 with host := s.player } else d1
      | none => d1
    let d3 := { d2 with spectators := d2.spectators.filter fun p => p.1 != player }
    set d3
    return d3.seats.isEmpty && d3.spectators.isEmpty

/-- 廣播給所有座位與旁觀者；送不出去（斷線/慢）的連線直接剪除。 -/
def broadcast (r : Room) (msg : String) : IO Unit :=
  r.state.atomically do
    let d ← get
    let mut aliveSeats := #[]
    for s in d.seats do
      if ← trySend s.ws msg then aliveSeats := aliveSeats.push s
    let mut aliveSpects := #[]
    for p in d.spectators do
      if ← trySend p.2 msg then aliveSpects := aliveSpects.push p
    set { d with seats := aliveSeats, spectators := aliveSpects }

/-- 單播給特定玩家。回傳是否送達。 -/
def sendTo (r : Room) (player : PlayerId) (msg : String) : IO Bool :=
  r.state.atomically do
    let d ← get
    match d.seats.find? fun s => s.player == player with
    | some s => trySend s.ws msg
    | none => return false

/-- 房主踢人；非房主呼叫回 false。 -/
def kick (r : Room) (actor : PlayerId) (target : PlayerId) : IO Bool :=
  r.state.atomically do
    let d ← get
    if actor != d.host then
      return false
    let seats := d.seats.filter fun s => s.player != target
    set { d with seats := seats }
    return seats.size != d.seats.size

end Room

/-! ## 大廳 -/

/-- 房間表：建/找/列/GC。id 遞增加單調時鐘後綴，避免刪除後重用撞名。 -/
structure Lobby where
  state : Std.Mutex (Array Room)

def Lobby.new : IO Lobby := do
  return { state := ← Std.Mutex.new (#[] : Array Room) }

def Lobby.create (l : Lobby) (capacity : Nat := 2) (password : Option String := none) :
    IO String :=
  l.state.atomically do
    let rooms ← get
    let id := s!"r{rooms.size}-{(← IO.monoNanosNow) % 1000000}"
    set (rooms.push (← Room.create id capacity password))
    return id

def Lobby.createWithId (l : Lobby) (id : String) (capacity : Nat := 2)
    (password : Option String := none) : IO Bool :=
  l.state.atomically do
    let rooms ← get
    if rooms.any fun r => r.id == id then
      return false
    set (rooms.push (← Room.create id capacity password))
    return true

def Lobby.get? (l : Lobby) (id : String) : IO (Option Room) :=
  l.state.atomically do
    let rooms ← get
    return rooms.find? fun r => r.id == id

def Lobby.remove (l : Lobby) (id : String) : IO Bool :=
  l.state.atomically do
    let rooms ← get
    let keep := rooms.filter fun r => r.id != id
    set keep
    return keep.size != rooms.size

/-- 房間列表：`(id, 玩家數, 容量, 進行中)`。 -/
def Lobby.list (l : Lobby) : IO (Array (String × Nat × Nat × Bool)) := do
  let rooms ← l.state.atomically (get)
  rooms.mapM fun r => do
    let n ← r.size
    let p ← r.playing
    let c ← r.capacity
    return (r.id, n, c, p)

/-- 清除空房。回傳移除數。 -/
def Lobby.gc (l : Lobby) : IO Nat := do
  let rooms ← l.state.atomically (get)
  let mut keep := #[]
  let mut removed := 0
  for r in rooms do
    if ← r.isEmpty then
      removed := removed + 1
    else
      keep := keep.push r
  l.state.atomically (set keep)
  return removed

end Game
