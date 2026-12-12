import Tensor.Core
import Tensor.Ops
import Tensor.Linalg
import Tensor.Shape
import Tensor.UFunc
import Tensor.Matrix
import Tensor.Random

/-! ## 形狀型別 Tensor（roadmap7 #11，完整版）

把維度寫進型別：`Mat 784 128 Float` 與 `Mat 256 10 Float` 相乘是**編譯錯誤**，
不是執行期 `Except.error`。設計與決策（S1–S8，使用者已確認全部照推薦）見
`doc/md/design11_shape_tensor_muse.md`。

- **S1** 核心 `STensor (s : List Nat) α` + `Vec n` / `Mat m n` / `Scalar` 別名。
- **S2** batch/序列長用型別變數量化（`∀ b, Mat b 784 → Mat b 10`），
  執行期值在邊界以 existential 打包（`pack`，範例見測試與 demo）。
- **S3** broadcast 分層：`addBias`/`addCol` 等特化（零證明）+
  通用 `badd`（`bcast s t = some u` 證明義務，字面形狀 `rfl` 自動）。
- **S4** `α` 泛型，nn 相關運算特化 `Float`，不編碼 f32/f16。
- **S5** autograd 路線甲：`SVar` 包裝在 nn 層（`ai/nn/examples/TypedModels.lean`），
  tape 不動，與動態版並存。
- **S6** 混合 unchecked——實作結果比設計更強：**所有運算都由構造證明**
  （data 以 `Array.ofFn` 依目標形狀元素數建立，或由既有 data 映射，
  `valid` 證明免費），matmul/linalg 也不需要 unchecked 包裝；
  `det`/`inv`/`solve` 包 NDArray 版後以 checked 轉換收尾。
  唯一信任邊界是 `ofNDArray!`（checked 失敗即 `panic!`，執行期 assert 語意）。
  因此本模組**無自訂 axiom、無 sorry**；`#print axioms` 足跡見檔尾。
- **S7** 型別名 `STensor`，落點本檔（避開既有 `Tensor.Shape`）。
- **S8** 不整合 irnn（其 Tensor 是另一套型別）。

底層仍是 `Tensor.NDArray`（row-major 扁平 data）；兩個證明欄位執行期抹除，
`STensor` 執行期就是一個 `NDArray`。數值運算順序刻意與 NDArray 版一致
（如 matmul 的內積累加順序），同輸入得到逐位元相同結果（測試驗證）。

未做（設計列二期/可選，誠實列明）：任意 rank `permute`/`transposeLast2`、
`stack` 的 List 版（有 `stackRows` 函數版）、irnn 整合。
-/

namespace Tensor

namespace STensor

/-- 形狀的元素總數（各維度乘積；純量 `[]` 為 1）。 -/
def prod : List Nat → Nat
  | [] => 1
  | a :: s => a * prod s

theorem prod_nil : prod [] = 1 := rfl
theorem prod_cons (a : Nat) (s : List Nat) : prod (a :: s) = a * prod s := rfl
theorem prod_one_cons (s : List Nat) : prod (1 :: s) = prod s := by simp [STensor.prod]
end STensor

/-- 形狀型別張量：底層 `NDArray` + 形狀/長度證明（執行期抹除）。
    凡是 `STensor s α`，`val.shape = s.toArray` 且 data 長度必然為 `prod s`——
    補上 NDArray 缺的不變量。 -/
structure STensor (s : List Nat) (α : Type) where
  val : NDArray α
  shape_eq : val.shape = s.toArray
  valid : val.data.size = STensor.prod s

/-- 一維向量別名。 -/
abbrev Vec (n : Nat) (α : Type) := STensor [n] α

/-- 二維矩陣別名。 -/
abbrev Mat (m n : Nat) (α : Type) := STensor [m, n] α

/-- 純量（0 維）別名。 -/
abbrev Scalar (α : Type) := STensor [] α

namespace STensor

variable {s t u : List Nat} {α β : Type}

/-! ### 內部建構子（證明由構造給出） -/

/-- 由扁平 data 建構；呼叫端給長度證明。所有運算的共同出口。 -/
def ofData (data : Array α) (h : data.size = prod s) : STensor s α where
  val := { shape := s.toArray, data := data }
  shape_eq := rfl
  valid := h

/-- 由扁平索引函數建構：data 長度恰為 `prod s`，證明免費。 -/
def ofFn (f : Fin (prod s) → α) : STensor s α :=
  STensor.ofData (Array.ofFn f) (by simp)

/-- 扁平取值（索引由型別保證不越界，不需 `Inhabited α`）。 -/
def getFlat (a : STensor s α) (i : Fin (prod s)) : α :=
  a.val.data[i.val]'(by rw [a.valid]; exact i.isLt)

/-- 底層扁平 data。 -/
def data (a : STensor s α) : Array α := a.val.data

/-- 轉回動態 `NDArray`（零成本，就是 `.val`）。 -/
def toNDArray (a : STensor s α) : NDArray α := a.val

/-- 形狀相等時轉換（證明 `s = t` 後 cast）。 -/
def castShape (a : STensor s α) (h : s = t) : STensor t α :=
  h ▸ a

