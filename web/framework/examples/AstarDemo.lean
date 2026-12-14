import Web.Framework
import Graph

/-! A* 搜尋互動示範（對照 115a/alg/06-搜尋法/05a-Astar 的 tkinter 版）。

執行：`lake exe astardemo [port=8091]`，瀏覽器開 `http://127.0.0.1:8091/`

流程（同參考實作）：
1. 點格設定**起點**（綠）→ 2. 點格設定**終點**（紅）→
3. 點格切換**障礙**（黑）→ 4. 按「執行 A*」畫出路徑（橘）。

與參考實作的差異：8 鄰居、移動成本 1 時，曼哈頓距離會**高估**對角線
成本（不可接納），故啟發式改用切比雪夫距離 max(|Δx|, |Δy|)。

全部狀態放在 query string（無資料庫），每格是一個連結：
點格 = 依目前模式套用動作；整頁伺服器端渲染。 -/

open Web

/-- 棋盤邊長 -/
def N : Nat := 25

/-- 頁面狀態（全部編碼在 query string） -/
structure GridState where
  mode : Nat                 -- 0 設起點、1 設終點、2 畫障礙
  start : Option (Nat × Nat)
  goal : Option (Nat × Nat)
  obs : Array (Nat × Nat)
  run : Bool

private def coordStr (p : Nat × Nat) : String := s!"{p.1},{p.2}"

private def parseCoord (s : String) : Option (Nat × Nat) :=
  match s.splitOn "," with
  | [i, j] =>
    match i.toNat?, j.toNat? with
    | some i, some j => if i < N && j < N then some (i, j) else none
    | _, _ => none
  | _ => none

private def obsStr (obs : Array (Nat × Nat)) : String :=
  String.intercalate ";" (obs.toList.map coordStr)

private def parseObs (s : String) : Array (Nat × Nat) :=
  if s.isEmpty then #[] else ((s.splitOn ";").filterMap parseCoord).toArray

private def q (s : String) : String := s

private def baseHref (st : GridState) : String :=
  s!"{q "/"}?m={st.mode}&s={(st.start.map coordStr).getD ""}&t={(st.goal.map coordStr).getD ""}&o={obsStr st.obs}"

private def cellHref (st : GridState) (i j : Nat) : String :=
  baseHref st ++ s!"&k={i},{j}"

private def esc (s : String) : String :=
  s.replace "&" "&amp;" |>.replace "<" "&lt;" |>.replace "\"" "&quot;"

/-- 把棋盤狀態渲染成 HTML 表格 -/
def renderGrid (st : GridState) (path : Array (Nat × Nat)) : String :=
  Id.run do
    let isPath (i j : Nat) : Bool := path.contains (i, j)
    let mut html := "<table style=\"border-collapse:collapse\">"
    for i in [0:N] do
      html := html ++ "<tr>"
      for j in [0:N] do
        let (bg, label) :=
          if st.start == some (i, j) then ("#43a047", "S")
          else if st.goal == some (i, j) then ("#e53935", "G")
          else if st.obs.contains (i, j) then ("#263238", "")
          else if isPath i j then ("#ffa726", "·")
          else ("#eceff1", "")
        html := html ++
          s!"<td><a href=\"{cellHref st i j}\" title=\"{i},{j}\" " ++
          s!"style=\"display:block;width:16px;height:16px;background:{bg};" ++
          s!"color:#fff;font-size:10px;text-align:center;line-height:16px;" ++
          s!"text-decoration:none\">{label}</a></td>"
      html := html ++ "</tr>"
    pure (html ++ "</table>")

/-- 依障礙物建 8-鄰居圖（節點 idx = i*N+j，移動成本 1） -/
def buildGraph (obs : Array (Nat × Nat)) : Graph :=
  Id.run do
    let blocked (i j : Nat) : Bool := obs.contains (i, j)
    let offsets := #[(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]
    let mut adj : Array (Array (Nat × Float)) := Array.replicate (N * N) #[]
    for i in [0:N] do
      for j in [0:N] do
        if !(blocked i j) then
          let mut row := adj[i * N + j]!
          for o in offsets do
            let ni := (i: Int) + o.1
            let nj := (j: Int) + o.2
            if 0 <= ni && ni < N && 0 <= nj && nj < N && !(blocked ni.toNat nj.toNat) then
              row := row.push (ni.toNat * N + nj.toNat, 1.0)
          adj := adj.set! (i * N + j) row
    pure { n := N * N, directed := true, adj }

