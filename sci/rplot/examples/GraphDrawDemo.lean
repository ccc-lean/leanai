import RPlot
import Graph

open RPlot
open Graph

/-! sci/rplot RPlot.Graph 示範：把 Graph 畫成 SVG（圓形/方格布局、
    有向/無向、權重標籤，以及與 maximumFlow 整合的「流量/容量」標註）。 -/

def main : IO Unit := do
  -- ── 1. 有向加權圖（CLRS 最大流例），圓形布局 ──
  let fg := Graph.ofEdges 6 true
    #[(0,1,16.0),(0,2,13.0),(1,2,4.0),(1,3,12.0),(2,1,9.0),(2,4,14.0),
      (3,2,7.0),(3,5,20.0),(4,3,7.0),(4,5,4.0)]
  let places := #["s", "v1", "v2", "v3", "v4", "t"]
  let pos := layoutCircle 6
  saveGraph fg pos "/tmp/graph_directed.svg"
    { labels := places, arrowCol := "darkslategray" }
    "Directed weighted graph (CLRS max-flow example)"
  IO.println "saved /tmp/graph_directed.svg"

  -- ── 2. 同一張圖加上最大流的「流量/容量」標註 ──
  match fg.maximumFlow 0 5 with
  | .ok r =>
    let mut flowPlot := graphPlot fg pos
      { labels := places, showWeights := false, arrowCol := "darkslategray" }
      s!"Max flow = {r.value} (Edmonds–Karp)"
    -- 在每條邊中點標上「流量/容量」
    for (u, v, cap) in fg.edges do
      if u != v then
        let (x0, y0) := pos[u]!
        let (x1, y1) := pos[v]!
        let mx := (x0 + x1) / 2
        let my := (y0 + y1) / 2 + 0.06
        let lab := s!"{fmtW r.flow[u]![v]!}/{fmtW cap}"
        let newPrims := flowPlot.prims.push (Prim.text mx my lab "darkred")
        flowPlot := { flowPlot with prims := newPrims }
    savePlot flowPlot "/tmp/graph_flow.svg"
    IO.println s!"saved /tmp/graph_flow.svg（max flow = {r.value}）"
  | .error e => IO.println s!"max flow error: {e}"

  -- ── 3. 無向圖（方格布局，自訂標籤）──
  let ug := Graph.ofEdges 6 false
    #[(0,1,4.0),(0,2,3.0),(1,3,2.0),(2,3,5.0),(2,4,6.0),(3,5,1.0),(4,5,3.0)]
  let names := #["Antwerp", "Bruges", "C-Mine", "Dinant", "Ghent", "Namur"]
  saveGraph ug (layoutGrid 6 3) "/tmp/graph_undirected.svg"
    { labels := names, nodeCol := "seagreen", showWeights := true }
    "Undirected graph (grid layout)"
  IO.println "saved /tmp/graph_undirected.svg"