/-! ### 與 NDArray 互轉（邊界） -/

/-- Checked 轉換：執行期檢查形狀與 data 長度一次，之後型別保證。
    形狀不符或 data 長度不符回 `none`。 -/
def ofNDArray (s : List Nat) (a : NDArray α) : Option (STensor s α) :=
  if h1 : a.shape = s.toArray then
    if h2 : a.data.size = prod s then
      some { val := a, shape_eq := h1, valid := h2 }
    else none
  else none

instance [Inhabited α] : Inhabited (STensor s α) := ⟨ofFn fun _ => default⟩

/-- Unchecked 轉換（S6 信任邊界）：形狀不符即 `panic!`（執行期 assert 語意），
    不引入 axiom。僅供內部/效能熱點與已知正確的包裝點使用；
    一般邊界請用 `ofNDArray`。 -/
def ofNDArray! [Inhabited α] (s : List Nat) (a : NDArray α) : STensor s α :=
  match ofNDArray s a with
  | some t => t
  | none => panic! s!"STensor.ofNDArray!: 形狀不符，期望 {s}，得到 {a.shape}（data 長度 {a.data.size}）"

/-- 邊界打包（S2）：執行期形狀的 NDArray 打包成 existential，
    unpack 後形狀成為不透明但固定的型別變數，核心邏輯全程形狀安全。
    data 長度與形狀不符時回 `none`。 -/
def pack (a : NDArray α) : Option (Σ s, STensor s α) :=
  ofNDArray a.shape.toList a |>.map fun t => ⟨a.shape.toList, t⟩

/-! ### 建立 -/

/-- 以常數填滿。 -/
def full (s : List Nat) (v : α) : STensor s α :=
  ofFn fun _ => v

/-- 全零。 -/
def zeros [OfNat α 0] (s : List Nat) : STensor s α := full s 0

/-- 全一。 -/
def ones [OfNat α 1] (s : List Nat) : STensor s α := full s 1

/-- 純量。 -/
def scalar (v : α) : Scalar α := ofData #[v] rfl

/-- n 階單位矩陣。 -/
def eye (n : Nat) : Mat n n Float :=
  ofFn fun k => if k.val / n == k.val % n then 1.0 else 0.0

/-- 逐元素 U[0,1) 隨機（包裝 `Tensor.rand`，checked 轉換）。 -/
def rand (s : List Nat) (rng : Lib.Rng) : STensor s Float × Lib.Rng :=
  let (a, r) := Tensor.rand s.toArray rng
  (ofNDArray! s a, r)

/-- 常態隨機（包裝 `Tensor.randn`）。 -/
def randn (s : List Nat) (mean sd : Float) (rng : Lib.Rng) :
    STensor s Float × Lib.Rng :=
  let (a, r) := Tensor.randn s.toArray mean sd rng
  (ofNDArray! s a, r)

/-- Xavier 均勻初始化（包裝 `Tensor.xavierUniform`）。 -/
def xavierUniform (s : List Nat) (fanIn fanOut : Nat) (rng : Lib.Rng) :
    STensor s Float × Lib.Rng :=
  let (a, r) := Tensor.xavierUniform s.toArray fanIn fanOut rng
  (ofNDArray! s a, r)

/-- He 常態初始化（包裝 `Tensor.heNormal`）。 -/
def heNormal (s : List Nat) (fanIn : Nat) (rng : Lib.Rng) :
    STensor s Float × Lib.Rng :=
  let (a, r) := Tensor.heNormal s.toArray fanIn rng
  (ofNDArray! s a, r)


instance [ToString α] [Inhabited α] : ToString (STensor s α) := ⟨fun a => toString a.val⟩

instance [Repr α] : Repr (STensor s α) :=
  ⟨fun a _ => repr a.val⟩

instance [BEq α] : BEq (STensor s α) :=
  ⟨fun a b => a.val.data == b.val.data⟩


end STensor

variable {α : Type}

/-- 取出純量值。 -/
def Scalar.get (a : Scalar α) : α := a.getFlat ⟨0, by simp [STensor.prod]⟩

/-- 由 List 建立向量，長度自動進型別。 -/
def Vec.ofList (xs : List α) : Vec xs.length α :=
  STensor.ofData xs.toArray (by simp [STensor.prod])

/-- 由索引函數建立向量。 -/
def Vec.ofFn {n : Nat} (f : Fin n → α) : Vec n α :=
  STensor.ofData (Array.ofFn f) (by simp [STensor.prod])

/-- 由二維索引函數建立矩陣。 -/
def Mat.ofFn [Inhabited α] {m n : Nat} (f : Fin m → Fin n → α) : Mat m n α :=
  STensor.ofFn fun k =>
    let i := k.val / n
    let j := k.val % n
    if h : i < m ∧ j < n then f ⟨i, h.1⟩ ⟨j, h.2⟩
    else default