def main (args : List String) : IO Unit := do
  let port := ((args.headD "8091").toNat?.getD 8091).toUInt16
  let app : Framework :=
    (Framework.new "leanai A* demo" "1.0.0" (some "A* 搜尋互動示範（25×25 棋盤）"))
    |>.get "/" (fun c => do
        -- ── 讀取狀態 ──
        let mode := ((c.req.queryParam? "m").bind (·.toNat?)).getD 0
        let start := (c.req.queryParam? "s").bind parseCoord
        let goal := (c.req.queryParam? "t").bind parseCoord
        let obs := parseObs ((c.req.queryParam? "o").getD "")
        let clicked := (c.req.queryParam? "k").bind parseCoord
        let run := (c.req.queryParam? "run").getD "" == "1"
        -- ── 套用點擊（依模式） ──
        let (start, goal, obs, mode) :=
          match clicked with
          | none => (start, goal, obs, mode)
          | some (i, j) =>
            if start == some (i, j) || goal == some (i, j) then
              (start, goal, obs, mode) -- 起終點不可當障礙
            else if mode == 0 then (some (i, j), goal, obs, 1)
            else if mode == 1 then (start, some (i, j), obs, 2)
            else
              -- 障礙模式：切換
              let obs := if obs.contains (i, j) then
                obs.filter (· != (i, j))
              else obs.push (i, j)
              (start, goal, obs, mode)
        -- 起終點上的障礙清除
        let obs := obs.filter (fun p => some p != start && some p != goal)
        let st : GridState := { mode, start, goal, obs, run }
        -- ── 執行 A* ──
        let mut path : Array (Nat × Nat) := #[]
        let mut msg := ""
        if run then
          match start, goal with
          | some s, some t =>
            let g := buildGraph obs
            let (si, sj) := s; let (ti, tj) := t
            let cheb (u : Nat) : Float :=
              let ui := (u / N: Int); let uj := (u % N: Int)
              let di := Float.abs ((ui - (ti: Int)).toFloat)
              let dj := Float.abs ((uj - (tj: Int)).toFloat)
              max di dj
            match g.astarPath (si * N + sj) (ti * N + tj) cheb with
            | none => msg := "找不到路徑（被障礙擋住了？）"
            | some (p, len) =>
              path := p.map (fun v => (v / N, v % N))
              msg := s!"A* 找到路徑：{path.size - 1} 步，成本 = {len}"
          | _, _ => msg := "請先設定起點與終點"
        -- ── 模式提示 ──
        let modeHint := match st.mode with
          | 0 => "點格設定起點（綠）"
          | 1 => "點格設定終點（紅）"
          | _ => "點格切換障礙（黑）"
        let modeLink (m : Nat) (label : String) : String :=
          let sty := if mode == m then "font-weight:bold" else ""
          let cur := (st.start.map coordStr).getD ""
          let cut := (st.goal.map coordStr).getD ""
          let ob := obsStr st.obs
          s!"<a href=\"/?m={m}&s={cur}&t={cut}&o={ob}\" style=\"{sty}\">{label}</a>"
        let hrefRun := baseHref st ++ "&run=1"
        let page :=
          "<!doctype html><html><head><meta charset=\"utf-8\"><title>A* 搜尋</title></head><body>" ++
          "<h1>A* 搜尋（25×25，f = g + h）</h1>" ++
          "<p>對照 115a/alg/06-搜尋法/05a-Astar 的 tkinter 版；" ++
          "8 鄰居、成本 1，h 用<b>切比雪夫距離</b>（曼哈頓在 8 鄰居會高估對角線，不可接納）。</p>" ++
          s!"<p>模式：<a>{modeHint}</a>｜" ++
          s!"{modeLink 0 "① 設起點"}｜{modeLink 1 "② 設終點"}｜{modeLink 2 "③ 畫障礙"}｜" ++
          s!"<a href=\"{hrefRun}\">▶ 執行 A*</a>｜" ++
          s!"<a href=\"/\">重設</a></p>" ++
          (if msg.isEmpty then "" else s!"<p><b>{esc msg}</b></p>") ++
          renderGrid st path ++
          "<p style=\"color:#888\">綠=起點、紅=終點、黑=障礙、橘=A* 路徑；點格依目前模式套用。</p>" ++
          "</body></html>"
        return Response.html page)
  IO.println s!"leanai A* demo: http://127.0.0.1:{port}/  (Ctrl-C 結束)"
  app.run port
