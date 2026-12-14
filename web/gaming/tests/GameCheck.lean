import Game

open Game Lean

/-- 測試小框架（比照 FrameworkCheck.lean）。 -/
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

/-- 參考值：Python splitMix64，seed 0 的前 5 個輸出。 -/
def refSeed0 : List Nat :=
  [16294208416658607535, 7960286522194355700, 487617019471545679,
    17909611376780542444, 1961750202426094747]

/-- 參考值：seed 1 的前 3 個輸出取 mod 7。 -/
def refSeed1Mod7 : List Nat := [2, 0, 1]

/-- 測試用計數遊戲：some true 加一、some false 減一（飽和）。 -/
structure Counter

instance counterGame : Game Counter where
  State := Nat
  Input := Option Bool
  initial _ := 0
  step s i :=
    match i with
    | some true => s + 1
    | some false => s - 1
    | none => s
  view _ := [Shape.text 0 0 "counter" "#fff"]
  over _ := none

/-- 具體型別包裝：投影的 self 需以具名 instance 餵入（合成不展開投影）。 -/
def snakeStep (s : SnakeState) (d : Dir) : SnakeState := snakeGame.step s d
def snakeView (s : SnakeState) : List Shape := snakeGame.view s
def snakeOver (s : SnakeState) : Option GameOver := snakeGame.over s

/-! ## Room 測試工具：假連線（只有 outbox 真的會收幀） -/

def mkTestWs : IO Web.WSConn := do
  let sock ← Std.Async.TCP.Socket.Client.mk
  let stream : Web.Stream :=
    { conn := Web.Conn.plain sock, buf := (← IO.mkRef ByteArray.empty),
      idleMs := 0, budgetMs := (← IO.mkRef 0), deadlineMs := (← IO.mkRef 0) }
  let ob ← Web.Outbox.new 64
  return { stream := stream, outbox := ob }

/-- 從 outbox 取出一幀的 JSON 文字（先探隊列再 pop，避免空佇列阻塞）。 -/
def popText (ws : Web.WSConn) : IO (Option String) := do
  let has ← ws.outbox.state.atomically do
    let (q, _) ← get
    return !q.isEmpty
  if !has then return none
  match ← ws.outbox.pop with
  | none => return none
  | some bs =>
    let ln := (bs[1]!.toNat &&& 0x7F)
    return String.fromUTF8? (bs.extract 2 (2 + ln))

/-- 取空 outbox，回傳串接後的所有文字幀。 -/
partial def drainTexts (ws : Web.WSConn) : IO String := do
  let has ← ws.outbox.state.atomically do
    let (q, _) ← get
    return !q.isEmpty
  if !has then return ""
  match ← ws.outbox.pop with
  | none => return ""
  | some bs =>
    let ln := (bs[1]!.toNat &&& 0x7F)
    let t := (String.fromUTF8? (bs.extract 2 (2 + ln))).getD ""
    return t ++ (← drainTexts ws)