/-- 由二維 List 建立矩陣；各列等長才成功，形狀 existentially 打包。 -/
def Mat.ofList2D (rows : List (List α)) : Option (Σ m n, Mat m n α) :=
  match NDArray.ofList2D rows with
  | .error _ => none
  | .ok a =>
    match a.shape.toList with
    | [m, n] => (STensor.ofNDArray [m, n] a).map fun t => ⟨m, n, t⟩
    | _ => none

/-- `0, 1, …, n-1`。 -/
def arange (n : Nat) : Vec n Nat :=
  Vec.ofFn fun i => i.val

/-- 等差數列（含端點），公式與 `NDArray.linspace` 一致。 -/
def linspace (start stop : Float) (n : Nat) : Vec n Float :=
  Vec.ofFn fun i =>
    if n <= 1 then start
    else start + i.val.toFloat * ((stop - start) / (n - 1).toFloat)

/-- 向量取值（索引由型別保證不越界）。dot notation 用 `a.getVec i`
    （`Vec` 是 abbrev，head symbol 為 STensor）。 -/
def Vec.get {n : Nat} (a : Vec n α) (i : Fin n) : α :=
  a.getFlat ⟨i.val, by simp only [STensor.prod, Nat.mul_one]; exact i.isLt⟩

/-- 矩陣取值（dot notation：`a.get i j`，見 STensor.get）。 -/
def Mat.get [Inhabited α] {m n : Nat} (a : Mat m n α) (i : Fin m) (j : Fin n) : α :=
  a.val.data[i.val * n + j.val]!

namespace STensor

variable {s t u : List Nat} {α β γ : Type}

/-! ### 逐元素運算（同形狀） -/

/-- 逐元素映射（可改變元素型別）。 -/
def map (f : α → β) (a : STensor s α) : STensor s β :=
  ofData (a.val.data.map f) (by simp [a.valid])

/-- 同形狀逐元素二元運算。 -/
def zipWith (f : α → β → γ) (a : STensor s α) (b : STensor s β) : STensor s γ :=
  ofFn fun i => f (a.getFlat i) (b.getFlat i)

def add [Add α] (a b : STensor s α) : STensor s α := zipWith (· + ·) a b
def sub [Sub α] (a b : STensor s α) : STensor s α := zipWith (· - ·) a b
def mul [Mul α] (a b : STensor s α) : STensor s α := zipWith (· * ·) a b
def div [Div α] (a b : STensor s α) : STensor s α := zipWith (· / ·) a b
def neg [Neg α] (a : STensor s α) : STensor s α := a.map Neg.neg

instance [Add α] : Add (STensor s α) := ⟨add⟩
instance [Sub α] : Sub (STensor s α) := ⟨sub⟩
instance [Mul α] : Mul (STensor s α) := ⟨mul⟩
instance [Div α] : Div (STensor s α) := ⟨div⟩
instance [Neg α] : Neg (STensor s α) := ⟨neg⟩

/-- 乘以純量。 -/
def scale (a : STensor s Float) (c : Float) : STensor s Float := a.map (· * c)
/-- 加純量。 -/
def addScalar (a : STensor s Float) (c : Float) : STensor s Float := a.map (· + c)
/-- 減純量。 -/
def subScalar (a : STensor s Float) (c : Float) : STensor s Float := a.map (· - c)
/-- 除以純量。 -/
def divScalar (a : STensor s Float) (c : Float) : STensor s Float := a.map (· / c)

-- 一元 ufunc（對應 Tensor.UFunc，形狀不變）
def abs (a : STensor s Float) : STensor s Float := a.map Float.abs
def exp (a : STensor s Float) : STensor s Float := a.map Float.exp
def log (a : STensor s Float) : STensor s Float := a.map Float.log
def sqrt (a : STensor s Float) : STensor s Float := a.map Float.sqrt
def tanh (a : STensor s Float) : STensor s Float := a.map Float.tanh
def sigmoid (a : STensor s Float) : STensor s Float :=
  a.map (fun v => 1 / (1 + Float.exp (-v)))
def relu (a : STensor s Float) : STensor s Float :=
  a.map (fun v => if v > 0 then v else 0)
def gelu (a : STensor s Float) : STensor s Float :=
  a.map (fun v => 0.5 * v * (1 + Float.tanh (0.7978845608028654 * (v + 0.044715 * v * v * v))))
def sin (a : STensor s Float) : STensor s Float := a.map Float.sin
def cos (a : STensor s Float) : STensor s Float := a.map Float.cos
def floor (a : STensor s Float) : STensor s Float := a.map Float.floor
def ceil (a : STensor s Float) : STensor s Float := a.map Float.ceil
def round (a : STensor s Float) : STensor s Float := a.map Float.round
def sign (a : STensor s Float) : STensor s Float :=
  a.map (fun v => if v > 0 then 1 else if v < 0 then -1 else 0)
/-- 逐元素乘方（同形狀）。 -/
def power (a b : STensor s Float) : STensor s Float := zipWith Float.pow a b
/-- 限制在 [lo, hi]。 -/
def clip (a : STensor s Float) (lo hi : Float) : STensor s Float :=
  a.map fun x => max lo (min x hi)
