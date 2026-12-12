# 第 10 章：圖演算法（`sci/graph/`）

> **對應 Python 套件**：networkx。函數命名與語意盡量對齊 networkx
> （鄰接順序 = 邊插入順序、BFS 造訪順序、PageRank 加權轉移等），
> 結果可重現、可和 networkx 對照。
>
> **學完能做什麼**：建圖（有向／無向、加權），跑 BFS／DFS、最短路徑
> （Dijkstra）、連通分量、強連通分量（SCC）、拓撲排序、PageRank、
> 最小生成樹（MST）。

> **建置**：`sci/graph/` 已接進 `lakefile.lean`（`lean_lib Graph`），
> 在 leanai 根目錄 `lake build Graph` 後即可 `import Graph`。
> 測試在 `sci/graph/tests/GraphCheck.lean`（50 項），範例在
> `sci/graph/examples/GraphDemo.lean`：
>
> ```bash
> lake build Graph
> lake env lean --run sci/graph/tests/GraphCheck.lean
> lake env lean --run sci/graph/examples/GraphDemo.lean
> ```

## 核心概念：節點是編號，邊是清單

直覺：圖就是「點 + 連線」。leanai 的設計刻意簡單：

- **節點是 `Nat` 編號** `0 .. n-1`（陣列索引，方便也方便證明）。
  想要名字（城市名、人名），在外層用 `Array String` 對照即可，
  核心不綁標籤型別——`GraphDemo.lean` 就是這樣把 0..7 對到台灣城市。
- **邊帶權重**（`Float`），存成鄰接表：每個節點一份「(鄰居, 權重)」清單。
  無向圖每條邊雙向各存一份（自環只存一份）。
- **所有操作都是純函數**：`addEdge` 回傳新圖，舊圖不變。
  端點超出範圍的邊在建構時被忽略（不丟例外）。
- **鄰接順序 = 插入順序**（同 networkx），所以 BFS／DFS 的造訪順序
  是確定的，寫測試、對答案都方便。

## 10.1 建圖

最常用的入口是 `Graph.ofEdges`：給節點數、是否有向、邊清單
`(起點, 終點, 權重)`。無權重版是 `Graph.ofUnweightedEdges`（權重皆 1）。
也可以從 `Graph.empty n` 開始，用 `addNode`／`addEdge` 一步步加。

```lean
import Graph
open Graph

-- 5 個節點的無向加權圖
let g := Graph.ofEdges 5 false
  #[(0,1,1.0), (0,2,4.0), (1,2,2.0), (1,3,5.0), (2,3,1.0), (3,4,3.0)]

-- 有向無權重圖（例如課程先修關係）
let dag := Graph.ofUnweightedEdges 4 true #[(0,1), (0,2), (1,3), (2,3)]
```

`ofEdges` 的第二個參數 `directed`：`false` 無向、`true` 有向。
基本查詢：`g.numberOfNodes`、`g.numberOfEdges`、`g.neighbors 0`、
`g.degree 0`、`g.inDegree 0`、`g.hasEdge 0 1`、`g.edgeWeight? 0 1`、
`g.edges`、`g.density`。

## 10.2 遍歷：BFS 與 DFS

直覺：BFS（廣度優先）像水波一圈圈擴散，先看完所有「距離 1 步」的鄰居，
再看「距離 2 步」的——所以它順便算出**邊數最少**的路徑。
DFS（深度優先）則是一條路走到底再回頭，適合探索結構、找環。

```lean
let bfsR := g.bfs 0
-- bfsR.order  : 造訪順序 #[0, 1, 2, 3, 4]
-- bfsR.dist   : 距起點邊數 #[some 0, some 1, some 1, some 2, some 3]
-- bfsR.parent : BFS 樹的父節點（還原路徑用）
g.dfs 0                        -- DFS 前序 #[0, 1, 2, 3, 4]
g.shortestPathUnweighted 0 4   -- some #[0, 1, 3, 4]（邊數最少）
```

