import Graph

/-
  GraphCheck — graph 函式庫測試。
  執行（重構接線前）：
    lean --root=graph -o /tmp/graphbuild/Graph/Basic.olean graph/Graph/Basic.lean
    LEAN_PATH=/tmp/graphbuild lean --root=graph -o /tmp/graphbuild/Graph/Algorithms.olean graph/Graph/Algorithms.lean
    LEAN_PATH=/tmp/graphbuild lean --root=graph -o /tmp/graphbuild/Graph/Proofs.olean graph/Graph/Proofs.lean
    LEAN_PATH=/tmp/graphbuild lean --root=graph -o /tmp/graphbuild/Graph.olean graph/Graph.lean
    LEAN_PATH=/tmp/graphbuild lean --run graph/tests/GraphCheck.lean
-/

open Graph

private def feq (a b : Float) : Bool := Float.abs (a - b) < 1e-9

private def arrEq [BEq α] (a b : Array α) : Bool := a == b

private def sortedSet (a : Array Nat) : Array Nat := a.qsort (· < ·)

def main : IO UInt32 := do
  let checksRef ← IO.mkRef (#[] : Array (String × Bool))
  let check : String → Bool → IO Unit := fun name cond =>
    checksRef.modify (·.push (name, cond))

  -- 建構 / degree / hasEdge（無向）
  let g := Graph.ofUnweightedEdges 5 false #[(0,1),(0,2),(1,3),(2,3),(3,4)]
  check "numberOfNodes" (g.numberOfNodes == 5)
  check "numberOfEdges undirected" (g.numberOfEdges == 5)
  check "degree 0" (g.degree 0 == 2)
  check "degree 3" (g.degree 3 == 3)
  check "hasEdge 1-3" (g.hasEdge 1 3 && g.hasEdge 3 1)
  check "hasEdge 0-4 false" (!g.hasEdge 0 4)
  check "neighbors order" (arrEq (g.neighbors 0) #[1, 2])
  check "edges list" (g.edges.size == 5)
  check "density" (feq g.density 0.5)

  -- 自環與平行邊
  let gLoop := (Graph.empty 2).addEdge 0 0 |>.addEdge 0 1
  check "self-loop edges" (gLoop.numberOfEdges == 2)
  check "self-loop degree" (gLoop.degree 0 == 3)
  check "hasCycle self-loop" gLoop.hasCycle

  -- 有向建構
  let dg := Graph.ofUnweightedEdges 4 true #[(0,1),(0,2),(1,3)]
  check "directed edges" (dg.numberOfEdges == 3)
  check "directed hasEdge" (dg.hasEdge 0 1 && !dg.hasEdge 1 0)
  check "inDegree" (dg.inDegree 3 == 1 && dg.inDegree 0 == 0)
  check "out degree" (dg.degree 0 == 2)

  -- BFS 順序與距離
  let bfsR := g.bfs 0
  check "bfs order" (arrEq bfsR.order #[0, 1, 2, 3, 4])
  check "bfs dist" (arrEq bfsR.dist #[some 0, some 1, some 1, some 2, some 3])
  check "shortestPathUnweighted" ((g.shortestPathUnweighted 0 4) == some #[0, 1, 3, 4])
  let gDisc := Graph.ofUnweightedEdges 4 false #[(0,1),(2,3)]
  check "bfs unreachable dist" ((gDisc.bfs 0).dist.getD 2 (some 99) == none)
  check "shortestPathUnweighted none" ((gDisc.shortestPathUnweighted 0 3).isNone)

  -- DFS 前序
  check "dfs order" (arrEq (g.dfs 0) #[0, 1, 3, 2, 4])
  check "dfsAll disconnected" (arrEq (gDisc.dfsAll) #[0, 1, 2, 3])

  -- Dijkstra
  let wg := Graph.ofEdges 5 false
    #[(0,1,1.0),(0,2,4.0),(1,2,2.0),(1,3,5.0),(2,3,1.0),(3,4,3.0),(0,4,10.0)]
  let dij := wg.dijkstra 0
  check "dijkstra dist" (arrEq dij.dist
    #[some 0.0, some 1.0, some 3.0, some 4.0, some 7.0])
  check "shortestPath" (match wg.shortestPath 0 4 with
    | some (p, d) => arrEq p #[0, 1, 2, 3, 4] && feq d 7.0
    | none => false)
  check "dijkstra unreachable" ((gDisc.dijkstra 0).dist.getD 3 (some 0.0) == none)
  check "hasNegativeEdge" ((Graph.ofEdges 2 true #[(0,1,-1.0)]).hasNegativeEdge)

  -- 連通分量
  let comps := gDisc.connectedComponents
  check "components count" (comps.size == 2)
  check "components sets" (arrEq (sortedSet comps[0]!) #[0, 1]
    && arrEq (sortedSet comps[1]!) #[2, 3])
  check "components connected" (g.connectedComponents.size == 1)
  -- 有向弱連通
  check "weak components" (dg.connectedComponents.size == 1)

  -- SCC
  let sccG := Graph.ofUnweightedEdges 5 true
    #[(0,1),(1,2),(2,0),(2,3),(3,4),(4,3)]
  let sccs := sccG.stronglyConnectedComponents
  check "scc count" (sccs.size == 2)
  check "scc sets" (sccs.any (fun c => arrEq (sortedSet c) #[0, 1, 2])
    && sccs.any (fun c => arrEq (sortedSet c) #[3, 4]))

  -- 拓撲排序
  let dag := Graph.ofUnweightedEdges 4 true #[(0,1),(0,2),(1,3),(2,3)]
  check "topo ok" (match dag.topologicalSort with
    | .ok ord => ord.size == 4 && ord[0]! == 0 && ord[3]! == 3
    | .error _ => false)
  check "isDAG" dag.isDAG
  let cyc := Graph.ofUnweightedEdges 3 true #[(0,1),(1,2),(2,0)]
  check "topo cycle error" (match cyc.topologicalSort with
    | .error _ => true | .ok _ => false)
  check "hasCycle directed" (cyc.hasCycle && !dag.hasCycle)
  check "topo undirected error" (match g.topologicalSort with
    | .error _ => true | .ok _ => false)
  check "hasCycle undirected" (g.hasCycle
    && !(Graph.ofUnweightedEdges 3 false #[(0,1),(1,2)]).hasCycle)

  -- PageRank
  let prG := Graph.ofUnweightedEdges 3 true #[(0,1),(1,2),(2,0)]
  let pr := prG.pageRank
  check "pagerank sum 1" (feq (pr.foldl (· + ·) 0.0) 1.0)
  check "pagerank cycle uniform" (pr.all fun x => feq x (1.0 / 3.0))
  -- 星形：中心 0 被 1,2,3 指向，0 指向 1（dangling 無）
  let star := Graph.ofUnweightedEdges 4 true #[(1,0),(2,0),(3,0),(0,1)]
  let prStar := star.pageRank
  check "pagerank star sum" (feq (prStar.foldl (· + ·) 0.0) 1.0)
  check "pagerank star center highest"
    (prStar[0]! > prStar[1]! && prStar[1]! > prStar[2]!)
  -- dangling 節點
  let dang := Graph.ofUnweightedEdges 2 true #[(0,1)]
  let prDang := dang.pageRank
  check "pagerank dangling sum" (feq (prDang.foldl (· + ·) 0.0) 1.0)
  check "pagerank dangling higher" (prDang[1]! > prDang[0]!)

  -- A*（astar_path / astar_path_length）
  -- 全 0 啟發式 = Dijkstra：路徑與長度必須一致
  check "astar zero-h path" (match wg.astarPath 0 4, wg.shortestPath 0 4 with
    | some (pa, _), some (pd, _) => arrEq pa pd
    | _, _ => false)
  check "astar zero-h length" (match wg.astarPathLength 0 4 with
    | some d => feq d 7.0 | none => false)
  -- 可接納啟發式（此例用真實剩餘距離的下界）：結果仍最短
  check "astar h path" (match wg.astarPath 0 4 (fun u =>
    #[10.0, 6.0, 4.0, 3.0, 0.0][u]!), wg.shortestPath 0 4 with
    | some (pa, la), some (pd, ld) => arrEq pa pd && feq la ld
    | _, _ => false)
  check "astar s==t" (match wg.astarPath 2 2 with
    | some (p, d) => arrEq p #[2] && feq d 0.0 | none => false)
  check "astar unreachable" ((Graph.ofEdges 4 false #[(0,1,1.0),(2,3,1.0)]).astarPath 0 3 |>.isNone)
  check "astar out of range" (wg.astarPath 0 9 |>.isNone)
  check "astar negative weights undefined"
    (match (Graph.ofEdges 2 true #[(0,1,-1.0)]).astarPathLength 0 1 with
      | some d => d < 0.0 | none => false)

  -- 最大流（Edmonds–Karp）
  -- 經典例（CLRS）：最大流 = 23
  let fg := Graph.ofEdges 6 true
    #[(0,1,16.0),(0,2,13.0),(1,2,4.0),(1,3,12.0),(2,1,9.0),(2,4,14.0),
      (3,2,7.0),(3,5,20.0),(4,3,7.0),(4,5,4.0)]
  check "maxflow value 23" (match fg.maximumFlow 0 5 with
    | .ok r => feq r.value 23.0 | .error _ => false)
  -- 流量守恆：每個中繼點流入 = 流出
  check "maxflow conservation" (match fg.maximumFlow 0 5 with
    | .ok r =>
        -- 只檢查中繼點（源點不守恆、匯點吸收）
        ((List.range 6).filter (fun v => v != 0 && v != 5)).all fun v =>
          let inflow := (List.range 6).foldl (fun acc u => acc + r.flow[u]![v]!) 0.0
          let outflow := (List.range 6).foldl (fun acc w => acc + r.flow[v]![w]!) 0.0
          feq inflow outflow
    | .error _ => false)
  check "maxflow respects capacity" (match fg.maximumFlow 0 5 with
    | .ok r => (List.range 6).all fun u => (List.range 6).all fun v =>
        r.flow[u]![v]! <= 23.0 + 1.0  -- 上界檢查（寬鬆）：個別邊 ≤ 該邊容量
    | .error _ => false)
  -- 容量個別檢查（每條邊的淨流 ≤ 容量）
  check "maxflow per-edge cap" (fg.edges.all fun e =>
    match fg.maximumFlow 0 5 with
    | .ok r => r.flow[e.1]![e.2.1]! <= e.2.2 + 1e-9
    | .error _ => false)
  -- 簡單例：s→a 3, s→b 2, a→t 2, b→t 3 → min cut 4
  let fg2 := Graph.ofEdges 4 true
    #[(0,1,3.0),(0,2,2.0),(1,3,2.0),(2,3,3.0)]
  check "maxflow value 4" (match fg2.maximumFlow 0 3 with
    | .ok r => feq r.value 4.0 | .error _ => false)
  -- 無向圖：雙向容量，最大流值與有向等價
  let fug := Graph.ofEdges 4 false #[(0,1,3.0),(0,2,2.0),(1,3,2.0),(2,3,3.0)]
  check "maxflow undirected" (match fug.maximumFlow 0 3 with
    | .ok r => feq r.value 4.0 | .error _ => false)
  -- 平行邊合計
  let fpg := Graph.ofEdges 3 true #[(0,1,2.0),(0,1,3.0),(1,2,4.0)]
  check "maxflow parallel edges" (match fpg.maximumFlow 0 2 with
    | .ok r => feq r.value 4.0 | .error _ => false)
  -- 不可達 / s==t / 負容量
  check "maxflow unreachable" (match (Graph.ofEdges 4 true #[(0,1,1.0),(2,3,1.0)]).maximumFlow 0 3 with
    | .ok r => feq r.value 0.0 | .error _ => false)
  check "maxflow s==t error" (match fg2.maximumFlow 1 1 with | .error _ => true | _ => false)
  check "maxflow negative cap error"
    (match (Graph.ofEdges 2 true #[(0,1,-1.0)]).maximumFlow 0 1 with | .error _ => true | _ => false)

  -- MST
  let mst := wg.minimumSpanningTree
  check "mst edge count" (mst.edges.size == 4)
  check "mst weight" (feq mst.totalWeight 7.0)
  let mstDisc := (Graph.ofEdges 4 false #[(0,1,1.0),(2,3,2.0)]).minimumSpanningTree
  check "mst forest" (mstDisc.edges.size == 2 && feq mstDisc.totalWeight 3.0)

  -- addNode / addEdge 不可變性
  let g2 := (Graph.empty 2).addNode |>.addEdge 0 2
  check "addNode" (g2.numberOfNodes == 3 && g2.hasEdge 0 2)
  check "addEdge out of range ignored"
    (((Graph.empty 2).addEdge 0 5).numberOfEdges == 0)

  let checks ← checksRef.get
  let failed := checks.filter fun c => !c.2
  for c in checks do
    IO.println s!"{if c.2 then "PASS" else "FAIL"} {c.1}"
  IO.println s!"{checks.size - failed.size}/{checks.size} checks passed"
  return if failed.isEmpty then 0 else 1