/-- 逐元素選擇（同形狀版 `np.where`）。 -/
def select (cond : STensor s Bool) (a b : STensor s Float) : STensor s Float :=
  ofFn fun i => if cond.getFlat i then a.getFlat i else b.getFlat i
def maximum [Max α] (a b : STensor s α) : STensor s α := zipWith max a b
def minimum [Min α] (a b : STensor s α) : STensor s α := zipWith min a b

-- 比較運算（同形狀，結果 Bool 張量）
def gt (a b : STensor s Float) : STensor s Bool := zipWith (· > ·) a b
def ge (a b : STensor s Float) : STensor s Bool := zipWith (· ≥ ·) a b
def lt (a b : STensor s Float) : STensor s Bool := zipWith (· < ·) a b
def le (a b : STensor s Float) : STensor s Bool := zipWith (· ≤ ·) a b
def eqCmp (a b : STensor s Float) : STensor s Bool := zipWith (· == ·) a b
def neqCmp (a b : STensor s Float) : STensor s Bool := zipWith (· != ·) a b
def logicalAnd (a b : STensor s Bool) : STensor s Bool := zipWith (· && ·) a b
def logicalOr (a b : STensor s Bool) : STensor s Bool := zipWith (· || ·) a b
def logicalNot (a : STensor s Bool) : STensor s Bool := a.map not

/-! ### Broadcast：特化層（S3，零證明） -/

/-- 每列加偏置向量（nn 最常用）：`Mat m n + Vec n → Mat m n`。 -/
def addBias {m n : Nat} (a : Mat m n Float) (b : Vec n Float) : Mat m n Float :=
  ofFn fun k => a.getFlat k + b.val.data[k.val % n]!

/-- `addBias` 的別名（逐列加向量）。 -/
def addRow {m n : Nat} (a : Mat m n Float) (b : Vec n Float) : Mat m n Float :=
  addBias a b

/-- 每列減偏置向量。 -/
def subBias {m n : Nat} (a : Mat m n Float) (b : Vec n Float) : Mat m n Float :=
  ofFn fun k => a.getFlat k - b.val.data[k.val % n]!

/-- 逐行加向量：`Mat m n + Vec m → Mat m n`。 -/
def addCol {m n : Nat} (a : Mat m n Float) (b : Vec m Float) : Mat m n Float :=
  ofFn fun k => a.getFlat k + b.val.data[k.val / n]!

/-- 每列乘向量。 -/
def mulBias {m n : Nat} (a : Mat m n Float) (b : Vec n Float) : Mat m n Float :=
  ofFn fun k => a.getFlat k * b.val.data[k.val % n]!

/-- 逐行乘向量。 -/
def mulCol {m n : Nat} (a : Mat m n Float) (b : Vec m Float) : Mat m n Float :=
  ofFn fun k => a.getFlat k * b.val.data[k.val / n]!

/-! ### Broadcast：通用層（S3，證明義務）

型別層函數計算 broadcast 結果形狀（尾端對齊，reverse 後遞迴）；
字面形狀時 `h : bcast s t = some u` 以 `rfl` 自動 discharge，
符號維度需手給證明（如 `bcast [b,1] [1,n] = some [b,n]`）。
錯誤訊息品質普通（見設計 §5.2）；常用 pattern 請用上方特化運算。 -/

/-- reverse 後的 broadcast 合併（頭對齊）。 -/
def bcastRev : List Nat → List Nat → Option (List Nat)
  | [], t => some t
  | s, [] => some s
  | a :: s, b :: t =>
    if a == b then (bcastRev s t).map (a :: ·)
    else if a == 1 then (bcastRev s t).map (b :: ·)
    else if b == 1 then (bcastRev s t).map (a :: ·)
    else none

/-- NumPy 規則 broadcast 結果形狀；不相容回 `none`。 -/
def bcast (s t : List Nat) : Option (List Nat) :=
  (bcastRev s.reverse t.reverse).map List.reverse

/-- 通用 broadcast 二元運算。索引計算重用 NDArray 的 unravel/broadcastIndex，
    data 以目標形狀元素數建立，`valid` 由構造證明。 -/
def bzipWith [Inhabited α] [Inhabited β] (f : α → β → γ)
    (a : STensor s α) (b : STensor t β)
    (h : bcast s t = some u := by rfl) : STensor u γ :=
  let _ := h
  ofFn fun k =>
    let idx := NDArray.unravel u.toArray k.val
    f (a.val.data[NDArray.broadcastIndex s.toArray u.toArray idx]!)
      (b.val.data[NDArray.broadcastIndex t.toArray u.toArray idx]!)

def badd (a : STensor s Float) (b : STensor t Float)
    (h : bcast s t = some u := by rfl) : STensor u Float :=
  bzipWith (· + ·) a b h
def bsub (a : STensor s Float) (b : STensor t Float)
    (h : bcast s t = some u := by rfl) : STensor u Float :=
  bzipWith (· - ·) a b h
def bmul (a : STensor s Float) (b : STensor t Float)
    (h : bcast s t = some u := by rfl) : STensor u Float :=
  bzipWith (· * ·) a b h
