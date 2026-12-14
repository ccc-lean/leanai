import Graph.Basic

/-
  Graph.Algorithms — BFS/DFS、Dijkstra、連通分量、SCC、拓撲排序、
  PageRank、最小生成樹（networkx 對應）。

  約定：
  - 遍歷順序依鄰接表插入順序（同 networkx），結果可重現。
  - Dijkstra 假設權重非負（負權重結果未定義；先用 `hasNegativeEdge` 檢查）。
  - PageRank 用加權轉移（同 networkx `pagerank` 預設 weight='weight'），
    dangling 節點均勻重分配。
  - MST 對有向圖把邊當無向處理（networkx 要求無向圖；此處寬容處理並註明）。
-/

namespace Graph

private def adjTotal (g : Graph) : Nat :=
  g.adj.foldl (fun acc row => acc + row.size) 0

/-! ## BFS -/

structure BfsState where
  queue : List Nat
  visited : List Nat
  order : List Nat
  dist : Array (Option Nat)
  parent : Array (Option Nat)

/-- 把 `u` 的鄰居中未造訪者依序入列（BFS 核心一步；證明見 Graph.Proofs）。 -/
def bfsEnqueue (g : Graph) (u : Nat) (st : BfsState) :
    List (Nat × Float) → BfsState
  | [] => st
  | (v, _) :: rest =>
    if v < g.n ∧ v ∉ st.visited then
      bfsEnqueue g u
        { st with
          queue := st.queue ++ [v]
          visited := v :: st.visited
          order := st.order ++ [v]
          dist := st.dist.set! v ((st.dist.getD u none).map (· + 1))
          parent := st.parent.set! v (some u) }
        rest
    else
      bfsEnqueue g u st rest

/-- BFS 一步：取出隊首，展開其鄰居。 -/
def bfsStep (g : Graph) (st : BfsState) : BfsState :=
  match st.queue with
  | [] => st
  | u :: rest => bfsEnqueue g u { st with queue := rest } (g.adjList u)

def bfsLoop (g : Graph) : Nat → BfsState → BfsState
  | 0, st => st
  | fuel + 1, st => if st.queue.isEmpty then st else bfsLoop g fuel (bfsStep g st)

structure BfsResult where
  /-- 造訪（發現）順序，起點在最前；同 networkx `list(bfs_tree(G, s))`。 -/
  order : Array Nat
  /-- 距起點的邊數距離；不可達為 `none`。 -/
  dist : Array (Option Nat)
  /-- BFS 樹的父節點；起點與不可達為 `none`。 -/
  parent : Array (Option Nat)
deriving Repr

/-- 廣度優先搜尋。起點超出範圍回空結果。 -/
def bfs (g : Graph) (s : Nat) : BfsResult :=
  if s < g.n then
    let init : BfsState :=
      { queue := [s], visited := [s], order := [s]
        dist := (Array.replicate g.n none).set! s (some 0)
        parent := Array.replicate g.n none }
    let fin := bfsLoop g (g.n + 1) init
    { order := fin.order.toArray, dist := fin.dist, parent := fin.parent }
  else
    { order := #[], dist := Array.replicate g.n none,
      parent := Array.replicate g.n none }

private def reconstructPath (parent : Array (Option Nat)) :
    Nat → Nat → List Nat → Option (List Nat)
  | 0, _, _ => none
  | fuel + 1, t, acc =>
    match parent.getD t none with
    | none => some (t :: acc)
    | some p => reconstructPath parent fuel p (t :: acc)

/-- 無權重最短路徑（邊數最少）；不可達回 `none`。 -/
def shortestPathUnweighted (g : Graph) (s t : Nat) : Option (Array Nat) :=
  if s >= g.n || t >= g.n then none
  else
    let r := g.bfs s
    if (r.dist.getD t none).isNone then none
    else if s == t then some #[s]
    else (reconstructPath r.parent (g.n + 1) t []).map List.toArray

/-! ## DFS -/

