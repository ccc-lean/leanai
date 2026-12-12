import NN
import Tensor.Typed

/-! ## nn 形狀型別版（roadmap7 #11 第二期，設計路線甲 S5）

`SVar s` 包裝既有 autograd `NN.Var`，tape 不動；形狀保證在建圖 API 層。
每個 SVar 運算先以型別驗證形狀相容，再呼叫既有 NN 運算，
結果以 checked 轉換（`STensor.ofNDArray`）驗證一次形狀後包裝——
若底層運算有 bug 導致形狀不符，會回 `Except.error` 而非默默通過。
與動態版（`NN.Sequential` / `NN.gptLogits`）並存，數值逐位元一致（測試驗證）。

落點說明：設計 §6.1 規劃 `ai/nn/NN/Typed.lean`；本檔先放 examples，
parent 接線時可移入 `NN/Typed.lean` 並在 `NN.lean` 加 import。
-/

namespace NN
open Tensor

/-- 形狀型別 autograd 變數：`Var` + 形狀/長度證明。 -/
structure SVar (s : List Nat) where
  var : Var
  shape_eq : var.value.shape = s.toArray
  valid : var.value.data.size = STensor.prod s

namespace SVar

variable {s t : List Nat} {m k n b c : Nat}

/-- 把動態 Var 包裝成 SVar（checked，形狀不符回錯誤）。 -/
def wrap (s : List Nat) (v : Var) : M (SVar s) :=
  if h1 : v.value.shape = s.toArray then
    if h2 : v.value.data.size = STensor.prod s then
      pure { var := v, shape_eq := h1, valid := h2 }
    else
      throw s!"SVar.wrap: data 長度不符，期望形狀 {s}，得到 {v.value.shape}"
  else
    throw s!"SVar.wrap: 形狀不符，期望 {s}，得到 {v.value.shape}"

/-- 取出形狀型別值（證明已在 SVar 內，零成本）。 -/
def toSTensor (x : SVar s) : STensor s Float :=
  { val := x.var.value, shape_eq := x.shape_eq, valid := x.valid }

/-- 常數輸入。 -/
def input (x : STensor s Float) : M (SVar s) := do
  wrap s (← NN.input x.val)

/-- 可學習參數。 -/
def paramS (x : STensor s Float) : M (SVar s) := do
  wrap s (← NN.param x.val)

def add (a b : SVar s) : M (SVar s) := do wrap s (← NN.add a.var b.var)
def sub (a b : SVar s) : M (SVar s) := do wrap s (← NN.sub a.var b.var)
def mul (a b : SVar s) : M (SVar s) := do wrap s (← NN.mul a.var b.var)
def div (a b : SVar s) : M (SVar s) := do wrap s (← NN.div a.var b.var)

/-- 矩陣乘法，內維度由型別保證。 -/
def matmul (a : SVar [m, k]) (b : SVar [k, n]) : M (SVar [m, n]) := do
  wrap [m, n] (← NN.matmul a.var b.var)

/-- 加偏置（broadcast 由底層 NN.add 處理，形狀由型別保證）。 -/
def addBias (a : SVar [m, n]) (b : SVar [n]) : M (SVar [m, n]) := do
  wrap [m, n] (← NN.add a.var b.var)

def relu (a : SVar s) : M (SVar s) := do wrap s (← NN.relu a.var)
def sigmoid (a : SVar s) : M (SVar s) := do wrap s (← NN.sigmoid a.var)
def tanh (a : SVar s) : M (SVar s) := do wrap s (← NN.tanh a.var)
def exp (a : SVar s) : M (SVar s) := do wrap s (← NN.exp a.var)
def log (a : SVar s) : M (SVar s) := do wrap s (← NN.log a.var)
def scale (a : SVar s) (c : Float) : M (SVar s) := do wrap s (← NN.scale a.var c)

def transpose (a : SVar [m, n]) : M (SVar [n, m]) := do
  wrap [n, m] (← NN.transpose a.var)

def reshape (a : SVar s) (t : List Nat)
    (h : STensor.prod s = STensor.prod t := by decide) : M (SVar t) := do
  let _ := h
  wrap t (← NN.reshape a.var t.toArray)

/-- 全部求和 → 純量。 -/
def sum (a : SVar s) : M (SVar []) := do wrap [] (← NN.sum a.var)

/-- 沿列求和（axis 0）。 -/
def sumRows (a : SVar [m, n]) : M (SVar [n]) := do
  wrap [n] (← NN.sumAxis a.var 0)