def bdiv (a : STensor s Float) (b : STensor t Float)
    (h : bcast s t = some u := by rfl) : STensor u Float :=
  bzipWith (· / ·) a b h

/-- 廣播到目標形狀（證明義務同 `badd`）。 -/
def broadcastTo [Inhabited α] (a : STensor s α) (u : List Nat)
    (h : bcast s u = some u := by rfl) : STensor u α :=
  let _ := h
  ofFn fun k =>
    let idx := NDArray.unravel u.toArray k.val
    a.val.data[NDArray.broadcastIndex s.toArray u.toArray idx]!



/-! ### 矩陣運算 -/

/-- 矩陣乘法：`Mat m k → Mat k n → Mat m n`，內維度不符編譯錯誤。
    累加順序與 `NDArray.matmul` 一致，數值逐位元相同。 -/
def matmul [Add α] [Mul α] [OfNat α 0] [Inhabited α] {m k n : Nat}
    (a : Mat m k α) (b : Mat k n α) : Mat m n α :=
  ofFn fun idx =>
    let i := idx.val / n
    let j := idx.val % n
    (Array.range k).foldl (fun acc p => acc + a.val.data[i * k + p]! * b.val.data[p * n + j]!) (0 : α)

/-- 矩陣 × 向量。 -/
def matvec [Add α] [Mul α] [OfNat α 0] [Inhabited α] {m n : Nat}
    (a : Mat m n α) (v : Vec n α) : Vec m α :=
  Vec.ofFn fun i =>
    (Array.range n).foldl (fun acc p => acc + a.val.data[i.val * n + p]! * v.val.data[p]!) (0 : α)

/-- 向量 × 矩陣。 -/
def vecmat [Add α] [Mul α] [OfNat α 0] [Inhabited α] {m n : Nat}
    (v : Vec m α) (a : Mat m n α) : Vec n α :=
  Vec.ofFn fun j =>
    (Array.range m).foldl (fun acc p => acc + v.val.data[p]! * a.val.data[p * n + j.val]!) (0 : α)

/-- 內積。 -/
def dot [Add α] [Mul α] [OfNat α 0] [Inhabited α] {n : Nat}
    (a b : Vec n α) : α :=
  (Array.range n).foldl (fun acc i => acc + a.val.data[i]! * b.val.data[i]!) (0 : α)

/-- 外積。 -/
def outer [Mul α] [Inhabited α] {m n : Nat} (u : Vec m α) (v : Vec n α) : Mat m n α :=
  ofFn fun k => u.val.data[k.val / n]! * v.val.data[k.val % n]!

/-- 轉置。 -/
def transpose [Inhabited α] {m n : Nat} (a : Mat m n α) : Mat n m α :=
  ofFn fun k => a.val.data[(k.val % m) * n + k.val / m]!

/-- Batched matmul：`[b,m,k] @ [b,k,n] → [b,m,n]`（NDArray 無此運算，新實作）。 -/
def bmatmul [Add α] [Mul α] [OfNat α 0] [Inhabited α] {b m k n : Nat}
    (a : STensor [b, m, k] α) (c : STensor [b, k, n] α) : STensor [b, m, n] α :=
  ofFn fun idx =>
    let bi := idx.val / (m * n)
    let i := (idx.val % (m * n)) / n
    let j := idx.val % n
    (Array.range k).foldl
      (fun acc p => acc + a.val.data[bi * (m * k) + i * k + p]!
        * c.val.data[bi * (k * n) + p * n + j]!) (0 : α)

/-- Kronecker 積。 -/
def kron [Mul α] [Inhabited α] {m n p q : Nat}
    (a : Mat m n α) (b : Mat p q α) : Mat (m * p) (n * q) α :=
  ofFn fun k =>
    let i := k.val / (n * q)
    let j := k.val % (n * q)
    a.val.data[(i / p) * n + (j / q)]! * b.val.data[(i % p) * q + (j % q)]!

/-- 跡。 -/
def trace {n : Nat} (a : Mat n n Float) : Float :=
  (Array.range n).foldl (fun acc i => acc + a.val.data[i * n + i]!) 0

/-- Frobenius 範數。 -/
def norm (a : STensor s Float) : Float :=
  Float.sqrt (a.val.data.foldl (fun acc x => acc + x * x) 0)

/-- 行列式（包 `NDArray.det`；形狀安全，數值奇異性仍是執行期問題）。 -/
def det {n : Nat} (a : Mat n n Float) : Option Float :=
  (NDArray.det a.val).toOption

/-- 反矩陣（包 `NDArray.inv` + checked 轉換；奇異回 `none`）。 -/
def inv {n : Nat} (a : Mat n n Float) : Option (Mat n n Float) :=
  (NDArray.inv a.val).toOption.bind (ofNDArray [n, n])

/-- 解線性系統 `a x = b`（包 `NDArray.solve` + checked 轉換）。 -/
def solve {n : Nat} (a : Mat n n Float) (b : Vec n Float) : Option (Vec n Float) :=
  (NDArray.solve a.val b.val).toOption.bind (ofNDArray [n])

