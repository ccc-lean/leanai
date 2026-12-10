import IRNN.Optim
import IRNN.Func
import IRNN.Conv

/-! # AlphaZero 框架（與遊戲無關，建構在 IRNN 之上）

仿照 AlphaZero（Silver et al., 2017）與 115a 的 `alphazero-connect4`，全部以本套件實作：

- `Game`：遊戲介面（合法著法、落子、終局判定、特徵編碼、對稱增強）。
- 策略-價值網路：殘差 CNN（3×3 卷積主幹），接策略頭與價值頭（見下方「網路」一節）。
- MCTS：PUCT 選擇、葉節點由網路評估、根節點加 Dirichlet 雜訊。
  多盤棋同時搜尋（`searchBatch`），每一輪模擬把所有盤的葉節點集中成一個 batch 丟給網路。
- 自我對弈：以訪問次數為策略目標，終局結果回填為每一手的價值目標。
- 訓練：經驗回放 + 交叉熵（策略，軟目標）+ MSE（價值）+ Adam（IRNN 的 `Adam`）。
- 評估：與隨機玩家對戰的勝率。

因為 IRNN 的前向加速是 IO，所以評估器與 MCTS 都在 `IO` 中執行。 -/

namespace IRNN.AZ
open IR

/-- 遊戲介面。`S` 為局面型別；局面必須是不可變值（落子回傳新局面）。 -/
class Game (S : Type) where
  /-- 動作總數（策略頭的維度）。 -/
  numActions : Nat
  /-- 特徵向量長度。 -/
  inputSize : Nat
  initial : S
  /-- 合法動作（動作索引）。 -/
  legal : S → Array Nat
  play : S → Nat → S
  /-- 對「輪到下棋的一方」：`none` 表示未結束；`some (-1)` 表示該方已輸；`some 0` 表示和局。 -/
  terminal : S → Option Float
  /-- 特徵編碼（視角為輪到下棋的一方）。 -/
  encode : S → Array Float
  /-- 對稱增強：由 (特徵, 策略) 產生等價的樣本列表；預設不增強。 -/
  augment : Array Float → Array Float → List (Array Float × Array Float) := fun x p => [(x, p)]