/-- 沿行求和（axis 1）。 -/
def sumCols (a : SVar [m, n]) : M (SVar [m]) := do
  wrap [m] (← NN.sumAxis a.var 1)

def mean (a : SVar s) : M (SVar []) := do wrap [] (← NN.mean a.var)

/-- 逐列 softmax（底層 `NN.softmax`）。 -/
def softmax (a : SVar [m, n]) : M (SVar [m, n]) := do
  wrap [m, n] (← NN.softmax a.var)

/-- 交叉熵損失（target 為 one-hot 形狀型別矩陣）。 -/
def crossEntropy (logits target : SVar [b, c]) : M (SVar []) := do
  wrap [] (← NN.crossEntropyLoss logits.var target.var)

/-- 均方誤差。 -/
def mse (pred target : SVar s) : M (SVar []) := do
  wrap [] (← NN.mseLoss pred.var target.var)

end SVar

/-! ### Linear / MLP 形狀版 -/

/-- 線性層：權重 `Mat i o`、偏置 `Vec o`，接錯維度定義處就編譯失敗。 -/
structure Linear (i o : Nat) where
  w : Mat i o Float
  b : Vec o Float

namespace Linear

/-- Xavier 初始化（與 `NN.linearLayer` 相同 seed 相同權重）。 -/
def init (i o seed : Nat) : Linear i o :=
  let (w, _) := STensor.xavierUniform [i, o] i o
    (Lib.Rng.setSeed (UInt64.ofNat seed))
  { w := w, b := STensor.zeros [o] }

def forward {b : Nat} (l : Linear i o) (x : SVar [b, i]) : M (SVar [b, o]) := do
  let wv ← SVar.paramS l.w
  let bv ← SVar.paramS l.b
  let y ← SVar.matmul x wv
  SVar.addBias y bv

/-- 參數列表（順序 w, b，與動態版一致）。 -/
def params (l : Linear i o) : List (NDArray Float) := [l.w.val, l.b.val]

/-- 由參數列表重建（checked）。 -/
def ofParams (ps : List (NDArray Float)) : Option (Linear i o × List (NDArray Float)) :=
  match ps with
  | w :: b :: rest =>
    match STensor.ofNDArray [i, o] w, STensor.ofNDArray [o] b with
    | some w', some b' => some ({ w := w', b := b' }, rest)
    | _, _ => none
  | _ => none

end Linear

/-- 兩層 MLP：`i → h → o`，batch 為型別變數。 -/
structure MLP (i h o : Nat) where
  l1 : Linear i h
  l2 : Linear h o

namespace MLP

/-- 初始化（seed 規則同 demo 慣例：l1 用 seed、l2 用 seed+1）。 -/
def init (i h o seed : Nat) : MLP i h o :=
  { l1 := Linear.init i h seed, l2 := Linear.init h o (seed + 1) }

/-- 前向（relu 隱藏層）：任意 batch `b` 皆成立，零證明。 -/
def forward {b : Nat} (m : MLP i h o) (x : SVar [b, i]) : M (SVar [b, o]) := do
  let y ← m.l1.forward x
  let y ← SVar.relu y
  m.l2.forward y

def params (m : MLP i h o) : List (NDArray Float) :=
  m.l1.params ++ m.l2.params

def ofParams (ps : List (NDArray Float)) : Option (MLP i h o) := do
  let (l1, rest) ← Linear.ofParams ps
  let (l2, _) ← Linear.ofParams rest
  pure { l1 := l1, l2 := l2 }

/-- 推論：logits 數值。 -/
def predict {b : Nat} (m : MLP i h o) (x : Mat b i Float) :
    Except String (Mat b o Float) := do
  let act : M (SVar [b, o]) := do
    let xv ← SVar.input x
    m.forward xv
  let (v, _) ← act.run #[]
  pure v.toSTensor

/-- 一步訓練（MSE + SGD）：回傳新模型與 loss。
    參數更新走既有 `NN.sgdUpdate`（NDArray 層），再 checked 包回形狀版。 -/
def trainStep {b : Nat} (m : MLP i h o) (lr : Float)
    (x : Mat b i Float) (y : Mat b o Float) :
    Except String (MLP i h o × Float) := do
  let act : M (SVar []) := do
    let xv ← SVar.input x
    let yv ← SVar.input y
    let pred ← m.forward xv
    SVar.mse pred yv
  let (lossVar, tape) ← act.run #[]
  let grads ← NN.backward tape lossVar.var
  let pgrads := NN.paramGrads tape grads
  let newParams ← NN.sgdUpdate lr m.params pgrads
  match MLP.ofParams newParams with
  | some m' => pure (m', lossVar.var.value.data.getD 0 0)
  | none => throw "MLP.trainStep: 更新後參數形狀不符（不應發生）"

