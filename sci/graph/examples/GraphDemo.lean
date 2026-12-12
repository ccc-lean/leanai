import Graph
import RPlot

/-
  GraphDemo — 加權圖範例：BFS / Dijkstra / PageRank / MST，
  並以 RPlot 畫圓形佈局 SVG。
  執行（重構接線前，於 leanai 根目錄）：
    LEAN_PATH=/tmp/graphbuild:$PWD/.lake/build/lib/lean \
      lean --run graph/examples/GraphDemo.lean
-/

open Graph

def labels : Array String :=
  #["Taipei", "Taoyuan", "Hsinchu", "Taichung", "Tainan", "Kaohsiung", "Yilan", "Hualien"]

def label (i : Nat) : String := labels.getD i (toString i)

def fmt (x : Float) : String :=
  -- 兩位小數，去尾零
  let r := Float.round (x * 100) / 100
  let s := toString r
  if s.contains '.' then
    let t := String.ofList (s.toList.reverse.dropWhile (· == '0')).reverse
    if t.endsWith "." then String.ofList t.toList.dropLast else t
  else s

def main : IO Unit := do
  -- 台灣城市距離圖（公里，概略）
  let g := Graph.ofEdges 8 false #[
    (0, 1, 40.0), (0, 6, 60.0), (1, 2, 40.0), (2, 3, 80.0),
    (3, 4, 140.0), (4, 5, 50.0), (0, 7, 170.0), (6, 7, 90.0),
    (3, 7, 180.0), (5, 7, 220.0), (0, 2, 75.0), (1, 6, 85.0)]
  IO.println s!"nodes={g.numberOfNodes} edges={g.numberOfEdges} density={fmt g.density}"
  IO.println s!"components: {g.connectedComponents.size}"

  let bfsR := g.bfs 0
  IO.println "BFS from Taipei:"
  IO.println ("  " ++ String.intercalate " -> " (bfsR.order.map label).toList)

  let dij := g.dijkstra 0
  IO.println "Dijkstra distances from Taipei (km):"
  for i in Array.range g.n do
    match dij.dist.getD i none with
    | some d => IO.println s!"  {label i}: {fmt d}"
    | none => IO.println s!"  {label i}: unreachable"
  match g.shortestPath 0 5 with
  | some (path, d) =>
    IO.println ("shortest Taipei -> Kaohsiung: "
      ++ String.intercalate " -> " (path.map label).toList ++ s!" = {fmt d} km")
  | none => IO.println "no path"

  let pr := g.pageRank
  let ranking := (Array.range g.n).qsort fun a b => pr.getD a 0 > pr.getD b 0
  IO.println "PageRank ranking:"
  for i in ranking do
    IO.println s!"  {label i}: {fmt (pr.getD i 0)}"

  let mst := g.minimumSpanningTree
  IO.println s!"MST total weight: {fmt mst.totalWeight} km, edges:"
  for e in mst.edges do
    IO.println s!"  {label e.1} - {label e.2.1}: {fmt e.2.2}"

  -- 圓形佈局 SVG（RPlot）
  let pi := 3.141592653589793
  let pos : Array (Float × Float) := (Array.range g.n).map fun i =>
    let a := 2 * pi * i.toFloat / g.n.toFloat
    (Float.cos a, Float.sin a)
  let xs := pos.map Prod.fst
  let ys := pos.map Prod.snd
  let mut plot := RPlot.plot xs ys (kind := "p") (main := "Taiwan cities graph")
    (xlim := some (-1.3, 1.3)) (ylim := some (-1.3, 1.3)) (col := "steelblue") (cex := 1.6)
  for e in g.edges do
    let (x0, y0) := pos.getD e.1 (0, 0)
    let (x1, y1) := pos.getD e.2.1 (0, 0)
    plot := RPlot.segments plot x0 y0 x1 y1 (col := "gray")
  plot := RPlot.points plot xs ys (col := "steelblue")
  for i in Array.range g.n do
    let (x, y) := pos.getD i (0, 0)
    plot := RPlot.text plot (x * 1.15) (y * 1.15) (label i)
  RPlot.savePlot plot "sci/graph/examples/graph.svg"
  IO.println "saved graph/examples/graph.svg"