/-! ### 形狀操作 -/

/-- 改變形狀（元素總數不變）：字面維度證明 `by decide` 自動，
    符號維度需手給（如 `by simp [STensor.prod, Nat.mul_comm]`）。 -/
def reshape (a : STensor s α) (t : List Nat)
    (h : prod s = prod t := by decide) : STensor t α :=
  ofData a.val.data (by rw [a.valid, h])

/-- 攤平成向量。 -/
def flatten (a : STensor s α) : Vec (prod s) α :=
  ofData a.val.data (by simpa [prod] using a.valid)

/-- 前端加一維：`STensor s → STensor (1 :: s)`。 -/
def unsqueezeFront (a : STensor s α) : STensor (1 :: s) α :=
  ofData a.val.data (by rw [a.valid]; simp [prod])

/-- 去掉前端的 1 維。 -/
def squeezeFront (a : STensor (1 :: s) α) : STensor s α :=
  ofData a.val.data (by have := a.valid; simpa [prod] using this)

/-- `Mat 1 n → Vec n`。 -/
def squeezeRow {n : Nat} (a : Mat 1 n α) : Vec n α :=
  ofData a.val.data (by have := a.valid; simpa [prod] using this)

/-- `Mat m 1 → Vec m`。 -/
def squeezeCol {m : Nat} (a : Mat m 1 α) : Vec m α :=
  ofData a.val.data (by have := a.valid; simpa [prod] using this)

/-- `Vec n → Mat 1 n`。 -/
def unsqueezeRow {n : Nat} (a : Vec n α) : Mat 1 n α :=
  ofData a.val.data (by have := a.valid; simpa [prod] using this)

/-- `Vec n → Mat n 1`。 -/
def unsqueezeCol {n : Nat} (a : Vec n α) : Mat n 1 α :=
  ofData a.val.data (by have := a.valid; simpa [prod] using this)

/-- 沿列串接：`Mat m n → Mat k n → Mat (m+k) n`。 -/
def concatRows [Inhabited α] {m k n : Nat} (a : Mat m n α) (b : Mat k n α) :
    Mat (m + k) n α :=
  ofFn fun idx =>
    if idx.val < m * n then a.val.data[idx.val]!
    else b.val.data[idx.val - m * n]!

/-- 沿行串接：`Mat m n → Mat m k → Mat m (n+k)`。 -/
def concatCols [Inhabited α] {m n k : Nat} (a : Mat m n α) (b : Mat m k α) :
    Mat m (n + k) α :=
  ofFn fun idx =>
    let i := idx.val / (n + k)
    let j := idx.val % (n + k)
    if j < n then a.val.data[i * n + j]!
    else b.val.data[i * k + (j - n)]!

/-- 沿列拆分（型別寫成 `m + k` 才能拆）。 -/
def splitRows [Inhabited α] {m k n : Nat} (a : Mat (m + k) n α) :
    Mat m n α × Mat k n α :=
  (ofFn fun idx => a.val.data[idx.val]!,
   ofFn fun idx => a.val.data[m * n + idx.val]!)

/-- 沿行拆分。 -/
def splitCols [Inhabited α] {m n k : Nat} (a : Mat m (n + k) α) :
    Mat m n α × Mat m k α :=
  (ofFn fun idx => a.val.data[(idx.val / n) * (n + k) + idx.val % n]!,
   ofFn fun idx => a.val.data[(idx.val / k) * (n + k) + n + idx.val % k]!)

/-- 把 k 個矩陣堆成三維（函數版 stack，k 由型別給）。 -/
def stackRows [Inhabited α] {k m n : Nat} (f : Fin k → Mat m n α) :
    STensor [k, m, n] α :=
  ofFn fun idx => (f ⟨idx.val / (m * n), by
    have hk := idx.isLt
    simp only [prod, Nat.mul_one] at hk
    have hk2 : idx.val < (m * n) * k := by
      rw [Nat.mul_comm]; exact hk
    exact Nat.div_lt_of_lt_mul hk2⟩).val.data[idx.val % (m * n)]!

/-- 沿列重複 k 次。 -/
def repeatRows [Inhabited α] {m n : Nat} (a : Mat m n α) (k : Nat) :
    Mat (k * m) n α :=
  ofFn fun idx => a.val.data[idx.val % (m * n)]!

/-- 沿行重複 k 次。 -/
def repeatCols [Inhabited α] {m n : Nat} (a : Mat m n α) (k : Nat) :
    Mat m (k * n) α :=
  ofFn fun idx =>
    let i := idx.val / (k * n)
    let j := idx.val % (k * n)
    a.val.data[i * n + j % n]!

/-! ### Reduction -/

/-- 全部元素求和。 -/
def sumAll [Add α] [OfNat α 0] (a : STensor s α) : α :=
  a.val.data.foldl (· + ·) 0

/-- 全部元素求積。 -/
def prodAll [Mul α] [OfNat α 1] (a : STensor s α) : α :=
  a.val.data.foldl (· * ·) 1

/-- 全部元素平均。 -/
def meanAll (a : STensor s Float) : Float :=
  sumAll a / (prod s).toFloat