不可達的節點在 `dist` 裡是 `none`，`shortestPathUnweighted` 回 `none`；
起點超出範圍時 `bfs` 回空結果、`dfs` 回 `#[]`。全圖版 DFS 是 `g.dfsAll`
（依編號逐一啟動未造訪者，斷開的圖也走得完）。

## 10.3 最短路徑：Dijkstra

邊有權重（距離、時間、成本）時，BFS 的「步數最少」就不對了，
要用 Dijkstra：永遠先擴展目前已知距離最小的節點。
**前提：權重非負**（負權重結果未定義；先用 `g.hasNegativeEdge` 檢查）。

```lean
(g.dijkstra 0).dist    -- #[some 0, some 1, some 3, some 4, some 7]
g.shortestPath 0 4     -- some (#[0, 1, 2, 3, 4], 7.0)
```

注意路徑 `0→1→2→3→4`（1+2+1+3=7）比 BFS 的 `0→1→3→4`
步數多、但總權重小（1+5+3=9）。這正是兩種「最短」的差別。

## 10.4 結構：連通分量、SCC、拓撲排序

- **連通分量** `g.connectedComponents`：圖分成幾塊互不相連的島。
  有向圖以弱連通（忽略方向）計算，同 networkx 的
  `weakly_connected_components`。
- **強連通分量** `g.stronglyConnectedComponents`（Kosaraju）：
  有向圖裡「彼此走得到」的最大集合。無向圖結果同連通分量。
- **拓撲排序** `g.topologicalSort`：把有向無環圖（DAG）排成
  「先修課在前」的順序。無向圖或有環時回 `Except.error` 訊息，
  不會默默給錯順序。`g.isDAG`、`g.hasCycle` 是對應的布林檢查。

```lean
dag.topologicalSort
-- Except.ok #[0, 1, 2, 3]

(Graph.ofUnweightedEdges 4 true #[(0,1), (1,2), (2,0), (2,3)]).stronglyConnectedComponents
-- #[#[0, 2, 1], #[3]]   （0,1,2 互通成一圈；3 只有入邊）
```

## 10.5 PageRank 與最小生成樹

**PageRank** 的直覺：一個節點重要，是因為重要的節點連向它。
迭代地把每個節點的「重要性」沿出邊（依權重比例）分給鄰居，
加上阻尼係數（預設 0.85）與 dangling 節點（無出邊）的均勻重分配，
收斂後總和為 1。同 networkx `pagerank` 預設語意（`weight='weight'`）。

**最小生成樹**（Kruskal）：用最便宜的邊把所有節點連起來、不成環。
圖不連通時回最小生成森林；有向圖把邊當無向處理（networkx 要求無向圖，
此處寬容處理）。

```lean
g.pageRank
-- #[0.160447, 0.239866, 0.216097, 0.275524, 0.108065]（節點 3 最高）

let mst := g.minimumSpanningTree
-- mst.edges       = #[(0,1,1.0), (2,3,1.0), (1,2,2.0), (3,4,3.0)]
-- mst.totalWeight = 7.0
```

## 10.6 完整範例

把上面拼成一個可執行程式（輸出為實際執行結果）：

```lean
import Graph
open Graph

def main : IO Unit := do
  let g := Graph.ofEdges 5 false
    #[(0,1,1.0), (0,2,4.0), (1,2,2.0), (1,3,5.0), (2,3,1.0), (3,4,3.0)]
  IO.println s!"nodes={g.numberOfNodes} edges={g.numberOfEdges}"
  IO.println s!"BFS: {(g.bfs 0).order}"
  IO.println s!"DFS: {g.dfs 0}"
  IO.println s!"dist: {(g.dijkstra 0).dist}"
  IO.println s!"path 0->4: {g.shortestPath 0 4}"
  IO.println s!"components: {g.connectedComponents}"
  let dag := Graph.ofUnweightedEdges 4 true #[(0,1), (0,2), (1,3), (2,3)]
  IO.println s!"topo: {dag.topologicalSort}"
  IO.println s!"pagerank: {g.pageRank}"
  let mst := g.minimumSpanningTree
  IO.println s!"mst total={mst.totalWeight}"
```