end MLP

/-! ### GPT 形狀版

參數形狀寫進結構欄位，取代動態版 `GPTConfig.paramShapes` 的順序註解。
`h` 為隱藏維度（動態版 `GPTConfig.hidden = 2 * dim`，註解寫 4d 為誤植；
形狀版以 `h` 型別參數明示，`init` 以 `2 * d` 實例化與動態版數值一致）。
運算序列與 `NN.gptLogits` 完全相同（one-hot 嵌入、位置選擇矩陣、因果遮罩、
單頭注意力、relu 前饋、無 layernorm），故同參數同輸入 logits 逐位元一致。 -/

/-- GPT 參數（形狀型別版）。 -/
structure GPTParams (v d ctx h : Nat) where
  emb : Mat v d Float
  pos : Mat ctx d Float
  wq : Mat d d Float
  wk : Mat d d Float
  wv : Mat d d Float
  wo : Mat d d Float
  w1 : Mat d h Float
  b1 : Vec h Float
  w2 : Mat h d Float
  b2 : Vec d Float
  wout : Mat d v Float
  bout : Vec v Float

instance : Inhabited (GPTParams v d ctx h) where
  default :=
    { emb := STensor.zeros [v, d], pos := STensor.zeros [ctx, d],
      wq := STensor.zeros [d, d], wk := STensor.zeros [d, d],
      wv := STensor.zeros [d, d], wo := STensor.zeros [d, d],
      w1 := STensor.zeros [d, h], b1 := STensor.zeros [h],
      w2 := STensor.zeros [h, d], b2 := STensor.zeros [d],
      wout := STensor.zeros [d, v], bout := STensor.zeros [v] }

namespace GPTParams

/-- 參數列表（順序與動態版 `paramShapes` 一致）。 -/
def toList (p : GPTParams v d ctx h) : List (NDArray Float) :=
  [p.emb.val, p.pos.val, p.wq.val, p.wk.val, p.wv.val, p.wo.val,
   p.w1.val, p.b1.val, p.w2.val, p.b2.val, p.wout.val, p.bout.val]

/-- 由參數列表重建（checked，順序同動態版）。 -/
def ofList (ps : List (NDArray Float)) : Option (GPTParams v d ctx h) :=
  match ps with
  | [e, p, wq, wk, wv, wo, w1, b1, w2, b2, wout, bout] => do
    let emb ← STensor.ofNDArray [v, d] e
    let pos ← STensor.ofNDArray [ctx, d] p
    let wq' ← STensor.ofNDArray [d, d] wq
    let wk' ← STensor.ofNDArray [d, d] wk
    let wv' ← STensor.ofNDArray [d, d] wv
    let wo' ← STensor.ofNDArray [d, d] wo
    let w1' ← STensor.ofNDArray [d, h] w1
    let b1' ← STensor.ofNDArray [h] b1
    let w2' ← STensor.ofNDArray [h, d] w2
    let b2' ← STensor.ofNDArray [d] b2
    let wout' ← STensor.ofNDArray [d, v] wout
    let bout' ← STensor.ofNDArray [v] bout
    pure { emb := emb, pos := pos, wq := wq', wk := wk', wv := wv', wo := wo',
           w1 := w1', b1 := b1', w2 := w2', b2 := b2', wout := wout', bout := bout' }
  | _ => none

/-- 初始化：與動態版 `GPTConfig.initParams` 相同 seed 相同參數（h = 2d）。 -/
def init (v d ctx seed : Nat) : Option (GPTParams v d ctx (2 * d)) :=
  ofList (GPTConfig.initParams { vocab := v, dim := d, ctx := ctx } seed)

/-- 位置選擇矩陣 `[t, ctx]`（形狀版 `NN.selectRows`）。 -/
def selectRows (t ctx : Nat) : Mat t ctx Float :=
  STensor.ofFn fun k => if k.val / ctx == k.val % ctx then 1.0 else 0.0

/-- GPT 前向：logits `[ids.size, v]`，序列長由 ids 長度寫進型別。
    `hctx` 證明義務保證不超過 ctx（字面值 omega 自動；
    執行期長度需在邊界檢查後傳入）。 -/