private def dfsLoop (g : Graph) :
    Nat → Array (Nat × Nat) → Array Bool → Array Nat → Array Nat × Array Bool
  | 0, _, visited, order => (order, visited)
  | fuel + 1, stack, visited, order =>
    match stack.back? with
    | none => (order, visited)
    | some (u, i) =>
      let nbrs := g.adjOf u
      if i < nbrs.size then
        let v := nbrs[i]!.1
        let stack := stack.set! (stack.size - 1) (u, i + 1)
        if v < g.n && !(visited.getD v false) then
          dfsLoop g fuel (stack.push (v, 0)) (visited.set! v true) (order.push v)
        else
          dfsLoop g fuel stack visited order
      else
        dfsLoop g fuel stack.pop visited order

/-- 從 `s` 出發的 DFS 前序（preorder），鄰接順序同插入順序。 -/
def dfs (g : Graph) (s : Nat) : Array Nat :=
  if s < g.n then
    let visited := (Array.replicate g.n false).set! s true
    (dfsLoop g (adjTotal g + g.n + 1) #[(s, 0)] visited #[s]).1
  else #[]

/-- 全圖 DFS 前序（依節點編號逐一啟動未造訪者）。 -/
def dfsAll (g : Graph) : Array Nat :=
  let init : Array Nat × Array Bool := (#[], Array.replicate g.n false)
  let fin := (Array.range g.n).foldl (fun (acc : Array Nat × Array Bool) s =>
    if acc.2.getD s false then acc
    else
      let visited := acc.2.set! s true
      let (ord, vis) := dfsLoop g (adjTotal g + g.n + 1) #[(s, 0)] visited #[s]
      (acc.1 ++ ord, vis)) init
  fin.1

private def postorderLoop (g : Graph) :
    Nat → Array (Nat × Nat) → Array Bool → Array Nat → Array Nat × Array Bool
  | 0, _, visited, finish => (finish, visited)
  | fuel + 1, stack, visited, finish =>
    match stack.back? with
    | none => (finish, visited)
    | some (u, i) =>
      let nbrs := g.adjOf u
      if i < nbrs.size then
        let v := nbrs[i]!.1
        let stack := stack.set! (stack.size - 1) (u, i + 1)
        if v < g.n && !(visited.getD v false) then
          postorderLoop g fuel (stack.push (v, 0)) (visited.set! v true) finish
        else
          postorderLoop g fuel stack visited finish
      else
        postorderLoop g fuel stack.pop visited (finish.push u)

/-- 全圖 DFS 完成順序（postorder），Kosaraju 用。 -/
def dfsFinishOrder (g : Graph) : Array Nat :=
  let init : Array Nat × Array Bool := (#[], Array.replicate g.n false)
  let fin := (Array.range g.n).foldl (fun (acc : Array Nat × Array Bool) s =>
    if acc.2.getD s false then acc
    else
      let visited := acc.2.set! s true
      let (fin, vis) := postorderLoop g (adjTotal g + g.n + 1) #[(s, 0)] visited #[]
      (acc.1 ++ fin, vis)) init
  fin.1

/-! ## Dijkstra -/

structure DijkstraResult where
  /-- 距起點的最短距離；不可達為 `none`。 -/
  dist : Array (Option Float)
  parent : Array (Option Nat)
deriving Repr

private def dijkstraLoop (g : Graph) :
    Nat → Array (Option Float) → Array (Option Nat) → Array Bool →
    Array (Option Float) × Array (Option Nat)
  | 0, dist, parent, _ => (dist, parent)
  | fuel + 1, dist, parent, done =>
    -- 選未完成中 dist 最小者
    let pick := (Array.range g.n).foldl (fun (best : Option (Nat × Float)) u =>
      if done.getD u false then best
      else match dist.getD u none with
        | none => best
        | some d => match best with
          | none => some (u, d)
          | some (_, bd) => if d < bd then some (u, d) else best) none
    match pick with
    | none => (dist, parent)
    | some (u, du) =>
      let done := done.set! u true
      let (dist, parent) := (g.adjOf u).foldl
        (fun (acc : Array (Option Float) × Array (Option Nat)) e =>
          let v := e.1
          if v < g.n && !(done.getD v false) then
            let nd := du + e.2
            match acc.1.getD v none with
            | none => (acc.1.set! v (some nd), acc.2.set! v (some u))
            | some old => if nd < old then
                (acc.1.set! v (some nd), acc.2.set! v (some u)) else acc
          else acc) (dist, parent)
      dijkstraLoop g fuel dist parent done

/-- Dijkstra 最短距離（O(n²) 實作）。假設權重非負。 -/
def dijkstra (g : Graph) (s : Nat) : DijkstraResult :=
  if s < g.n then
    let dist := (Array.replicate g.n none).set! s (some 0.0)
    let (dist, parent) := dijkstraLoop g g.n dist (Array.replicate g.n none)
      (Array.replicate g.n false)
    { dist := dist, parent := parent }
  else
    { dist := Array.replicate g.n none, parent := Array.replicate g.n none }

/-- 加權最短路徑與其長度；不可達回 `none`。假設權重非負。 -/
def shortestPath (g : Graph) (s t : Nat) : Option (Array Nat × Float) :=
  if s >= g.n || t >= g.n then none
  else
    let r := g.dijkstra s
    match r.dist.getD t none with
    | none => none
    | some d =>
      if s == t then some (#[s], 0.0)
      else (reconstructPath r.parent (g.n + 1) t []).map fun p => (p.toArray, d)

/-! ## A*（astar_path / astar_path_length）

networkx 對應：`nx.astar_path(G, source, target, heuristic)`。
以 f = g + h 的最佳優先搜尋：g 為起點到 u 的實際距離、
h(u) 為 u 到目標的估計距離。h 必須**可接納**（不高估實際距離，
如平面座標的直線距離），全 0 時退化為 Dijkstra。
實作同 networkx：已定案節點不再重開（一致性啟發式下保證最優）；
權重假設非負（負權重結果未定義）。 -/

/-- A* 搜尋主體：回傳（路徑, 長度）；不可達或節點超出範圍回 `none`。 -/
def astarPath (g : Graph) (s t : Nat) (heuristic : Nat → Float := fun _ => 0.0) :
    Option (Array Nat × Float) :=
  if s >= g.n || t >= g.n then none
  else
    let initG := (Array.replicate g.n none).set! s (some 0.0)
    -- 與 dijkstraLoop 同型：每輪取 open（未定案且有 gScore）中
    -- f = g + h(u) 最小者定案，鬆弛鄰居
    let rec loop (fuel : Nat) (gs : Array (Option Float))
        (parent : Array (Option Nat)) (closed : Array Bool) :
        Option (Array Nat × Float) :=
      match fuel with
      | 0 => none
      | fuel + 1 =>
        let pick := (Array.range g.n).foldl (fun (best : Option (Nat × Float)) u =>
          if closed.getD u false then best
          else match gs.getD u none with
            | none => best
            | some d =>
              let f := d + heuristic u
              match best with
              | none => some (u, f)
              | some (_, bf) => if f < bf then some (u, f) else best) none
        match pick with
        | none => none -- open 空：不可達
        | some (u, _) =>
          if u == t then
            -- 目標定案：回溯路徑，長度 = gScore[t]
            (reconstructPath parent (g.n + 1) t []).map fun p =>
              (p.toArray, (gs.getD t (some 0.0)).getD 0.0)
          else
            let closed := closed.set! u true
            let du := (gs.getD u (some 0.0)).getD 0.0
            let (gs, parent) := (g.adjOf u).foldl
              (fun (acc : Array (Option Float) × Array (Option Nat)) e =>
                let v := e.1
                if v < g.n && !(closed.getD v false) then
                  let nd := du + e.2
                  match acc.1.getD v none with
                  | none => (acc.1.set! v (some nd), acc.2.set! v (some u))
                  | some old => if nd < old then
                      (acc.1.set! v (some nd), acc.2.set! v (some u)) else acc
                else acc) (gs, parent)
            loop fuel gs parent closed
    loop (g.n + 1) initG (Array.replicate g.n none) (Array.replicate g.n false)

/-- A* 最短路徑長度；不可達回 `none`。 -/
def astarPathLength (g : Graph) (s t : Nat) (heuristic : Nat → Float := fun _ => 0.0) :
    Option Float :=
  astarPath g s t heuristic |>.map (·.2)

/-! ## 最大流（maximum_flow / maximum_flow_value）

networkx 對應：`nx.maximum_flow(G, s, t)`。
Edmonds–Karp 演算法（BFS 增廣路徑）：
- 容量矩陣：平行邊合計；無向圖每條邊雙向各給容量（最大流值等價）
- 殘餘網路反覆找增廣路徑，直到無路可走；最小割 = 最大流（max-flow min-cut）
- 回傳 `flow[u][v]` 為 u→v 的淨流量（skew symmetry：f(u,v) = −f(v,u)）
- 負容量會回傳錯誤；權重非容量語意時由使用者自行把 `weight` 當 `capacity`
-/

structure FlowResult where
  /-- 最大流值 -/
  value : Float
  /-- 淨流量矩陣（skew symmetry：f(u,v) = −f(v,u)；
      負值表示實際流向為 v→u，滿足每個中繼點的守恆律） -/
  flow : Array (Array Float)
deriving Repr

/-- 最大流（Edmonds–Karp）。`s == t` 或負容量回傳錯誤。 -/
def maximumFlow (g : Graph) (s t : Nat) (maxAug : Nat := 100000) :
    Except String FlowResult := do
  unless s < g.n && t < g.n do
    throw s!"maximumFlow：節點需在 0..{g.n - 1}（s={s}, t={t}）"
  unless s != t do
    throw "maximumFlow：source 與 target 不可相同"
  -- 容量矩陣：平行邊合計；檢查負容量
  let mut cap := Array.replicate g.n (Array.replicate g.n 0.0)
  for u in [0:g.n] do
    for (v, w) in g.adjOf u do
      if v < g.n then
        if w < 0.0 then throw s!"maximumFlow：邊 {u}→{v} 有負容量 {w}"
        cap := cap.set! u ((cap[u]!).set! v ((cap[u]![v]!) + w))
  -- Edmonds–Karp：反覆以 BFS 在殘餘網路上找增廣路徑
  let mut res := cap
  let mut f := Array.replicate g.n (Array.replicate g.n 0.0)
  let mut total := 0.0
  let mut aug := 0
  let mut done := false
  let eps := 1.0e-12
  while !done && aug < maxAug do
    -- BFS：從 s 在殘餘網路上找可達性，記 parent
    let mut parent : Array (Option Nat) := Array.replicate g.n none
    let mut visited : Array Bool := Array.replicate g.n false
    parent := parent.set! s (some s)
    visited := visited.set! s true
    let mut queue := #[s]
    let mut qi := 0
    let mut found := false
    while qi < queue.size && !found do
      let u := queue[qi]!
      qi := qi + 1
      for v in [0:g.n] do
        if !visited[v]! && res[u]![v]! > eps then
          visited := visited.set! v true
          parent := parent.set! v (some u)
          if v == t then found := true
          queue := queue.push v
    if !found then
      done := true
    else
      -- 求瓶頸
      let mut bottleneck := 1.0e18
      let mut v := t
      while v != s do
        let u := (parent[v]!).getD s
        bottleneck := min bottleneck (res[u]![v]!)
        v := u
      -- 沿路更新殘餘與淨流量（skew symmetry）
      v := t
      while v != s do
        let u := (parent[v]!).getD s
        res := res.set! u ((res[u]!).set! v (res[u]![v]! - bottleneck))
        res := res.set! v ((res[v]!).set! u (res[v]![u]! + bottleneck))
        f := f.set! u ((f[u]!).set! v (f[u]![v]! + bottleneck))
        f := f.set! v ((f[v]!).set! u (f[v]![u]! - bottleneck))
        v := u
      total := total + bottleneck
      aug := aug + 1
  pure { value := total, flow := f }

/-- 最大流值（只要數值）。 -/
def maximumFlowValue (g : Graph) (s t : Nat) (maxAug : Nat := 100000) :
    Except String Float :=
  maximumFlow g s t maxAug |>.map (·.value)

/-! ## 連通分量與 SCC -/

private def flood (adj : Array (Array (Nat × Float))) (n : Nat) (s : Nat)
    (visited : Array Bool) : Array Nat × Array Bool :=
  -- 以 stack 做 DFS 淹沒；fuel = n + 邊數上界以 n*n 保守估計（平行邊除外取 adj 總長）
  let total := adj.foldl (fun acc row => acc + row.size) 0
  let rec loop : Nat → List Nat → Array Bool → Array Nat → Array Nat × Array Bool
    | 0, _, vis, comp => (comp, vis)
    | _fuel + 1, [], vis, comp => (comp, vis)
    | fuel + 1, u :: rest, vis, comp =>
      let nbrs := (adj[u]?).getD #[]
      let (stack, vis, comp) := nbrs.foldl
        (fun (acc : List Nat × Array Bool × Array Nat) e =>
          let v := e.1
          if v < n && !(acc.2.1.getD v false) then
            (v :: acc.1, acc.2.1.set! v true, acc.2.2.push v)
          else acc) (rest, vis, comp)
      loop fuel stack vis comp
  loop (total + n + 1) [s] (visited.set! s true) #[s]

/-- 連通分量。有向圖以弱連通（忽略方向）計算，同 networkx
    `weakly_connected_components`。分量內為發現順序。 -/
def connectedComponents (g : Graph) : Array (Array Nat) :=
  let weakAdj := if g.directed then
      (Array.range g.n).map fun u => g.adjOf u ++ g.reverse.adjOf u
    else g.adj
  let init : Array (Array Nat) × Array Bool := (#[], Array.replicate g.n false)
  let fin := (Array.range g.n).foldl (fun (acc : Array (Array Nat) × Array Bool) s =>
    if acc.2.getD s false then acc
    else
      let (comp, vis) := flood weakAdj g.n s acc.2
      (acc.1.push comp, vis)) init
  fin.1

/-- 強連通分量（Kosaraju）。無向圖結果同連通分量。 -/
def stronglyConnectedComponents (g : Graph) : Array (Array Nat) :=
  if !g.directed then g.connectedComponents
  else
    let finish := g.dfsFinishOrder
    let radj := g.reverse.adj
    let init : Array (Array Nat) × Array Bool := (#[], Array.replicate g.n false)
    let fin := finish.reverse.foldl (fun (acc : Array (Array Nat) × Array Bool) s =>
      if acc.2.getD s false then acc
      else
        let (comp, vis) := flood radj g.n s acc.2
        (acc.1.push comp, vis)) init
    fin.1

/-! ## 拓撲排序 -/

/-- 拓撲排序（Kahn）。無向圖或有環回 `Except.error`。
    零入度節點依編號順序取出，結果確定。 -/
def topologicalSort (g : Graph) : Except String (Array Nat) :=
  if !g.directed then .error "topologicalSort 需要有向圖"
  else
    let indeg0 := (Array.range g.n).foldl (fun acc u =>
      (g.adjOf u).foldl (fun acc e =>
        if e.1 < g.n then acc.set! e.1 (acc.getD e.1 0 + 1) else acc) acc)
      (Array.replicate g.n 0)
    let queue0 := (Array.range g.n).filter fun u => indeg0.getD u 0 == 0
    let rec loop : Nat → Array Nat → Array Nat → Array Nat → Array Nat
      | 0, _, _, result => result
      | fuel + 1, queue, indeg, result =>
        match queue[0]? with
        | none => result
        | some u =>
          let queue := queue.extract 1 queue.size
          let (queue, indeg) := (g.adjOf u).foldl
            (fun (acc : Array Nat × Array Nat) e =>
              let v := e.1
              if v < g.n then
                let d := acc.2.getD v 0 - 1
                let indeg := acc.2.set! v d
                if d == 0 then (acc.1.push v, indeg) else (acc.1, indeg)
              else acc) (queue, indeg)
          loop fuel queue indeg (result.push u)
    let result := loop (g.n + 1) queue0 indeg0 #[]
    if result.size == g.n then .ok result
    else .error "圖中有環，無法拓撲排序"

def isDAG (g : Graph) : Bool :=
  g.directed && (match g.topologicalSort with | .ok _ => true | .error _ => false)

/-- 是否有環。有向：拓撲排序失敗；無向：邊數 > n - 分量數
    （平行邊與自環亦計為環）。 -/
def hasCycle (g : Graph) : Bool :=
  if g.directed then !g.isDAG
  else g.numberOfEdges > g.n - g.connectedComponents.size

/-! ## PageRank -/

/-- PageRank（冪迭代，加權轉移，dangling 均勻重分配，同 networkx 預設語意）。
    `tol` 為 L1 誤差門檻。回傳值總和為 1（浮點誤差內）。 -/
def pageRank (g : Graph) (damping : Float := 0.85) (tol : Float := 1e-10)
    (maxIter : Nat := 1000) : Array Float :=
  if g.n == 0 then #[]
  else
    let n := g.n
    let outW : Array Float := (Array.range n).map fun u =>
      (g.adjOf u).foldl (fun acc e => acc + e.2) 0.0
    let init := Array.replicate n (1.0 / n.toFloat)
    let rec loop : Nat → Array Float → Array Float
      | 0, rank => rank
      | fuel + 1, rank =>
        let dangling := (Array.range n).foldl (fun acc u =>
          if outW.getD u 0.0 == 0.0 then acc + rank.getD u 0.0 else acc) 0.0
        let base := (1.0 - damping) / n.toFloat + damping * dangling / n.toFloat
        let next0 := Array.replicate n base
        let next := (Array.range n).foldl (fun acc u =>
          let ow := outW.getD u 0.0
          if ow == 0.0 then acc
          else (g.adjOf u).foldl (fun acc e =>
            if e.1 < n then
              acc.set! e.1 (acc.getD e.1 0.0 + damping * rank.getD u 0.0 * e.2 / ow)
            else acc) acc) next0
        let err := (Array.range n).foldl (fun acc i =>
          acc + Float.abs (next.getD i 0.0 - rank.getD i 0.0)) 0.0
        if err < tol then next else loop fuel next
    loop maxIter init

/-! ## 最小生成樹（Kruskal） -/

structure MstResult where
  edges : Array (Nat × Nat × Float)
  totalWeight : Float
deriving Repr

private def ufFind (parent : Array Nat) : Nat → Nat → Nat
  | 0, x => x
  | fuel + 1, x =>
    let p := parent.getD x x
    if p == x then x else ufFind parent fuel p

/-- 最小生成樹（Kruskal + union-find）。圖不連通時回最小生成森林。
    有向圖把邊當無向處理。權重相同時以 (u, v) 字典序決定，結果確定。 -/
def minimumSpanningTree (g : Graph) : MstResult :=
  let sorted := g.edges.qsort fun a b =>
    if a.2.2 != b.2.2 then a.2.2 < b.2.2
    else if a.1 != b.1 then a.1 < b.1
    else a.2.1 < b.2.1
  let init : Array Nat × Array (Nat × Nat × Float) × Float :=
    (Array.range g.n, #[], 0.0)
  let fin := sorted.foldl (fun (acc : Array Nat × Array (Nat × Nat × Float) × Float) e =>
    let ru := ufFind acc.1 (g.n + 1) e.1
    let rv := ufFind acc.1 (g.n + 1) e.2.1
    if ru == rv then acc
    else (acc.1.set! ru rv, acc.2.1.push e, acc.2.2 + e.2.2)) init
  { edges := fin.2.1, totalWeight := fin.2.2 }

end Graph