/-- 全部元素最大值（空張量回 `none`）。 -/
def maxAll [Max α] (a : STensor s α) : Option α := NDArray.maxAll a.val

/-- 全部元素最小值（空張量回 `none`）。 -/
def minAll [Min α] (a : STensor s α) : Option α := NDArray.minAll a.val

/-- 沿列求和（axis 0）：`Mat m n → Vec n`。累加順序與 NDArray.reduceAxis 一致。 -/
def sumRows {m n : Nat} (a : Mat m n Float) : Vec n Float :=
  Vec.ofFn fun j =>
    (Array.range m).foldl (fun acc i => acc + a.val.data[i * n + j.val]!) 0

/-- 沿行求和（axis 1）：`Mat m n → Vec m`。 -/
def sumCols {m n : Nat} (a : Mat m n Float) : Vec m Float :=
  Vec.ofFn fun i =>
    (Array.range n).foldl (fun acc j => acc + a.val.data[i.val * n + j]!) 0

/-- 沿列平均。 -/
def meanRows {m n : Nat} (a : Mat m n Float) : Vec n Float :=
  (sumRows a).map (· / m.toFloat)

/-- 沿行平均。 -/
def meanCols {m n : Nat} (a : Mat m n Float) : Vec m Float :=
  (sumCols a).map (· / n.toFloat)

/-- 沿列母體變異數。 -/
def varRows {m n : Nat} (a : Mat m n Float) : Vec n Float :=
  let μ := meanRows a
  Vec.ofFn fun j =>
    ((Array.range m).foldl
      (fun acc i => acc + (a.val.data[i * n + j.val]! - μ.val.data[j.val]!) ^ 2) 0)
      / m.toFloat

/-- 每列 argmax（回行索引）。 -/
def argmaxRows {m n : Nat} (a : Mat m n Float) : Vec m Nat :=
  Vec.ofFn fun i => Id.run do
    let mut best := 0
    for j in [1:n] do
      if a.val.data[i.val * n + j]! > a.val.data[i.val * n + best]! then
        best := j
    return best

/-- 移除第 i 軸後的形狀（型別層計算）。 -/
def removeAt (s : List Nat) (i : Fin s.length) : List Nat :=
  s.eraseIdx i.val

/-- 沿任意軸求和（軸以 `Fin s.length` 給，結果形狀型別層計算）。
    索引計算重用 NDArray 的 unravel/rawFlat。 -/
def sumAxis (a : STensor s Float) (axis : Fin s.length) :
    STensor (removeAt s axis) Float :=
  ofFn fun k =>
    let outShape := (removeAt s axis).toArray
    let oi := NDArray.unravel outShape k.val
    let n := s.toArray[axis.val]!
    let st := NDArray.strides s.toArray
    (Array.range n).foldl (fun acc i =>
      let full := oi.extract 0 axis.val ++ #[i] ++ oi.extract axis.val oi.size
      acc + a.val.data[NDArray.rawFlat st full]!) 0

/-- 沿任意軸平均。 -/
def meanAxis (a : STensor s Float) (axis : Fin s.length) :
    STensor (removeAt s axis) Float :=
  (sumAxis a axis).map (· / (s.toArray[axis.val]!).toFloat)

/-! ### 索引與切片 -/

/-- 矩陣取值（dot notation 入口：`a.get i j`）。 -/
def get [Inhabited α] {m n : Nat} (a : Mat m n α) (i : Fin m) (j : Fin n) : α :=
  a.val.data[i.val * n + j.val]!

/-- 向量取值（dot notation 入口：`a.getVec i`）。 -/
def getVec {n : Nat} (a : Vec n α) (i : Fin n) : α :=
  a.getFlat ⟨i.val, by simp only [prod, Nat.mul_one]; exact i.isLt⟩

/-- 取一列。 -/
def row [Inhabited α] {m n : Nat} (a : Mat m n α) (i : Fin m) : Vec n α :=
  Vec.ofFn fun j => a.val.data[i.val * n + j.val]!

/-- 取一行。 -/
def col [Inhabited α] {m n : Nat} (a : Mat m n α) (j : Fin n) : Vec m α :=
  Vec.ofFn fun i => a.val.data[i.val * n + j.val]!

/-- 切列：`Mat m n → Mat len n`，`start + len ≤ m` 字面值由 omega 自動。 -/
def sliceRows [Inhabited α] {m n : Nat} (a : Mat m n α) (start len : Nat)
    (h : start + len ≤ m := by omega) : Mat len n α :=
  let _ := h
  ofFn fun k => a.val.data[(start + k.val / n) * n + k.val % n]!

/-- 切行：`Mat m n → Mat m len`。 -/
def sliceCols [Inhabited α] {m n : Nat} (a : Mat m n α) (start len : Nat)
    (h : start + len ≤ n := by omega) : Mat m len α :=
  let _ := h
  ofFn fun k => a.val.data[(k.val / len) * n + start + k.val % len]!

/-- 依索引收集列（embedding 查表）：索引型別 `Fin m` 保證不越界，
    結果列數 = 索引數（執行期值寫進型別）。 -/
