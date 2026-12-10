import IRNN.Optim
import IRNN.Func

/-! # AlphaZero 框架（與遊戲無關，建構在 IRNN 之上）

仿照 AlphaZero（Silver et al., 2017）與 115a 的 `alphazero-connect4`，全部以本套件實作：

- `Game`：遊戲介面（合法著法、落子、終局判定、特徵編碼、對稱增強）。
- 策略-價值網路：兩層 ReLU 的 MLP 共享主幹，接策略頭（logits）與價值頭（tanh）。
- MCTS：PUCT 選擇、葉節點由網路評估、根節點加 Dirichlet 雜訊。
- 自我對弈：以訪問次數為策略目標，終局結果回填為每一手的價值目標。
- 訓練：經驗回放 + 交叉熵（策略，軟目標）+ MSE（價值）+ Adam（IRNN 的 `Adam`）。
- 評估：與隨機玩家對戰的勝率。

網路為 MLP 而非殘差卷積網路：IRNN 的自動微分目前支援 matmul 與逐元素運算，
MLP 已足以學好四子棋的策略與價值。架構可由 `NetCfg` 調整。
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

/-- 網路評估：特徵 → (各動作的先驗機率（未遮罩）, 價值 ∈ [-1, 1]）。 -/
abbrev Evaluator := Array Float → IO (Array Float × Float)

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

/-- 一次模擬：選擇到葉節點、評估或取終局值、沿路徑回傳。 -/
def simulate {S : Type} [Game S] (eval : Evaluator) (cfg : SearchCfg) (root : S) (t0 : Tree) :
    IO Tree := do
  let mut t := t0
  let mut node := 0
  let mut s := root
  let mut path : Array Nat := #[0]
  let mut stop := false
  while !stop do
    if !t[node]!.expanded || t[node]!.children.isEmpty then
      stop := true
    else
      let (a, c) := selectChild t node cfg.cpuct
      s := Game.play s a
      node := c
      path := path.push c
      if (Game.terminal s).isSome then stop := true
  let mut v : Float := 0.0
  match Game.terminal s with
  | some tv => v := tv
  | none =>
    let (pri, nv) ← eval (Game.encode s)
    t := expandNode t node (Game.legal s) pri
    v := nv
  -- 回傳：路徑上的節點依序更新，視角每上一層反號
  for i in (List.range path.size).reverse do
    let idx := path[i]!
    t := t.set! idx { t[idx]! with n := t[idx]!.n + 1, w := t[idx]!.w + v }
    v := -v
  pure t

/-- 執行 MCTS：根節點先展開，（可選）混入 Dirichlet 雜訊，再跑 `sims` 次模擬。
    Dirichlet(1) 等同於對 i.i.d. 指數分布樣本做正規化。 -/
def search {S : Type} [Game S] (eval : Evaluator) (cfg : SearchCfg) (root : S)
    (rng : UInt64) (noise : Bool) : IO (Tree × UInt64) := do
  let (pri, _) ← eval (Game.encode root)
  let mut t : Tree := #[{ prior := 1.0 }]
  t := expandNode t 0 (Game.legal root) pri
  let mut r := rng
  if noise then
    let children := t[0]!.children
    let mut ws : Array Float := #[]
    for _ in children do
      let (u, r') := nextFloat r
      r := r'
      ws := ws.push (-Float.log (u + 1e-12))
    let total := ws.foldl (· + ·) 0.0
    for i in [0:children.size] do
      let (_, c) := children[i]!
      let p := t[c]!.prior
      t := t.set! c { t[c]! with prior := (1.0 - cfg.noiseEps) * p + cfg.noiseEps * ws[i]! / total }
  for _ in [0:cfg.sims] do
    t ← simulate eval cfg root t
  pure (t, r)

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

/-! ## 網路 -/

/-- 網路結構：兩層隱藏層（ReLU），接策略頭與價值頭。 -/
structure NetCfg where
  inputSize : Nat
  numActions : Nat
  hidden : Nat := 128
  seed : UInt64 := 1

/-- 建立網路：`[主幹1, 主幹2, 策略頭, 價值頭]`（Glorot 初始化）。 -/
def newNet (c : NetCfg) : IO (Array Linear) := do
  let l1 ← Linear.create c.inputSize c.hidden c.seed
  let l2 ← Linear.create c.hidden c.hidden (c.seed + 1)
  let lp ← Linear.create c.hidden c.numActions (c.seed + 2)
  let lv ← Linear.create c.hidden 1 (c.seed + 3)
  pure #[l1, l2, lp, lv]

/-- 建圖的前向計算：回傳 (策略 logits [N, A], 價值 [N, 1])。 -/
def forwardNet (ls : Array Linear) (x : Var) : M (Var × Var) :=
  match ls with
  | #[l1, l2, lp, lv] => do
    let h1 ← l1.forward x
    let a1 ← reluV h1
    let h2 ← l2.forward a1
    let a2 ← reluV h2
    let pol ← lp.forward a2
    let v0 ← lv.forward a2
    let v ← tanhV v0
    pure (pol, v)
  | _ => throw (IO.userError "AZ：網路層數錯誤")

/-- 數值穩定的 softmax（一維）。 -/
def softmaxArr (xs : Array Float) : Array Float :=
  let m := xs.foldl max (-1.0e30)
  let es := xs.map fun v => Float.exp (v - m)
  let s := es.foldl (· + ·) 0.0
  es.map (· / s)

/-- 推論：單一特徵向量 → (策略機率, 價值)。 -/
def netEval (ls : Array Linear) (inputSize : Nat) : Evaluator := fun x => do
  let act : M (Var × Var) := do
    let xv ← inputV { shape := #[1, inputSize], data := x }
    forwardNet ls xv
  let ((pol, v), _) ← act.run #[]
  pure (softmaxArr pol.value.data, v.value.data.getD 0 0.0)

/-- 一個訓練樣本。 -/
structure Sample where
  x : Array Float
  pi : Array Float
  z : Float
  deriving Inhabited

/-- 一步訓練：建圖 → 反向傳播 → Adam 更新。回傳損失。 -/
def trainStep (ls : Array Linear) (opt : Adam) (valW : Float)
    (xb piB zB : Tensor) : IO Float := do
  let act : M Var := do
    let x ← inputV xb
    let (pol, v) ← forwardNet ls x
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

/-! ## 自我對弈 -/

/-- 一盤自我對弈：每一手以 MCTS 決定；終局後回填價值目標並做對稱增強。 -/
def selfPlayGame {S : Type} [Game S] (eval : Evaluator) (cfg : SearchCfg) (tempMoves : Nat)
    (rng0 : UInt64) : IO (Array Sample × UInt64) := do
  let mut s : S := Game.initial
  let mut rng := rng0
  let mut hist : Array (Array Float × Array Float) := #[]
  while (Game.terminal s).isNone do
    let (t, r1) ← search eval cfg s rng true
    let pi := visitPolicy t (Game.numActions (S := S))
    let (a, r2) := chooseMove t r1 (hist.size < tempMoves)
    rng := r2
    hist := hist.push (Game.encode s, pi)
    s := Game.play s a
  let vT := (Game.terminal s).getD 0.0
  let L := hist.size
  let mut out : Array Sample := #[]
  for k in [0:L] do
    let (x, pi) := hist[k]!
    -- 第 k 手的下棋者與終局時輪到的一方相同，當 (L-k) 為偶數
    let z := if (L - k) % 2 == 0 then vT else -vT
    for (x', p') in Game.augment (S := S) x pi do
      out := out.push { x := x', pi := p', z := z }
  pure (out, rng)

/-! ## 評估 -/

/-- 與隨機玩家對戰：回傳 (勝, 和, 負, 亂數狀態)。網路先手與後手各半。 -/
def vsRandom {S : Type} [Game S] (eval : Evaluator) (cfg : SearchCfg) (games : Nat)
    (rng0 : UInt64) : IO (Nat × Nat × Nat × UInt64) := do
  let mut rng := rng0
  let mut w := 0
  let mut d := 0
  let mut l := 0
  for g in [0:games] do
    let netFirst := g % 2 == 0
    let mut s : S := Game.initial
    let mut ply := 0
    while (Game.terminal s).isNone do
      let netTurn := (ply % 2 == 0) == netFirst
      if netTurn then
        let (t, r1) ← search eval cfg s rng false
        let (a, r2) := chooseMove t r1 false
        rng := r2
        s := Game.play s a
      else
        let legal := Game.legal s
        let (u, r') := nextFloat rng
        rng := r'
        s := Game.play s (legal[(u * legal.size.toFloat).toUInt64.toNat]!)
      ply := ply + 1
    let vT := (Game.terminal s).getD 0.0
    if vT == 0.0 then d := d + 1
    else
      -- 最後下子的一方贏（vT = -1）；判斷最後下子者是否為網路
      let lastNet := ((ply - 1) % 2 == 0) == netFirst
      if lastNet then w := w + 1 else l := l + 1
  pure (w, d, l, rng)

end IRNN.AZ