def gptLogits (p : GPTParams v d ctx h) (ids : Array (Fin v))
    (hctx : ids.size ≤ ctx := by omega) : M (SVar [ids.size, v]) := do
  let _ := hctx
  let t := ids.size
  let e ← SVar.paramS p.emb
  let posP ← SVar.paramS p.pos
  let wq ← SVar.paramS p.wq
  let wk ← SVar.paramS p.wk
  let wv ← SVar.paramS p.wv
  let wo ← SVar.paramS p.wo
  let w1 ← SVar.paramS p.w1
  let b1 ← SVar.paramS p.b1
  let w2 ← SVar.paramS p.w2
  let b2 ← SVar.paramS p.b2
  let wout ← SVar.paramS p.wout
  let bout ← SVar.paramS p.bout
  let x ← SVar.input (STensor.oneHot v ids)
  let sel ← SVar.input (selectRows t ctx)
  let mask ← SVar.input (STensor.causalMask t)
  let emb ← SVar.matmul x e
  let pos ← SVar.matmul sel posP
  let h0 ← SVar.add emb pos
  let q ← SVar.matmul h0 wq
  let k ← SVar.matmul h0 wk
  let v' ← SVar.matmul h0 wv
  let kT ← SVar.transpose k
  let s0 ← SVar.matmul q kT
  let s1 ← SVar.scale s0 (1.0 / Float.sqrt d.toFloat)
  let s2 ← SVar.add s1 mask
  let att ← SVar.softmax s2
  let o ← SVar.matmul att v'
  let o2 ← SVar.matmul o wo
  let h1 ← SVar.add h0 o2
  let f1 ← SVar.matmul h1 w1
  let f1b ← SVar.addBias f1 b1
  let fr ← SVar.relu f1b
  let f2 ← SVar.matmul fr w2
  let f2b ← SVar.addBias f2 b2
  let h2 ← SVar.add h1 f2b
  let lg ← SVar.matmul h2 wout
  SVar.addBias lg bout

/-- 推論：logits 數值。 -/
def gptLogitsValue (p : GPTParams v d ctx h) (ids : Array (Fin v))
    (hctx : ids.size ≤ ctx := by omega) :
    Except String (Mat ids.size v Float) := do
  let (v, _) ← (p.gptLogits ids hctx).run #[]
  pure v.toSTensor

/-- 損失圖：下一字元交叉熵。 -/
def gptLossGraph (p : GPTParams v d ctx h) (ids targets : Array (Fin v))
    (hctx : ids.size ≤ ctx := by omega)
    (hlen : targets.size = ids.size := by omega) : M (SVar []) := do
  let logits ← p.gptLogits ids hctx
  let y ← SVar.input (STensor.oneHot v targets)
  -- targets.size = ids.size 時形狀相同；hlen 供型別對齊
  let y' : SVar [ids.size, v] := hlen ▸ y
  SVar.crossEntropy logits y'

end GPTParams

/-! ### 純 STensor 注意力 / GPT block（設計 §2.4 形狀串接，含 layernorm）

與上方 autograd 版不同，這是無 tape 的前向建構塊示範：
變數序列長 `t`、固定 `d`、`4*d` 隱藏層，形狀全程由型別串接。 -/

/-- 單頭自注意力（純前向）：`Mat t d → Mat t d`。 -/
def attentionS {t d : Nat} (x : Mat t d Float)
    (wq wk wv wo : Mat d d Float) : Mat t d Float :=
  let q := x.matmul wq
  let k := x.matmul wk
  let v := x.matmul wv
  let scores := (q.matmul k.transpose).scale (1.0 / Float.sqrt d.toFloat)
  (STensor.softmaxRows scores).matmul v |>.matmul wo

/-- GPT block（pre-norm 風格示範，4d 前饋）：`Mat t d → Mat t d`。 -/
def gptBlockS {t d : Nat} (x : Mat t d Float)
    (wq wk wv wo : Mat d d Float)
    (w1 : Mat d (4 * d) Float) (w2 : Mat (4 * d) d Float)
    (g b : Vec d Float) (b1 : Vec (4 * d) Float) (b2 : Vec d Float) :
    Mat t d Float :=
  let h := STensor.layerNorm (x.add (attentionS x wq wk wv wo)) g b
  let f := ((h.matmul w1).addBias b1).relu.matmul w2 |>.addBias b2
  STensor.layerNorm (h.add f) g b

end NN