/-- 單一局面的評估：特徵 → (各動作的先驗機率（未遮罩）, 價值 ∈ [-1, 1]）。 -/
abbrev Evaluator := Array Float → IO (Array Float × Float)

/-- 批次評估：多個特徵 → 每個的 (先驗, 價值)。 -/
abbrev BatchEvaluator := Array (Array Float) → IO (Array (Array Float × Float))

def batchOf (e : Evaluator) : BatchEvaluator := fun xs => xs.mapM e

/-- MCTS 樹節點。`w` 為以「該節點輪到下棋者」為視角的價值總和。 -/
structure TNode where
  prior : Float
  n : Nat := 0
  w : Float := 0.0
  children : Array (Nat × Nat) := #[]   -- (動作, 子節點索引)
  expanded : Bool := false
  deriving Inhabited

abbrev Tree := Array TNode

structure SearchCfg where
  sims : Nat := 100
  cpuct : Float := 1.5
  /-- 根節點 Dirichlet 雜訊的混合比例（AlphaZero 論文為 0.25）。 -/
  noiseEps : Float := 0.25

/-- PUCT 選擇：回傳 (動作, 子節點索引)。 -/
def selectChild (t : Tree) (node : Nat) (cpuct : Float) : Nat × Nat := Id.run do
  let parent := t[node]!
  let sq := Float.sqrt (parent.n.toFloat + 1.0)
  let mut bestA := 0
  let mut bestC := 0
  let mut bestS := 0.0
  let mut first := true
  for (a, c) in parent.children do
    let ch := t[c]!
    -- 子節點的價值以子節點視角累積，換成父節點視角要取負
    let q := if ch.n == 0 then 0.0 else -(ch.w / ch.n.toFloat)
    let u := cpuct * ch.prior * sq / (1.0 + ch.n.toFloat)
    let s := q + u
    if first || s > bestS then
      bestA := a
      bestC := c
      bestS := s
      first := false
  return (bestA, bestC)

/-- 展開節點：在合法動作上以先驗機率建立子節點（先驗會重新正規化）。 -/
def expandNode (t : Tree) (node : Nat) (legal : Array Nat) (priors : Array Float) : Tree := Id.run do
  let mut total := 0.0
  for a in legal do
    total := total + priors[a]!
  let mut t := t
  let mut ch : Array (Nat × Nat) := #[]
  for a in legal do
    let p := if total > 1e-8 then priors[a]! / total else 1.0 / legal.size.toFloat
    ch := ch.push (a, t.size)
    t := t.push { prior := p }
  t.set! node { t[node]! with children := ch, expanded := true }

/-- 沿路徑回傳價值：路徑上的節點依序累加訪問次數與價值，視角每上一層反號。 -/
def backupPath (t : Tree) (path : Array Nat) (leafV : Float) : Tree := Id.run do
  let mut t := t
  let mut v := leafV
  for i in (List.range path.size).reverse do
    let idx := path[i]!
    t := t.set! idx { t[idx]! with n := t[idx]!.n + 1, w := t[idx]!.w + v }
    v := -v
  return t

/-- 從根沿 PUCT 向下走，直到遇到未展開或終局的節點。回傳 (路徑, 該節點的局面)。 -/
def selectLeaf {S : Type} [Game S] (t : Tree) (root : S) (cpuct : Float) : Array Nat × S := Id.run do
  let mut node := 0
  let mut s := root
  let mut path : Array Nat := #[0]
  for _ in [0:100000] do
    if !t[node]!.expanded || t[node]!.children.isEmpty then break
    let (a, c) := selectChild t node cpuct
    s := Game.play s a
    node := c
    path := path.push c
    if (Game.terminal s).isSome then break
  return (path, s)

/-- Dirichlet(1) 雜訊混入根節點的先驗（等同於對指數分布樣本做正規化）。 -/
def addRootNoise (t : Tree) (eps : Float) (rng : UInt64) : Tree × UInt64 := Id.run do
  let children := t[0]!.children
  let mut r := rng
  let mut ws : Array Float := #[]
  for _ in children do
    let (u, r') := nextFloat r
    r := r'
    ws := ws.push (-Float.log (u + 1e-12))
  let total := ws.foldl (· + ·) 0.0
  let mut t := t
  for i in [0:children.size] do
    let (_, c) := children[i]!
    let p := t[c]!.prior
    t := t.set! c { t[c]! with prior := (1.0 - eps) * p + eps * ws[i]! / total }
  return (t, r)

/-- 同時對多盤棋做 MCTS（每盤一棵樹）。每一輪模擬：各盤選出一個葉節點，
    需要評估的葉節點集中成一個 batch 送給網路，再展開並回傳。 -/
def searchBatch {S : Type} [Game S] [Inhabited S] (beval : BatchEvaluator) (cfg : SearchCfg)
    (roots : Array S) (rng : UInt64) (noise : Bool) : IO (Array Tree × UInt64) := do
  if roots.isEmpty then return (#[], rng)
  let rootEvals ← beval (roots.map Game.encode)
  let mut trees : Array Tree := #[]
  let mut r := rng
  for i in [0:roots.size] do
    let (pri, _) := rootEvals[i]!
    let mut t : Tree := #[{ prior := 1.0 }]
    t := expandNode t 0 (Game.legal roots[i]!) pri
    if noise then
      let (t', r') := addRootNoise t cfg.noiseEps r
      t := t'
      r := r'
    trees := trees.push t
  for _ in [0:cfg.sims] do
    -- 選擇：每盤一個葉節點
    let mut paths : Array (Array Nat) := #[]
    let mut leafs : Array S := #[]
    let mut need : Array Nat := #[]          -- 需要網路評估的盤
    for i in [0:roots.size] do
      let (path, s) := selectLeaf trees[i]! roots[i]! cfg.cpuct
      paths := paths.push path
      leafs := leafs.push s
      match Game.terminal s with
      | some v => trees := trees.set! i (backupPath trees[i]! path v)
      | none => need := need.push i
    -- 批次評估並展開、回傳
    let evals ← beval (need.map fun i => Game.encode leafs[i]!)
    for k in [0:need.size] do
      let i := need[k]!
      let (pri, v) := evals[k]!
      let path := paths[i]!
      let leaf := path[path.size - 1]!
      let t := expandNode trees[i]! leaf (Game.legal leafs[i]!) pri
      trees := trees.set! i (backupPath t path v)
  return (trees, r)

/-- 單盤 MCTS（`searchBatch` 的一盤版本）。 -/
def search {S : Type} [Game S] [Inhabited S] (eval : Evaluator) (cfg : SearchCfg) (root : S)
    (rng : UInt64) (noise : Bool) : IO (Tree × UInt64) := do
  let (ts, r) ← searchBatch (batchOf eval) cfg #[root] rng noise
  pure (ts[0]!, r)

/-- 根節點的訪問次數分布（策略目標 π）。 -/
def visitPolicy (t : Tree) (numActions : Nat) : Array Float := Id.run do
  let mut pi := Array.replicate numActions 0.0
  for (a, c) in t[0]!.children do
    pi := pi.set! a t[c]!.n.toFloat
  let total := pi.foldl (· + ·) 0.0
  if total > 0.0 then pi.map (· / total) else pi

/-- 選擇動作：`sample = true` 依訪問次數抽樣（溫度 1），否則取訪問次數最多者。 -/
def chooseMove (t : Tree) (rng : UInt64) (sample : Bool) : Nat × UInt64 := Id.run do
  let ch := t[0]!.children
  if !sample then
    let mut best := 0
    let mut bn := 0
    let mut first := true
    for (a, c) in ch do
      if first || t[c]!.n > bn then
        best := a
        bn := t[c]!.n
        first := false
    return (best, rng)
  let total := ch.foldl (fun acc (_, c) => acc + t[c]!.n.toFloat) 0.0
  let (u, r') := nextFloat rng
  let target := u * total
  let mut acc := 0.0
  let mut pick := (ch.back?.map (·.1)).getD 0
  for (a, c) in ch do
    acc := acc + t[c]!.n.toFloat
    if acc > target then
      pick := a
      break
  return (pick, r')

/-! ## 網路（殘差 CNN，仿 AlphaZero）

輸入：特徵 `[B, H·W·inCh]`（格子優先），整形為 `[B·H·W, inCh]` 後進入卷積。
主幹：3×3 卷積 stem → `blocks` 個殘差塊（3×3 卷積、ReLU、3×3 卷積、加回輸入、ReLU）。
策略頭：1×1 卷積到 2 通道 → 攤平 → 線性到 `numActions` 的 logits。
價值頭：1×1 卷積到 1 通道 → 攤平 → 線性到 `hidden` → ReLU → 線性到 1 → tanh。

參數以扁平的 `Array Linear` 儲存（順序：stem、每塊的兩個卷積、策略 1×1、策略線性、
價值 1×1、價值線性一、價值線性二），因此 Adam、存檔都沿用 `Linear`。 -/

structure NetCfg where
  /-- 棋盤高、寬與輸入通道數（特徵 = H·W·inCh）。 -/
  height : Nat
  width : Nat
  inCh : Nat
  numActions : Nat
  filters : Nat := 64
  blocks : Nat := 4
  hidden : Nat := 64
  seed : UInt64 := 1

def NetCfg.inputSize (c : NetCfg) : Nat := c.height * c.width * c.inCh

/-- 建立網路的參數層（Glorot 初始化）。 -/
def newNet (c : NetCfg) : IO (Array Linear) := do
  let HW := c.height * c.width
  let mut ls : Array Linear := #[]
  ls := ls.push (← Linear.create (9 * c.inCh) c.filters c.seed)
  for i in [0:2 * c.blocks] do
    ls := ls.push (← Linear.create (9 * c.filters) c.filters (c.seed + 1 + i.toUInt64))
  let k := c.seed + 1 + (2 * c.blocks).toUInt64
  ls := ls.push (← Linear.create c.filters 2 k)
  ls := ls.push (← Linear.create (2 * HW) c.numActions (k + 1))
  ls := ls.push (← Linear.create c.filters 1 (k + 2))
  ls := ls.push (← Linear.create HW c.hidden (k + 3))
  ls := ls.push (← Linear.create c.hidden 1 (k + 4))
  pure ls

private def getL (ls : Array Linear) (i : Nat) : M Linear :=
  match ls[i]? with
  | some l => pure l
  | none => throw (IO.userError s!"AZ：缺少第 {i} 個參數層")

/-- 建圖的前向計算：回傳 (策略 logits [B, A], 價值 [B, 1])。 -/
def forwardNet (c : NetCfg) (ls : Array Linear) (x : Var) : M (Var × Var) := do
  let B := x.value.shape[0]!
  let H := c.height
  let W := c.width
  let HW := H * W
  let x0 ← reshapeV x #[B * HW, c.inCh]
  let stem ← getL ls 0
  let h0 ← conv3x3 stem x0 B H W c.inCh
  let mut h ← reluV h0
  for i in [0:c.blocks] do
    let c1 ← getL ls (1 + 2 * i)
    let c2 ← getL ls (2 + 2 * i)
    let y1 ← conv3x3 c1 h B H W c.filters
    let y1r ← reluV y1
    let y2 ← conv3x3 c2 y1r B H W c.filters
    let s ← addV y2 h
    h ← reluV s
  -- 策略頭
  let pConv ← getL ls (1 + 2 * c.blocks)
  let pFc ← getL ls (2 + 2 * c.blocks)
  let pc ← conv1x1 pConv h
  let pf ← reshapeV pc #[B, 2 * HW]
  let pol ← pFc.forward pf
  -- 價值頭
  let vConv ← getL ls (3 + 2 * c.blocks)
  let vFc1 ← getL ls (4 + 2 * c.blocks)
  let vFc2 ← getL ls (5 + 2 * c.blocks)
  let vc ← conv1x1 vConv h
  let vf ← reshapeV vc #[B, HW]
  let vh ← vFc1.forward vf
  let vr ← reluV vh
  let v0 ← vFc2.forward vr
  let v ← tanhV v0
  pure (pol, v)

/-- 數值穩定的 softmax（一維）。 -/
def softmaxArr (xs : Array Float) : Array Float :=
  let m := xs.foldl max (-1.0e30)
  let es := xs.map fun v => Float.exp (v - m)
  let s := es.foldl (· + ·) 0.0
  es.map (· / s)

/-- 批次推論：每個特徵 → (策略機率, 價值)。整個 batch 只做一次前向。 -/
def netEvalBatch (c : NetCfg) (ls : Array Linear) : BatchEvaluator := fun xs => do
  if xs.isEmpty then return #[]
  let B := xs.size
  let D := c.inputSize
  let flat := xs.foldl (· ++ ·) #[]
  let act : M (Var × Var) := do
    let xv ← inputV { shape := #[B, D], data := flat }
    forwardNet c ls xv
  let ((pol, v), _) ← act.run #[]
  let A := c.numActions
  pure <| (Array.range B).map fun b =>
    (softmaxArr (pol.value.data.extract (b * A) ((b + 1) * A)), v.value.data.getD b 0.0)

/-- 單一局面的推論。 -/
def netEval (c : NetCfg) (ls : Array Linear) : Evaluator := fun x => do
  let rs ← netEvalBatch c ls #[x]
  pure rs[0]!

/-- 一個訓練樣本。 -/
structure Sample where
  x : Array Float
  pi : Array Float
  z : Float
  deriving Inhabited

/-- 一步訓練：建圖 → 反向傳播 → Adam 更新。回傳損失。 -/
def trainStep (c : NetCfg) (ls : Array Linear) (opt : Adam) (valW : Float)
    (xb piB zB : Tensor) : IO Float := do
  let act : M Var := do
    let x ← inputV xb
    let (pol, v) ← forwardNet c ls x
    let pi ← inputV piB
    let z ← inputV zB
    let lp ← crossEntropyLoss pol pi
    let lv ← mseLoss v z
    let lvs ← scaleV lv valW
    addV lp lvs
  let (loss, tape) ← act.run #[]
  let grads ← backwardTape tape loss.id
  opt.update ls grads
  pure (loss.value.data.getD 0 0.0)

/-- 由樣本陣列組出一個 minibatch（x: [B, D]，π: [B, A]，z: [B, 1]）。 -/
def makeBatch (buf : Array Sample) (idxs : Array Nat) (D A : Nat) : Tensor × Tensor × Tensor :=
  let xs := idxs.foldl (fun acc i => acc ++ buf[i]!.x) #[]
  let ps := idxs.foldl (fun acc i => acc ++ buf[i]!.pi) #[]
  let zs := idxs.map fun i => buf[i]!.z
  ({ shape := #[idxs.size, D], data := xs },
   { shape := #[idxs.size, A], data := ps },
   { shape := #[idxs.size, 1], data := zs })

/-! ## 自我對弈（多盤同步進行，每步的 MCTS 合併成一個 batch） -/

/-- 同時進行 `games` 盤自我對弈。回傳所有盤的樣本（終局價值回填、做對稱增強）。 -/
def selfPlay {S : Type} [Game S] [Inhabited S] (beval : BatchEvaluator) (cfg : SearchCfg)
    (tempMoves : Nat) (games : Nat) (rng0 : UInt64) (onMove : Nat → Nat → IO Unit := fun _ _ => pure ())
    (shouldStop : IO Bool := pure false) : IO (Array Sample × UInt64) := do
  let numA := Game.numActions (S := S)
  let mut states : Array S := Array.replicate games Game.initial
  let mut hists : Array (Array (Array Float × Array Float)) := Array.replicate games #[]
  let mut active : Array Bool := Array.replicate games true
  let mut out : Array Sample := #[]
  let mut rng := rng0
  let mut step := 0
  while active.any id do
    if ← shouldStop then break   -- 時間到：未完成的對局不產生樣本
    let idx := (Array.range games).filter fun g => active[g]!
    onMove step idx.size
    step := step + 1
    let (trees, r1) ← searchBatch beval cfg (idx.map fun g => states[g]!) rng true
    rng := r1
    for k in [0:idx.size] do
      let g := idx[k]!
      let pi := visitPolicy trees[k]! numA
      let (a, r2) := chooseMove trees[k]! rng (hists[g]!.size < tempMoves)
      rng := r2
      hists := hists.set! g (hists[g]!.push (Game.encode states[g]!, pi))
      states := states.set! g (Game.play states[g]! a)
      if (Game.terminal states[g]!).isSome then
        active := active.set! g false
        let vT := (Game.terminal states[g]!).getD 0.0
        let hist := hists[g]!
        let L := hist.size
        for j in [0:L] do
          let (x, p) := hist[j]!
          -- 第 j 手的下棋者與終局時輪到的一方相同，當 (L-j) 為偶數
          let z := if (L - j) % 2 == 0 then vT else -vT
          for (x', p') in Game.augment (S := S) x p do
            out := out.push { x := x', pi := p', z := z }
  pure (out, rng)

/-! ## 評估 -/

/-- 同時與隨機玩家對戰 `games` 盤：網路先手與後手各半，網路走 MCTS（不加雜訊、取最多訪問）。
    回傳 (勝, 和, 負, 亂數狀態)。 -/
def vsRandom {S : Type} [Game S] [Inhabited S] (beval : BatchEvaluator) (cfg : SearchCfg)
    (games : Nat) (rng0 : UInt64) : IO (Nat × Nat × Nat × UInt64) := do
  let netFirst (g : Nat) : Bool := g % 2 == 0
  let mut states : Array S := Array.replicate games Game.initial
  let mut ply : Array Nat := Array.replicate games 0
  let mut active : Array Bool := Array.replicate games true
  let mut w := 0
  let mut d := 0
  let mut l := 0
  let mut rng := rng0
  while active.any id do
    let netIdx := (Array.range games).filter fun g =>
      active[g]! && ((ply[g]! % 2 == 0) == netFirst g)
    let randIdx := (Array.range games).filter fun g =>
      active[g]! && !((ply[g]! % 2 == 0) == netFirst g)
    if !netIdx.isEmpty then
      let (trees, r1) ← searchBatch beval cfg (netIdx.map fun g => states[g]!) rng false
      rng := r1
      for k in [0:netIdx.size] do
        let g := netIdx[k]!
        let (a, _) := chooseMove trees[k]! rng false
        states := states.set! g (Game.play states[g]! a)
        ply := ply.set! g (ply[g]! + 1)
    for g in randIdx do
      let legal := Game.legal states[g]!
      let (u, r') := nextFloat rng
      rng := r'
      states := states.set! g (Game.play states[g]! (legal[(u * legal.size.toFloat).toUInt64.toNat]!))
      ply := ply.set! g (ply[g]! + 1)
    -- 結算已結束的盤
    for g in (Array.range games) do
      if active[g]! && (Game.terminal states[g]!).isSome then
        active := active.set! g false
        let vT := (Game.terminal states[g]!).getD 0.0
        if vT == 0.0 then d := d + 1
        else
          -- 最後下子的一方贏（vT = -1）；判斷最後下子者是否為網路
          let lastNet := ((ply[g]! - 1) % 2 == 0) == netFirst g
          if lastNet then w := w + 1 else l := l + 1
  pure (w, d, l, rng)

end IRNN.AZ