預期輸出：

```
nodes=5 edges=6
BFS: #[0, 1, 2, 3, 4]
DFS: #[0, 1, 2, 3, 4]
dist: #[(some 0.000000), (some 1.000000), (some 3.000000), (some 4.000000), (some 7.000000)]
path 0->4: (some (#[0, 1, 2, 3, 4], 7.000000))
components: #[#[0, 1, 2, 3, 4]]
topo: ok: #[0, 1, 2, 3]
pagerank: #[0.160447, 0.239866, 0.216097, 0.275524, 0.108065]
mst total=7.000000
```

更大一點的例子見 `sci/graph/examples/GraphDemo.lean`：8 個台灣城市的距離圖，
跑 BFS、Dijkstra（台北→高雄最短路徑）、PageRank 排名、MST，
並用 RPlot 畫圓形佈局 SVG（`sci/graph/examples/graph.svg`）。

另外 `sci/graph/Graph/Proofs.lean` 有一條真定理：**BFS 造訪順序中的每個節點，
都真的從起點可達**（`Graph.bfs_order_reachable`），無 `sorry`、
只依賴 Lean 標準公理。這是「用 Lean 寫演算法」和 Python 最不一樣的地方：
演算法可以附證明。

## 常用 API 表

| 用途 | API | 說明 |
|---|---|---|
| 建圖 | `Graph.ofEdges n directed edges` | 邊 `(u, v, w)`；`ofUnweightedEdges` 權重皆 1 |
| 增刪 | `Graph.empty n`、`g.addNode`、`g.addEdge u v (w := 1.0)` | 純函數；越界邊忽略 |
| 基本查詢 | `numberOfNodes/Edges`、`neighbors`、`degree/inDegree`、`hasEdge`、`edgeWeight?`、`edges`、`density` | |
| BFS | `g.bfs s` → `.order/.dist/.parent` | 不可達 `dist = none` |
| DFS | `g.dfs s`、`g.dfsAll` | 前序；鄰接順序 = 插入順序 |
| 無權最短路徑 | `g.shortestPathUnweighted s t` | `Option (Array Nat)` |
| Dijkstra | `g.dijkstra s` → `.dist/.parent`；`g.shortestPath s t` | 權重須非負；先查 `g.hasNegativeEdge` |
| 連通分量 | `g.connectedComponents` | 有向圖為弱連通 |
| 強連通分量 | `g.stronglyConnectedComponents` | Kosaraju |
| 拓撲排序 | `g.topologicalSort`、`g.isDAG`、`g.hasCycle` | 有環／無向回 `Except.error` |
| PageRank | `g.pageRank (damping := 0.85)` | 加權轉移，總和 1 |
| 最小生成樹 | `g.minimumSpanningTree` → `.edges/.totalWeight` | Kruskal；不連通回森林 |
| 反向圖 | `g.reverse` | 無向圖回傳自身 |

## 練習

1. **城市圖**：跑 `GraphDemo.lean`，然後把台北—花蓮的邊權重改小，
   觀察 Dijkstra 距離與 MST 如何變。提示：標籤對照在 `labels` 陣列。
2. **找環**：建一個有向圖 `0→1→2→0`，分別看 `topologicalSort`、
   `isDAG`、`hasCycle`、`stronglyConnectedComponents` 的結果。
   提示：拓撲排序失敗的訊息會告訴你原因。
3. **PageRank 直覺**：建星形圖（中心 0 連向 1、2、3 的有向邊，
   再加 1、2、3 各一條回 0 的邊），看誰的 PageRank 最高；
   拿掉回邊再看一次。提示：dangling 節點會均勻重分配。

## 下一步

- 上一章：[09-db.md](09-db.md)
- 下一章：[11-world.md](11-world.md)——強化學習環境與 PPO
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
