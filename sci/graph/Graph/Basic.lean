/-
  Graph.Basic — 圖的基本型別與建構（networkx 風格）。

  設計：
  - 節點是 Nat 編號 0 .. n-1（陣列索引、方便證明）；標籤由使用者在外層
    以 `Array String` 對照即可，核心不綁標籤型別。
  - 加權鄰接表 `adj : Array (Array (Nat × Float))`；無向圖雙向儲存
    （自環只存一份）。
  - 鄰接順序 = 邊插入順序（同 networkx），BFS/DFS 順序可重現、可對照。
  - 所有操作皆為純函數、回傳新圖；端點超出範圍的邊在建構時被忽略
    （不丟例外），文件註明。
-/

/-- 加權圖：`n` 個節點（0 .. n-1），鄰接表存 (鄰居, 權重)。
    無向圖（`directed = false`）每條非自環邊雙向各存一份。 -/
structure Graph where
  n : Nat
  directed : Bool
  adj : Array (Array (Nat × Float))
deriving Repr

namespace Graph

/-- 空圖：`n` 個孤立節點。 -/
def empty (n : Nat) (directed : Bool := false) : Graph :=
  { n := n, directed := directed, adj := Array.replicate n #[] }

/-- 節點 `u` 的鄰接列（超出範圍回空陣列）。 -/
def adjOf (g : Graph) (u : Nat) : Array (Nat × Float) :=
  (g.adj[u]?).getD #[]

/-- 節點 `u` 的鄰接列（List 版，證明與演算法內部用）。 -/
def adjList (g : Graph) (u : Nat) : List (Nat × Float) :=
  (g.adjOf u).toList

/-- 新增一個孤立節點（編號為舊的 `n`）。 -/
def addNode (g : Graph) : Graph :=
  { g with n := g.n + 1, adj := g.adj.push #[] }

/-- 新增邊 `u → v`（權重 `w`）。無向圖同時加 `v → u`（自環只加一份）。
    端點超出 `0 .. n-1` 時原圖不變。平行邊允許（各存一份）。 -/
def addEdge (g : Graph) (u v : Nat) (w : Float := 1.0) : Graph :=
  if u < g.n && v < g.n then
    let adj1 := g.adj.set! u ((g.adjOf u).push (v, w))
    if g.directed || u == v then
      { g with adj := adj1 }
    else
      { g with adj := adj1.set! v ((adj1[v]?).getD #[] |>.push (u, w)) }
  else
    g

/-- 由邊清單建圖，鄰接順序即邊的給定順序。 -/
def ofEdges (n : Nat) (directed : Bool) (edges : Array (Nat × Nat × Float)) : Graph :=
  edges.foldl (fun g e => g.addEdge e.1 e.2.1 e.2.2) (empty n directed)

/-- 由無權重邊清單建圖（權重皆 1）。 -/
def ofUnweightedEdges (n : Nat) (directed : Bool) (edges : Array (Nat × Nat)) : Graph :=
  ofEdges n directed (edges.map fun e => (e.1, e.2, 1.0))

def numberOfNodes (g : Graph) : Nat := g.n

/-- 邊數。無向圖每條非自環邊只算一次，自環算一次。 -/
def numberOfEdges (g : Graph) : Nat :=
  if g.directed then
    g.adj.foldl (fun acc row => acc + row.size) 0
  else
    let total := g.adj.foldl (fun acc row => acc + row.size) 0
    let loops := (Array.range g.n).foldl
      (fun acc u => acc + (g.adjOf u).foldl (fun a e => if e.1 == u then a + 1 else a) 0) 0
    (total + loops) / 2

/-- 節點 `u` 的鄰居編號（插入順序，含平行邊重複）。 -/
def neighbors (g : Graph) (u : Nat) : Array Nat :=
  (g.adjOf u).map Prod.fst

/-- 出度（有向）/ 度數（無向，自環計 2，同 networkx）。 -/
def degree (g : Graph) (u : Nat) : Nat :=
  let row := g.adjOf u
  if g.directed then row.size
  else row.size + row.foldl (fun a e => if e.1 == u then a + 1 else a) 0

/-- 入度（無向圖等於 degree）。 -/
def inDegree (g : Graph) (u : Nat) : Nat :=
  if !g.directed then g.degree u
  else
    g.adj.foldl (fun acc row =>
      acc + row.foldl (fun a e => if e.1 == u then a + 1 else a) 0) 0

def hasEdge (g : Graph) (u v : Nat) : Bool :=
  (g.adjOf u).any fun e => e.1 == v

/-- 邊 `u → v` 的權重（平行邊取第一條）；不存在回 `none`。 -/
def edgeWeight? (g : Graph) (u v : Nat) : Option Float :=
  ((g.adjOf u).find? fun e => e.1 == v).map Prod.snd

/-- 全部邊。有向圖：鄰接表順序；無向圖：每條只列一次（`u < v` 或自環）。 -/
def edges (g : Graph) : Array (Nat × Nat × Float) :=
  (Array.range g.n).foldl (fun acc u =>
    (g.adjOf u).foldl (fun acc e =>
      if g.directed || u < e.1 || u == e.1 then acc.push (u, e.1, e.2) else acc) acc) #[]

/-- 反向圖（所有邊反向；無向圖回傳自身）。SCC / 弱連通內部用。 -/
def reverse (g : Graph) : Graph :=
  if !g.directed then g
  else ofEdges g.n true (g.edges.map fun e => (e.2.1, e.1, e.2.2))

/-- 是否有負權重邊（Dijkstra 前置檢查用）。 -/
def hasNegativeEdge (g : Graph) : Bool :=
  g.adj.any fun row => row.any fun e => e.2 < 0

/-- 密度：實際邊數 / 最大可能邊數（不含自環；n < 2 時為 0）。 -/
def density (g : Graph) : Float :=
  if g.n < 2 then 0
  else
    let m := g.numberOfEdges.toFloat
    let nn := g.n.toFloat
    if g.directed then m / (nn * (nn - 1)) else 2 * m / (nn * (nn - 1))

end Graph