def main : IO UInt32 := do
  let mut t : Tally := {}

  -- splitMix64 對照 Python 參考值（raw next 輸出）
  let mut vals : List Nat := []
  let mut r0 : Rng := { seed := 0 }
  for _ in [0:5] do
    let (v, r0') := r0.next
    vals := vals ++ [v]
    r0 := r0'
  t ← check t "splitmix64 seed0 matches python" (vals == refSeed0)

  let mut draws : List Nat := []
  let mut r : Rng := { seed := 1 }
  for _ in [0:3] do
    let (v, r') := r.below 7
    draws := draws ++ [v]
    r := r'
  t ← check t "splitmix64 seed1 mod7 matches python" (draws == refSeed1Mod7)

  -- 抽樣界內
  let mut inBounds := true
  let mut r2 : Rng := { seed := 42 }
  for _ in [0:1000] do
    let (v, r2') := r2.below 13
    if v ≥ 13 then inBounds := false
    r2 := r2'
  t ← check t "below 1000 draws all < 13" inBounds

  -- 純函式：同一狀態兩次抽樣相同
  let r3 : Rng := { seed := 7 }
  t ← check t "rng is pure (same state same value)"
    (r3.next.1 == r3.next.1 && r3.next.2 == r3.next.2)

  -- play 摺疊（先用具體型別寫字面值，再賦予投影型別）
  let ins : List (Game.Input Counter) :=
    ([some true, some true, some false, some true] : List (Option Bool))
  let s0 : Game.State Counter := Game.initial 0
  let a : Nat := Game.play ins s0
  let b : Nat := ins.foldl (fun s i => Game.step s i) s0
  t ← check t "play fold matches sequential step" (a == b)
  let c : Nat := Game.play (some true :: ins) s0
  let d : Nat := Game.play ins (Game.step s0 (some true))
  t ← check t "play_cons" (c == d)

  -- 決定性：同一 seed 兩局相同
  let run (seed : UInt64) : Nat :=
    Game.play ins (Game.initial seed)
  t ← check t "determinism: same seed same result" (run 123 == run 123)
  t ← check t "counter game values" (run 123 == 2 && run 999 == 2)

  -- InputEvent 協定
  t ← check t "parse key event"
    (InputEvent.parse? "{\"t\":\"input\",\"kind\":\"key\",\"key\":\"ArrowLeft\"}" ==
      some (.key "ArrowLeft"))
  t ← check t "parse click event"
    (InputEvent.parse? "{\"t\":\"input\",\"kind\":\"click\",\"x\":13,\"y\":7}" ==
      some (.click 13 7))
  t ← check t "parse cmd event"
    (InputEvent.parse? "{\"t\":\"cmd\",\"cmd\":\"restart\"}" == some (.cmd "restart"))
  t ← check t "parse garbage is none" (InputEvent.parse? "not json" == none)
  t ← check t "parse wrong type is none"
    (InputEvent.parse? "{\"t\":\"nope\"}" == none)

  -- Shape/Frame 編碼
  let fj := (Frame.encode { w := 24, h := 24, stat := "hi", shapes := [Shape.rect 1 2 3 4 "#fff"], over? := none }).compress
  t ← check t "frame json has frame t and shapes"
    ((fj.splitOn "\"t\":\"frame\"").length > 1 &&
      (fj.splitOn "\"shapes\"").length > 1)
  let oj := (Frame.encode { w := 1, h := 1, stat := "", shapes := [], over? := some (GameOver.mk (some 1) "win") }).compress
  t ← check t "frame over encodes winner and message"
    ((oj.splitOn "\"winner\":1").length > 1 && (oj.splitOn "win").length > 1)

  -- Snake 規則
  let s0 : SnakeState := { snake := [{ x := 5, y := 5 }, { x := 5, y := 6 }], dir := .up, food := { x := 2, y := 2 }, rng := { seed := 1 }, score := 0, alive := true }
  let sRev : SnakeState := snakeStep s0 .down
  t ← check t "snake reversal ignored" (sRev.snake == s0.snake && sRev.alive)
  let sWall : SnakeState := { s0 with snake := [{ x := 0, y := 0 }] }
  let sDead : SnakeState := snakeStep sWall .up
  t ← check t "snake wall kills" (!sDead.alive)
  let sEat0 : SnakeState := { s0 with snake := [{ x := 5, y := 5 }], food := { x := 5, y := 4 } }
  let sAte : SnakeState := snakeStep sEat0 .up
  t ← check t "snake eats food: score+1, grows, food moves"
    (sAte.score == 1 && sAte.snake.length == 2 && sAte.food != { x := 5, y := 4 })
  let sMove : SnakeState := { sEat0 with food := { x := 9, y := 9 } }
  let sMoved : SnakeState := snakeStep sMove .up
  t ← check t "snake moves without food"
    (sMoved.snake.length == 1 && sMoved.snake.head? == some { x := 5, y := 4 })
  t ← check t "snake view has shapes" (!(snakeView s0).isEmpty)
  t ← check t "snake alive: over is none" ((snakeOver s0).isNone)

  -- Room：座位、容量、重連、密碼、房主、踢人、廣播、GC
  let lobby ← Lobby.new
  let rid ← lobby.create 2
  let some room ← lobby.get? rid | throw (IO.userError "room missing")
  let wsa ← mkTestWs
  let wsb ← mkTestWs
  let wsc ← mkTestWs
  let some (pa, _) ← room.join wsa "Alice" none | throw (IO.userError "room missing")
  let some (pb, _) ← room.join wsb "Bob" none | throw (IO.userError "room missing")
  let full ← room.join wsc "Carol" none
  t ← check t "room full rejects third" (full.isNone)
  let some (pa2, true) ← room.join wsc "Alice" (some pa) | throw (IO.userError "room missing")
  t ← check t "room reconnect rebinds seat" (pa2 == pa)
  let n ← room.size
  t ← check t "room reconnect keeps seat count" (n == 2)

  room.setPlaying true
  let playing ← room.playing
  t ← check t "room setPlaying" playing

  let _ ← room.broadcast "{\"t\":\"frame\"}"
  let rb ← popText wsb
  let rc ← popText wsc
  t ← check t "room broadcast reaches both" (rb.isSome && rc.isSome)

  let delivered ← room.sendTo pb "{\"t\":\"ping\"}"
  let uping ← popText wsb
  t ← check t "room sendTo unicast" (delivered && (uping.map (·.contains "ping")).getD false)

  let kick1 ← room.kick pb pa   -- 非房主
  let kick2 ← room.kick pa pb   -- 房主
  let n2 ← room.size
  t ← check t "room kick: only host" (!kick1 && kick2 && n2 == 1)

  let _ ← room.leave pa
  let empty ← room.isEmpty
  t ← check t "room empty after all leave" empty
  let removed ← lobby.gc
  t ← check t "lobby gc removes empty" (removed == 1)

  -- 密碼房
  let rid2 ← lobby.create 2 (some "secret")
  let some room2 ← lobby.get? rid2 | throw (IO.userError "room missing")
  let wrong ← room2.join wsa "Alice" none (some "nope")
  let right ← room2.join wsa "Alice" none (some "secret")
  t ← check t "room password gate" (wrong.isNone && right.isSome)

  -- 房主轉移
  let _ ← room2.join wsb "Bob" none (some "secret")
  let h0 ← room2.host
  let _ ← room2.leave h0
  let h1 ← room2.host
  let ps ← room2.players
  t ← check t "room host transfer" (ps.size == 1 && ps[0]! == h1)

  -- 併發 join/leave 不死鎖、人數一致
  let rid3 ← lobby.create 50
  let some room3 ← lobby.get? rid3 | throw (IO.userError "room missing")
  let tasks : List (Task (Except IO.Error Unit)) ← (List.range 20).mapM fun _ =>
    IO.asTask do
      let ws ← mkTestWs
      let _ ← room3.join ws "p" none
      pure ()
  let _ ← IO.sleep 300
  let n3 ← room3.size
  t ← check t "room concurrent joins all land" (n3 == 20)
  let _ ← lobby.remove rid3
  let gone ← lobby.get? rid3
  t ← check t "lobby remove" (gone.isNone)

  -- Relay：封套、路由、房主轉移、payload 上限、斷線清理
  let srv ← RelayServer.new 200
  srv.ensureRoom "main" 2
  let some rmain ← srv.lobby.get? "main" | throw (IO.userError "main missing")
  let wa ← mkTestWs
  let wb ← mkTestWs
  let wc ← mkTestWs
  -- A 加入（房主）
  let s1 ← RelayServer.handle srv wa none
    (RelayUplink.join "main" "A" none)
  t ← check t "relay join A gets session" (s1.isSome)
  let waAll ← drainTexts wa
  t ← check t "relay welcome has t/host"
    (waAll.contains "\"t\":\"welcome\"" && waAll.contains "\"host\":0")
  -- B 加入
  let s2 ← RelayServer.handle srv wb none
    (RelayUplink.join "main" "B" none)
  t ← check t "relay join B gets session" (s2.isSome)
  let _ ← drainTexts wa   -- A 收到 join/roster 廣播，清掉
  -- A 廣播
  let _ ← RelayServer.handle srv wa s1
    (RelayUplink.relay none (Json.mkObj [("pos", 7)]))
  let rb ← drainTexts wb
  t ← check t "relay broadcast reaches B with from/payload"
    (rb.contains "\"from\":0" && rb.contains "\"pos\":7")
  -- A 單播給 B
  let _ ← RelayServer.handle srv wa s1
    (RelayUplink.relay (some 1) (Json.mkObj [("hi", true)]))
  let rc0 ← drainTexts wc   -- 旁觀者（未加入）不該收到
  t ← check t "relay unicast skips non-member" (rc0 == "")
  -- payload 超限被拒（錯誤回給送者 A）
  let big := Json.mkObj [("blob", String.ofList (List.replicate 300 'x'))]
  let _ ← RelayServer.handle srv wa s1 (RelayUplink.relay none big)
  let werr ← drainTexts wa
  t ← check t "relay oversize payload rejected"
    (werr.contains "過大")
  -- kick 需房主：B 踢 A 失敗
  let _ ← RelayServer.handle srv wb s2 (RelayUplink.kick 0)
  let ps0 ← rmain.players
  t ← check t "relay kick needs host" (ps0.size == 2)
  -- A 離開 → 房主轉移給 B、leave 廣播
  let s1b ← RelayServer.handle srv wa s1 (RelayUplink.leave)
  let h1 ← rmain.host
  let psl ← drainTexts wb
  t ← check t "relay host transfer on leave"
    (s1b.isNone && h1 == 1 && psl.contains "\"t\":\"host\"")
  -- 重連：A 帶原 id 回來（重綁座位）
  let s3 ← RelayServer.handle srv wc none
    (RelayUplink.join "main" "A" (some 0))
  let ps1 ← rmain.players
  t ← check t "relay reconnect rebinds" (s3.map (·.2) == some 0 && ps1.contains 0)
  -- 斷線清理：B 斷線 → 自動 leave
  RelayServer.onDisconnect srv s2
  let ps2 ← rmain.players
  t ← check t "relay disconnect cleans up" (!ps2.contains 1)
  -- Uplink 解析
  t ← check t "relay uplink parse join"
    (RelayUplink.parse? "{\"t\":\"join\",\"room\":\"main\",\"name\":\"A\",\"player\":3}" ==
      some (RelayUplink.join "main" "A" (some 3)))
  t ← check t "relay uplink parse relay unicast"
    (RelayUplink.parse? "{\"t\":\"relay\",\"to\":1,\"payload\":{\"p\":1}}" ==
      some (RelayUplink.relay (some 1) (Json.mkObj [("p", 1)])))
  t ← check t "relay uplink garbage none" (RelayUplink.parse? "zzz" == none)
  t ← check t "relay uplink parse score"
    (RelayUplink.parse? "{\"t\":\"score\",\"name\":\"A\",\"score\":9}" ==
      some (RelayUplink.score "A" 9))

  -- Relay 記分板：同名取最高、廣播 scores
  let srv2 ← RelayServer.new 4096
  srv2.ensureRoom "main" 4
  let some rmain2 ← srv2.lobby.get? "main" | throw (IO.userError "missing")
  let w1 ← mkTestWs
  let _ ← RelayServer.handle srv2 w1 none (RelayUplink.join "main" "A" none)
  let _ ← drainTexts w1
  let _ ← RelayServer.handle srv2 w1 (some ("main", 0)) (RelayUplink.score "A" 9)
  let _ ← RelayServer.handle srv2 w1 (some ("main", 0)) (RelayUplink.score "A" 4)
  let _ ← RelayServer.handle srv2 w1 (some ("main", 0)) (RelayUplink.score "B" 12)
  let all ← drainTexts w1
  t ← check t "relay scores broadcast sorted with max-keep"
    (all.contains "\"t\":\"scores\"" && all.contains "\"name\":\"A\",\"score\":9" &&
      all.contains "\"name\":\"B\",\"score\":12" && !all.contains "\"score\":4")

  IO.println s!"\n{t.total - t.failed}/{t.total} passed"
  if t.failed == 0 then return 0 else return 1

/-! 檢查核心定理無依賴公理。 -/

#print axioms Game.play_cons
#print axioms Rng.below_lt