def gatherRows [Inhabited α] {m n : Nat} (a : Mat m n α) (idx : Array (Fin m)) :
    Mat idx.size n α :=
  ofFn fun k => a.val.data[(idx[k.val / n]?.map Fin.val |>.getD 0) * n + k.val % n]!

/-- Embedding 查表（`gatherRows` 別名，語意標示）。 -/
def embedding {v d : Nat} (table : Mat v d Float) (ids : Array (Fin v)) :
    Mat ids.size d Float :=
  gatherRows table ids

/-- One-hot 編碼：標籤 `Fin v` 保證不越界。 -/
def oneHot (v : Nat) (ids : Array (Fin v)) : Mat ids.size v Float :=
  ofFn fun k => if (ids[k.val / v]?.map Fin.val |>.getD 0) == k.val % v then 1.0 else 0.0

/-- 因果遮罩 `[t, t]`：未來位置 -1e9（與 `NN.causalMask` 數值一致）。 -/
def causalMask (t : Nat) : Mat t t Float :=
  ofFn fun k => if k.val % t ≤ k.val / t then 0.0 else -1.0e9

/-! ### nn 建構塊 -/

/-- 逐列 softmax（數值穩定：減列最大值）。 -/
def softmaxRows {m n : Nat} (a : Mat m n Float) : Mat m n Float :=
  ofFn fun k =>
    let i := k.val / n
    let mx := (Array.range n).foldl
      (fun acc j => max acc (a.val.data[i * n + j]!)) (a.val.data[i * n]!)
    let es := (Array.range n).map fun j => Float.exp (a.val.data[i * n + j]! - mx)
    es[k.val % n]! / es.foldl (· + ·) 0

/-- 逐列 log-softmax。 -/
def logSoftmaxRows {m n : Nat} (a : Mat m n Float) : Mat m n Float :=
  ofFn fun k =>
    let i := k.val / n
    let mx := (Array.range n).foldl
      (fun acc j => max acc (a.val.data[i * n + j]!)) (a.val.data[i * n]!)
    let s := (Array.range n).foldl
      (fun acc j => acc + Float.exp (a.val.data[i * n + j]! - mx)) 0
    (a.val.data[k.val]! - mx) - Float.log s

/-- LayerNorm（逐列，母體變異數）：`Mat m n → Vec n → Vec n → Mat m n`。
    註：動態版 NN 目前無 layernorm，此為形狀層新增建構塊。 -/
def layerNorm {m n : Nat} (a : Mat m n Float) (gain bias : Vec n Float)
    (eps : Float := 1e-5) : Mat m n Float :=
  ofFn fun k =>
    let i := k.val / n
    let j := k.val % n
    let μ := ((Array.range n).foldl (fun acc jj => acc + a.val.data[i * n + jj]!) 0)
      / n.toFloat
    let var := ((Array.range n).foldl
      (fun acc jj => acc + (a.val.data[i * n + jj]! - μ) ^ 2) 0) / n.toFloat
    (a.val.data[k.val]! - μ) / Float.sqrt (var + eps) * gain.val.data[j]!
      + bias.val.data[j]!

/-- 交叉熵損失（平均）：logits `[b, c]`，標籤以函數給（`Fin b → Fin c`，
    標籤值域由型別保證）。 -/
def crossEntropy {b c : Nat} (logits : Mat b c Float)
    (labels : Fin b → Fin c) : Float :=
  let lp := logSoftmaxRows logits
  let total := (Array.finRange b).foldl
    (fun acc i => acc + lp.val.data[i.val * c + (labels i).val]!) 0
  (-total) / b.toFloat

/-! ### 第四期（部分）：批次轉置 -/

/-- 批次矩陣轉置最後兩軸：`[b,m,n] → [b,n,m]`（attention 常用）。 -/
def transposeLast2 [Inhabited α] {b m n : Nat} (a : STensor [b, m, n] α) :
    STensor [b, n, m] α :=
  ofFn fun k =>
    let bi := k.val / (n * m)
    let r := k.val % (n * m)
    a.val.data[bi * (m * n) + (r % m) * n + r / m]!

end STensor

end Tensor

/-! ## Axiom 足跡揭露（S6，2026-12-12 量測）

設計原規劃 matmul/linalg 走「受控 unchecked + 自訂信任邊界」；
實作時發現所有運算皆可由構造證明（`Array.ofFn` 以目標形狀定大小、
或對既有 data 做 map），故**不需要任何自訂 axiom，也沒有 sorry**，
優於設計。唯一信任邊界是 `STensor.ofNDArray!`（形狀不符 panic，
不產生錯誤證明）與 `SVar.wrap` 的執行期 checked 驗證。

`#print axioms` 實測（僅標準三公理子集）：
- `STensor.matmul`：[propext]
- `STensor.reshape`：無
- `STensor.badd` / `softmaxRows` / `layerNorm` / `det`：
  [propext, Classical.choice, Quot.sound]
- `STensor.ofNDArray` / `pack`：[propext, Quot.sound]
-/
