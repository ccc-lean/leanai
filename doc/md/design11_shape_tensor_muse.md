# 設計文件：形狀型別 Tensor（roadmap7 #11，完整版）

狀態：**待確認**（R5：先出完整設計，確認後才實作）
日期：2026-12-12
落點（建議）：`sci/tensor/Tensor/Typed.lean`（理由見 §6.1 與決策 S7）

本文件所有標示「已編譯驗證」的程式片段，都在 Lean 4.36.0 core-only 環境實際編譯過
（原型檔在 /tmp，未進 repo）；錯誤訊息是編譯器實際輸出，逐字貼上。
未驗證處會明說。

---

## 1. 目標與非目標

### 1.1 目標

把維度寫進型別，讓形狀錯誤在**編譯期**被抓到，而不是執行期：

```lean
def w1 : Mat 784 128 Float := ...
def mlpForward {b : Nat} (x : Mat b 784 Float) : Mat b 10 Float := ...
-- x.matmul w2   -- w2 : Mat 128 10，編譯錯誤：expected Mat 784 10
```

NumPy/PyTorch 的形狀錯誤只能執行期爆；這是 leanai「Python 能做的 Lean 也能做，
而且更安全」最有說服力的範例（roadmap7 #11）。

具體目標：

1. **形狀安全的核心運算**：matmul、transpose、elementwise、broadcast、reshape、
   concat/split、reduction、indexing/slicing，維度不相容即編譯錯誤。
2. **執行期零新成本**：底層仍是現有 `Tensor.NDArray`（`sci/tensor/Tensor/Core.lean`：
   `structure NDArray (α) where shape : Array Nat; data : Array α`），
   形狀型別只是型別層的包裝，證明欄位在執行期被抹除。
3. **與現有 NDArray 並存、互轉**：不改 NDArray 任何 API；邊界處有 checked 轉換
   （執行期檢查一次，之後型別保證）。
4. **nn 的 MLP/GPT 形狀型別版**（驗收）：`ai/nn/NN/Layers.lean` 的 MLP 與
   `ai/nn/NN/Transformer.lean` 的 GPT 用形狀型別重寫一版並行存在，
   batch/序列長度為型別變數。
5. **錯誤示範**：故意寫錯維度，展示編譯期錯誤訊息（§5 已有真實輸出）。

### 1.2 非目標

- **不取代 NDArray**：DataFrame、rstat、ml 等既有程式不動；形狀型別是加層。
- **不做完整 dependent 型別證明**：不證明數值正確性（那是 #12 可驗證函式庫的範圍，
  逐步附帶），只保證形狀。
- **不處理 ir 後端整合**：`ai/irnn` 有自己的 `IRNN.Tensor`（`ai/irnn/IRNN/Base.lean`，
  `abbrev Shape := Array Nat` + 自己的 Tensor 型別），與 `Tensor.NDArray` 是兩套。
  本設計先只包 NDArray；irnn 整合列為後續（決策 S8）。
- **不支援任意 rank 的所有運算**：任意 rank 的 permute/reduction/broadcast 在
  dependent 型別下成本陡升；完整版的定義是「nn/GPT 需要的運算全形狀安全 +
  通用運算盡量覆蓋」，不是 NumPy 全 API 形狀化。取捨見 §3、§7。

### 1.3 現況盤點（設計依據）

| 檔案 | 現況 |
|---|---|
| `sci/tensor/Tensor/Core.lean` | `NDArray α`：`shape : Array Nat` + `data : Array α`（row-major）；`isValid` 檢查 `size == data.size`，但**不變量不在型別裡**，任何人可建出 shape/data 不符的 NDArray |
| `sci/tensor/Tensor/Ops.lean` | `broadcastShape`/`zipWith`/`add`… 全部 `Except String`，形狀錯誤執行期才知道 |
| `sci/tensor/Tensor/Linalg.lean` | `transpose`、`matmul` 皆 `Except String`，且 matmul 只支援二維 |
| `sci/tensor/Tensor/Shape.lean` | **已存在**：NDArray 的執行期形狀操作（flatten/eye/vstack/sliceAxis…，254 行）。roadmap 寫的落點 `sci/tensor/Tensor/Shape.lean` 與它衝突，見 §6.1 |
| `ai/nn/NN/Autograd.lean` | tape 式 autograd：`Node { op, parents, value : NDArray Float }`、`Var { id, value }`，運算回 `StateT Tape (Except String)` |
| `ai/nn/NN/Layers.lean` | `Layer.linear (w b : NDArray Float)`，權重形狀 `[in, out]` 只寫在註解 |
| `ai/nn/NN/Transformer.lean` | `GPTConfig { vocab, dim, ctx }`，`paramShapes` 是 `List (Array Nat)`，形狀正確性靠慣例；`gptLogits` 內部大量 matmul/transpose/reshape |
| `ai/irnn/IRNN/*` | 獨立 Tensor + autograd，`GPTConfig` 同樣以 `paramShapes : List (Array Nat)` 描述 |

痛點實例：`NN.Transformer.paramShapes` 的順序/形狀註解（`0 E[V,d] 1 P[ctx,d]
2-5 Wq,Wk,Wv,Wo[d,d] 6 W1[d,4d]…`）完全靠人對齊；`gptLogits` 裡任何一處
transpose 寫反、維度接錯，都要跑到執行期才爆。形狀型別正是治這個。

---

## 2. 核心設計：形狀表示法

### 2.1 四種候選

**A. 型別層 `List Nat`**：`STensor (s : List Nat) (α : Type)`，如 `STensor [32, 784] Float`。

**B. rank-indexed `Vec Nat n`**：`STensor (n : Nat) (s : Vec Nat n) α`，rank 也進型別。

**C. 固定 rank 特化**：只做 `Vec n α`、`Mat m n α`（也許加 `Tensor3 b m n α`），
不做任意 rank。

**D. Nat 字面值 + OfNat**：維度用字面值專屬型別……這其實是 A/C 的記法層問題，
不是獨立方案：Lean 的 Nat 字面值本來就能直接出現在型別裡（`Mat 784 128 Float`），
不需要 OfNat 技巧。排除。

### 2.2 比較

| 面向 | A. List Nat | B. Vec Nat n | C. 固定 rank |
|---|---|---|---|
| 表達力 | 任意 rank | 任意 rank，rank 靜態已知 | ≤2（或 ≤3）維 |
| matmul 簽名 | 需 pattern 或別名 `Mat m n := STensor [m,n]` | 同 A 但多一層 Vec | 最自然：`Mat m k → Mat k n → Mat m n` |
| broadcast | 型別層函數對 List 遞迴（尾端對齊需 reverse，見 §2.4 實測） | 同 A，Vec 遞迴更彆扭 | 只需 addBias 等特化，簡單 |
| reshape | `prod s = prod t` 證明義務 | 同 A | 只能 Mat↔Vec 特化 |
| reduction（去一軸） | 型別層 `removeAt`，軸用 Fin | 同 A | sumRows/sumCols 特化 |
| elaboration 成本 | 低：List 字面值 unify 直接 | 中：Vec 建構子 unify + rank 等式 | 最低 |
| 錯誤訊息 | `STensor [256, 10]` vs `Mat 784 10`（實測 §5） | 多一層 `Vec.cons` 噪音 | 最乾淨：`Mat 128 10` vs `Mat 784 10` |
| dependent pattern matching 痛點 | 對 s 做 match 時需 generalize；多數運算用別名繞開 | 最痛：rank 等式 transport 處處 | 無 |
| GPT 需要的 3 維（batch, seq, dim）/ attention scores | ✅ | ✅ | ❌（除非加 Tensor3/4，特化爆炸） |
| core-only 可行性 | ✅ | Vec 需自定義（core 無 `Vec`，Mathlib 的 `Matrix`/`VecNotation` 不可用） | ✅ |

### 2.3 推薦：A + C 混合（List Nat 核心 + Vec/Mat 別名）

核心型別用 A（`STensor (s : List Nat) α`），日常 API 以 C 的別名呈現：

```lean
abbrev Vec (n : Nat) (α : Type) := STensor [n] α
abbrev Mat (m n : Nat) (α : Type) := STensor [m, n] α
abbrev Scalar (α : Type) := STensor [] α
```

理由：

- GPT/attention 需要 3 維（`[t, t]` scores、`[b, m, k]` batched matmul），純 C 不夠；
  A 一次到位，別名讓 90% 使用場景的簽名與錯誤訊息保持 C 的乾淨程度。
- B 的 rank 靜態性買不到東西：運算簽名本來就寫死 rank（matmul 吃 `[m,k]`），
  rank 錯誤在 A 也會被 unify 擋下；B 只多付 transport 成本。排除。
- List 字面值 `[32, 784]` 在型別位置 elaboration 便宜、顯示乾淨。

包裝方式（已編譯驗證）：

```lean
structure STensor (s : List Nat) (α : Type) where
  val : NDArray α
  shape_eq : val.shape = s.toArray
  valid : val.data.size = s.foldl (· * ·) 1
```

兩個證明欄位執行期抹除，`STensor` 執行期就是一個 `NDArray`（零成本包裝，
見 §7.4 的但書）。`valid` 把 NDArray 缺的不變量補進型別：
凡是 `STensor`，shape 與 data 長度必然一致。

內部運算的實作模式：呼叫現有 NDArray 運算（回 `Except`），但因形狀已由型別保證，
`Except` 分支不可能發生——實作時有三條路（決策 S6）：

1. **證明後安全取出**：證明 NDArray 運算在形狀相符時回 `ok`。最乾淨，但每個運算
   都要對 NDArray 實作做證明，成本高、且 NDArray 實作用 `!` 索引與 `Id.run` 迴圈，
   證明不便宜。
2. **unchecked 包裝**：內部函數直接構造 `STensor`，證明欄位用
   `unsafeCast`/axiom 式手段繞過。快，但引入信任邊界；若用 `sorry` 會污染
   `#print axioms`（#12 驗收要求無 `sorryAx`），必須用受控的 unsafe 機制並集中管理。
3. **繞過 Except 直接算 data**：形狀型別層自己實作 data 層運算（不呼叫 NDArray 的
   Except 版），證明欄位由構造直接給出（如原型 `add`/`addBias`/`reshape`）。
   重複實作但證明自然；matmul 這種重運算重複實作不划算。

**推薦混合**：便宜運算走 3（自己算 data，證明免費），重運算（matmul、linalg）
走 2 的受控 unchecked（單一模組、明確標示、附執行期 assert 版供 debug），
1 只用在少數值得證明的核心（如 reshape 原型已示範證明免費）。
原型中 `wrapUnchecked` 用 `sorry` 佔位——**正式實作不可用 sorry**，這點明說。

### 2.4 已編譯驗證的核心片段

以下全部實際編譯通過（Lean 4.36.0 core-only，原型以最小 NDArray 替身）：

```lean
def matmul {m k n : Nat} (a : Mat m k Float) (b : Mat k n Float) : Mat m n Float
def transpose {m n : Nat} (a : Mat m n α) : Mat n m α
def addBias {m n : Nat} (a : Mat m n Float) (b : Vec n Float) : Mat m n Float
def concatRows {m k n : Nat} (a : Mat m n α) (b : Mat k n α) : Mat (m + k) n α
def sumRows {m n : Nat} (a : Mat m n Float) : Vec n Float

-- MLP：batch 為型別變數 b，任意 batch 都成立，零證明
def mlpForward {b : Nat} (x : Mat b 784 Float) : Mat b 10 Float :=
  ((x.matmul w1).addBias b1).matmul w2 |>.addBias b2
```

**reshape 證明義務**（字面維度自動、符號維度使用者給證明）：

```lean
def reshape {s : List Nat} (a : STensor s α) (t : List Nat)
    (h : prod s = prod t := by decide) : STensor t α

def r1 : Mat 3 4 Float := (STensor.zeros [2, 6]).reshape [3, 4]        -- decide 自動
def r2 {m n : Nat} (a : Mat m n Float) : Mat n m Float :=
  a.reshape [n, m] (by simp [STensor.prod, Nat.mul_comm])               -- 符號維度手給
```

**broadcast**：先試 typeclass relation 版，實測失敗——instances 從頭對齊，
`Broadcast [4] [3,4] [3,4]` 無法合成（NumPy 是尾端對齊）。改用型別層函數
（reverse 後遞迴）+ 證明義務，實測通過：

```lean
def bcastRev : List Nat → List Nat → Option (List Nat)
  | [], t => some t
  | s, [] => some s
  | a :: s, b :: t =>
    if a == b then (bcastRev s t).map (a :: ·)
    else if a == 1 then (bcastRev s t).map (b :: ·)
    else if b == 1 then (bcastRev s t).map (a :: ·)
    else none

def bcast (s t : List Nat) : Option (List Nat) :=
  (bcastRev s.reverse t.reverse).map List.reverse

def badd {s t u : List Nat} (a : STensor s Float) (b : STensor t Float)
    (h : bcast s t = some u := by rfl) : STensor u Float

#check (badd (STensor.zeros [4]) (STensor.zeros [3, 4]) : STensor [3, 4] Float)  -- ✅
```

但 broadcast 錯誤訊息品質差（§5.2 實測），且符號維度（如 `[b,1]` + `[1,n]`，
b 為變數）時 `rfl` 過不了、需手證 `bcast [b,1] [1,n] = some [b,n]`，
證明不難但煩。**推薦分層**（決策 S3）：常用 pattern 給特化運算
（`addBias`、`addRow`、`addCol`、scalar 運算，簽名乾淨零證明），
通用 `badd` 保留給字面形狀場景。

**GPT block 形狀**（變數序列長 t、固定 dim d、`4*d` 隱藏層）實測編譯通過：

```lean
def attention {t d : Nat} (x : Mat t d Float)
    (wq wk wv wo : Mat d d Float) : Mat t d Float :=
  let q := x.matmul wq
  let k := x.matmul wk
  let v := x.matmul wv
  let scores := (q.matmul k.transpose).scale 0.125   -- Mat t t
  (softmaxRows scores).matmul v |>.matmul wo

def gptBlock {t d : Nat} (x : Mat t d Float) (wq wk wv wo : Mat d d Float)
    (w1 : Mat d (4*d) Float) (w2 : Mat (4*d) d Float)
    (g b : Vec d Float) (b1 : Vec (4*d) Float) (b2 : Vec d Float) : Mat t d Float :=
  let h := layerNorm (x.add (attention x wq wk wv wo)) g b
  let f := ((h.matmul w1).addBias b1).matmul w2 |>.addBias b2
  layerNorm (h.add f) g b
```

batched matmul、row 索引（`Fin m`）、slice（`start + len ≤ m := by omega` 自動）
亦實測通過。

### 2.5 命名

現有命名空間是 `Tensor.NDArray`。候選：`Tensor.STensor`（shape tensor）、
`Tensor.Typed`、`Tensor.ShapeTensor`，或直接讓 `Tensor` 本身成為形狀型別
（`Tensor [m,n] Float`，與 irnn 的 `IRNN.Tensor` 概念對齊但會與命名空間 `Tensor` 撞名——
Lean 允許型別與命名空間同名，如 `Tensor.Tensor`，但閱讀混淆）。
推薦 **`STensor`** + 別名 `Vec`/`Mat`/`Scalar`（決策 S7）。


---

## 3. API 完整清單

標記：✅ 已編譯驗證（原型）｜📐 設計已定、未原型驗證｜⚠️ 有已知難點，見註。

### 3.1 建立

| API | 簽名要點 | 備註 |
|---|---|---|
| `zeros`/`ones`/`full` | `(s : List Nat) → STensor s Float`，或 `Mat.zeros (m n)` | ✅ zeros |
| `scalar` | `α → Scalar α` | 📐 |
| `Vec.ofList` | `(xs : List α) → Vec xs.length α` | ✅ 長度自動進型別；顯示為 `Vec [1.0,2.0,3.0].length Float`，與 `Vec 3` defeq 但訊息不還原字面值 |
| `Mat.ofList2D` | `(rows : List (List α)) → Option (Σ m n, Mat m n α)` 或要求 `Vector (Vector α n) m` | ⚠️ List 版只能 existentially pack；要靜態形狀需 `Array`+長度證明或字面值矩陣語法（§5.3 可選 elaborator） |
| `eye` | `(n) → Mat n n Float` | 📐 |
| `arange`/`linspace` | `(n) → Vec n Float` | 📐 |
| `randn`/`xavierUniform` | 形狀由型別給，seed/rng 同現有 `Tensor.Random` | 📐 nn 初始化用 |
| `ofNDArray`（checked） | `(s) → NDArray α → Option (STensor s α)` | ✅ 邊界轉換，執行期查一次 |
| `ofNDArray!`（unchecked） | `NDArray α → STensor s α` | ⚠️ 信任邊界，僅內部/效能熱點，文件明示 |
| `toNDArray` | `STensor s α → NDArray α` | 📐 零成本（就是 `.val`） |

### 3.2 逐元素與 broadcast

| API | 簽名要點 | 備註 |
|---|---|---|
| `map` | `(α → β) → STensor s α → STensor s β` | 📐 |
| `add/sub/mul/div`（同形狀） | `STensor s Float → STensor s Float → STensor s Float` | ✅ add |
| `scale`、一元 ufunc（exp/log/tanh/sigmoid/relu…） | 形狀不變 | ✅ scale（形狀層）；對應 `Tensor.UFunc` 全表 |
| `addBias` | `Mat m n → Vec n → Mat m n` | ✅ nn 最常用 |
| `addRow`/`addCol` | `Mat m n → Vec n`/`Vec m → Mat m n` | 📐 |
| scalar 運算 | `STensor s Float → Float → STensor s Float` | 📐 |
| `badd` 等通用 broadcast | `bcast s t = some u` 證明義務（§2.4） | ✅ 字面形狀；⚠️ 符號維度需手證、錯誤訊息差 |
| 比較運算 | `STensor s Float → STensor s Float → STensor s Bool` | 📐 對應 UFunc 的 gt/lt/… |

### 3.3 矩陣運算

| API | 簽名要點 | 備註 |
|---|---|---|
| `matmul` | `Mat m k → Mat k n → Mat m n` | ✅ |
| `matvec`/`vecmat`/`dot` | `Mat m n → Vec n → Vec m` 等 | 📐 |
| `bmatmul` | `STensor [b,m,k] → STensor [b,k,n] → STensor [b,m,n]` | ✅ 簽名；實作需新寫（NDArray.matmul 只支援二維） |
| `transpose` | `Mat m n → Mat n m` | ✅ |
| `transposeLast2` | `STensor (s ++ [m,n]) → STensor (s ++ [n,m])` | ⚠️ List append 在型別裡 unify 彆扭；GPT 單頭不需要，多頭才需要。列二期 |
| `permute`（任意 rank） | 軸排列以 `List (Fin rank)` 給，結果形狀型別層計算 | ⚠️ 證明/計算成本高，列二期或不做（決策 S3） |
| `det`/`inv`/`solve` | `Mat n n → Float`/`Mat n n`；`Mat n n → Vec n → Vec n` | 📐 包 `Tensor.Matrix`；奇異仍是執行期問題，回 `Option`/`Except`（形狀安全 ≠ 數值安全） |
| `trace`/`norm` | `Mat n n → Float`、`STensor s Float → Float` | 📐 |

### 3.4 形狀操作

| API | 簽名要點 | 備註 |
|---|---|---|
| `reshape` | 證明義務 `prod s = prod t := by decide` | ✅ §2.4 |
| `flatten` | `STensor s α → Vec (prod s) α` | 📐 |
| `squeeze`/`unsqueeze` | 特化：`STensor [1,n] → Vec n`、`Vec n → Mat 1 n`/`Mat n 1` | 📐 任意軸版 ⚠️ |
| `concatRows`/`concatCols` | `Mat m n → Mat k n → Mat (m+k) n` | ✅ concatRows；顯示 `Mat (2+3) 5` 不自動化簡，與 `Mat 5 5` defeq |
| `splitRows` | `Mat (m+k) n → Mat m n × Mat k n` | 📐 型別寫成 `m+k` 才能拆；任意 Mat 拆需證明義務版 |
| `stack`（新軸） | `List (Mat m n)` → `STensor [k,m,n]`，k = list 長度 | ⚠️ 同 ofList2D 的 existential 問題 |
| `repeat`/`tile` | `Mat m n → (k) → Mat (k*m) n` 等特化 | 📐 |

### 3.5 Reduction 與索引

| API | 簽名要點 | 備註 |
|---|---|---|
| `sumAll`/`meanAll`/`maxAll` | `STensor s Float → Float` | 📐 |
| `sumRows`/`sumCols` | `Mat m n → Vec n`/`Vec m` | ✅ sumRows |
| `sumAxis`（任意軸） | 軸以 `Fin s.length` 給，結果 `removeAt s axis` 型別層計算 | ⚠️ 可做但簽名/訊息複雜；nn 只需 sumRows/sumCols 與 autograd 的 sumAxis（axis 為執行期 Nat，見 §4.3） |
| `meanRows`/`varRows` | layernorm 用 | 📐 |
| `get`（多維索引） | 索引型別 `∀ i, Fin (s.get i)` 之類 dependent tuple | ⚠️ 任意 rank 索引型別難寫難用；特化 `Mat.get (i : Fin m) (j : Fin n) : α`、`Vec.get (i : Fin n)` 📐 |
| `row`/`col` | `Mat m n → Fin m → Vec n` | ✅ row 簽名 |
| `sliceRows` | `(start len) (h : start + len ≤ m := by omega) → Mat len n` | ✅ omega 自動 discharge 字面值 |
| `gatherRows` | `Mat m n → Array (Fin m) → Mat k n`（k = 索引數，existential 或型別參數） | ⚠️ embedding 查表用；索引來自執行期資料，見 §4.4 |
| `argmaxRows` | `Mat m n → Vec m`（Nat） | 📐 |

### 3.6 nn 建構塊

| API | 簽名要點 | 備註 |
|---|---|---|
| `softmaxRows` | `Mat m n → Mat m n` | ✅ 簽名（原型僅形狀） |
| `logSoftmaxRows`、`crossEntropy` | `Mat b c → Vec b (Nat 標籤) → Scalar` | 📐 標籤值域（< c）不在型別裡，除非用 `Fin c` 標籤——可選 |
| `layerNorm` | `Mat m n → Vec n → Vec n → Mat m n` | ✅ 簽名 |
| `embedding` | `Mat v d → Array (Fin v) → Mat t d`（t = 索引數） | ⚠️ §4.4 |
| `causalMask` | `(t) → Mat t t` | 📐 取代 `NN.Transformer.causalMask` 的執行期形狀 |
| `oneHot` | `(v) → Array (Fin v) → Mat t v` | ⚠️ 同 embedding |

### 3.7 dtype

現有 NDArray 是 `NDArray α` 泛型（Float/Bool/Nat/Complex 都有用）。
STensor 保持 `STensor s α` 泛型，運算以 typeclass 約束（`Add α` 等），
nn 相關運算特化 Float。**不做** dtype 型別層編碼（Float32/16 區分）——
現有程式全是 Float（f64），ir 後端 f32 轉換在 FFI 邊界處理，不進型別。
（決策 S4）

---

## 4. 與 autograd/nn 整合

### 4.1 兩條路線

**路線甲：形狀型別只包前向值，autograd 不動。**
`NN.Var` 維持 `{ id, value : NDArray Float }`；形狀層提供
`SVar s := { var : Var, shape_eq : var.value.shape = s.toArray }` 包裝，
運算先驗證形狀（型別）、再呼叫既有 `NN.matmul` 等（回 `Except`，但不可能失敗）。
梯度仍是 `Array (NDArray Float)`，形狀由參數形狀決定、執行期對齊。

**路線乙：autograd 本身形狀型別化。**
`Var (s : List Nat)`、tape 節點 dependent 化。問題：tape 是異質列表
（每個節點形狀不同），`Tape := Array Node` 必須變成
`Array (Σ s, Node s)`，反向傳播每步都要 unpack existential 並證明
梯度形狀 = 父節點形狀——broadcast 的梯度還要 sum 回原形狀，
證明負擔爆炸。**不推薦**（決策 S5）。

推薦甲：形狀保證在「建圖 API」層，tape 內部維持執行期形狀。
這與 PyTorch 的實際分工相同（型別檢查在前端，引擎是動態的），
但前端檢查是編譯期而非執行期。

### 4.2 MLP 形狀版素描

```lean
structure Linear (i o : Nat) where
  w : Mat i o Float
  b : Vec o Float

def Linear.forward {b : Nat} (l : Linear i o) (x : SVar [b, i]) : NN.M (SVar [b, o]) := do
  let wv ← NN.paramS l.w          -- paramS : STensor s Float → M (SVar s)
  let bv ← NN.paramS l.b
  (← SVar.matmul x wv).addBias bv -- 形狀由型別串起來

structure MLP (i h o : Nat) where
  l1 : Linear i h
  l2 : Linear h o

def MLP.forward {b : Nat} (m : MLP i h o) (x : SVar [b, i]) : NN.M (SVar [b, o]) := do
  let y ← m.l1.forward x
  m.l2.forward (← SVar.relu y)
```

對照現況 `NN.Layers.Layer.linear (w b : NDArray Float)` +
`forwardLayers : List Layer → Var → M Var`：形狀版把 `List Layer` 換成
型別參數化的結構，層與層接錯維度在定義處就編譯失敗，
不再等 `forward` 跑到 matmul 才 `Except.error`。
代價：層數/寬度寫死在型別裡，`Sequential` 那種執行期組裝的彈性消失——
形狀版與動態版並存，各取所需（決策 S5）。

參數管理：現有 `layerParams : List Layer → List (NDArray Float)` +
`setLayerParams` 靠順序對齊。形狀版參數是結構欄位，
optimizer 更新需逐欄位套用（或提供 `mapParams` 泛型遍歷）。
checkpoint 存取（`NN.Checkpoint`）維持 NDArray 層，載入時 `ofNDArray` checked 轉換。

### 4.3 GPT 形狀版素描

`GPTConfig { vocab, dim, ctx }` 的三個 Nat 變成型別參數：

```lean
structure GPTParams (v d ctx : Nat) where
  emb  : Mat v d Float
  pos  : Mat ctx d Float
  wq wk wv wo : Mat d d Float
  w1   : Mat d (4 * d) Float
  b1   : Vec (4 * d) Float
  w2   : Mat (4 * d) d Float
  b2   : Vec d Float
  wout : Mat d v Float
  bout : Vec v Float
  -- biases / layernorm gains 同理

def gptLogits {v d ctx t : Nat} (p : GPTParams v d ctx)
    (ids : Array (Fin v)) (ht : t = ids.size) (hctx : t ≤ ctx := by omega)
    : NN.M (SVar [t, v])
```

取代 `paramShapes : List (Array Nat)` + 順序註解——參數形狀寫錯，
`GPTParams` 結構定義處就過不了。`gptBlock` 形狀串接已在 §2.4 原型驗證
（含 `4*d`）。注意 `hidden := 2 * dim`（現有 `GPTConfig.hidden`）與
`w1 : [d, 4d]`（paramShapes 註解）不一致的現況，形狀版會逼它統一——
這正是形狀型別的價值，但也意味重寫時要先確認哪個是對的。

autograd 的 `Op.sumAxis (axis : Nat)`、`Op.reshape`、`Op.gather` 是執行期參數；
路線甲下 SVar 層把軸寫死在運算簽名裡（如 `SVar.sumRows`），
底層仍產生 `sumAxis 0` 節點，不需改 tape。

### 4.4 核心張力：執行期才知道的維度

這是整個設計最關鍵的問題。維度分三類：

1. **編譯期常數**（784、128、vocab、dim）：直接進型別，零成本。✅
2. **符號維度**（batch `b`、序列長 `t`）：型別變數量化，
   `∀ b, Mat b 784 → Mat b 10`。函數定義處一次證明、所有 batch 適用。✅ 原型驗證。
3. **執行期值**（讀進來的資料有幾列、prompt 有幾個 token）：
   型別裡的 `b` 必須在某處被「實例化」為執行期數字。作法是**邊界打包**：

```lean
-- 已編譯驗證
def packBatch (a : NDArray Float) : Option (Σ b, Mat b 784 Float) :=
  match a.shape.toList with
  | [b, 784] => (STensor.ofNDArray [b, 784] a).map fun t => ⟨b, t⟩
  | _ => none

def runPacked (a : NDArray Float) : Option (Σ b, Mat b 10 Float) :=
  (packBatch a).map fun ⟨b, x⟩ => ⟨b, mlpForward x⟩
```

模式：**程式核心是符號維度的多型函數，邊界（IO/檔案/使用者輸入）做一次
existential 打包，unpack 後維度成為不透明但固定的型別變數，核心邏輯全程形狀安全。**
Sigma 型別的代價：unpack 後的 `b` 不能與其他獨立打包的 `b'` 混用
（型別上是不同變數）——這是正確的（它們真的可能不同），
但實務上「同一批資料的 X 與 y」必須一起打包，API 設計要引導這點
（如 `packDataset : NDArray → NDArray → Option (Σ b, Mat b 784 × Mat b 10)`）。

其他執行期維度場景：

- **embedding 查表**：`ids : Array (Fin v)`，長度 `t := ids.size` 是執行期值；
  結果 `Mat ids.size d`——把 `ids.size` 直接寫進型別即可（它是 Nat 項），
  下游以 `t` 量化銜接。標籤用 `Fin v` 順便保證不越界（現況 `oneHot (v) (ids : Array Nat)`
  無此保證）。
- **ctx 上限**：`t ≤ ctx` 是證明義務，字面值 omega 自動、執行期值需在邊界檢查後
  以 hypothesis 傳入（如 §4.3 的 `hctx`）。位置編碼 `pos : Mat ctx d` 取前 t 列
  用 `sliceRows`（§3.5，已驗證簽名），取代現況 `selectRows` 選擇矩陣技巧
  （或保留技巧、形狀型別化 `Mat t ctx`）。
- **動態 batch 訓練迴圈**：每批大小不同 → 每批重新 pack，核心 forward 多型。
  參數形狀不含 batch，不受影響。梯度形狀 = 參數形狀，固定。
- **生成（generate）**：序列逐步變長，`t` 每步 +1。形狀版每步型別都不同，
  迴圈必須在 existential 內進行（`Σ t, Mat t v` 狀態），或退回 NDArray 層生成、
  只在單步 forward 用形狀版。**這是形狀型別最彆扭的場景**，誠實列為限制；
  推薦後者（生成迴圈動態、單步靜態）。

### 4.5 梯度形狀

路線甲下梯度維持 `NDArray`，但可提供型別化存取：
參數 `p : STensor s Float` 的梯度以 `ofNDArray s` checked 取出，
optimizer 更新 `p.val - lr • grad` 後重新包裝（形狀不變，證明免費）。
broadcast 梯度的 sum-back 在既有 autograd 內部已處理（`NN.Autograd` 反向規則），
形狀層不介入。


---

## 5. 錯誤訊息示範（真實編譯輸出）

### 5.1 matmul 維度不符——訊息品質好

```lean
def bad1 : Mat 32 10 Float := (STensor.zeros [32, 784]).matmul (STensor.zeros [256, 10])
```

```
error: Application type mismatch: The argument
  STensor.zeros [256, 10]
has type
  STensor [256, 10] Float
but is expected to have type
  Mat 784 10 Float
in the application
  (STensor.zeros [32, 784]).matmul (STensor.zeros [256, 10])
```

符號維度接錯同樣清楚：

```lean
def bad4 {b : Nat} (x : Mat b 784 Float) : Mat b 10 Float := x.matmul w2  -- w2 : Mat 128 10
```

```
error: Application type mismatch: The argument
  w2
has type
  Mat 128 10 Float
but is expected to have type
  Mat 784 10 Float
```

### 5.2 broadcast / reshape——訊息品質差（已知問題）

```lean
def bad2 := badd (STensor.zeros [3, 4]) (STensor.zeros [5, 4])
```

```
error: could not synthesize default value for parameter 'h' using tactics
error: Tactic `rfl` failed: The left-hand side
  bcast [3, 4] [5, 4]
is not definitionally equal to the right-hand side
  some ?m.5
```

問題：結果形狀 `u` 是 metavariable，訊息沒說「3 與 5 不相容」。
reshape 則好一些：

```lean
def bad3 : Mat 3 5 Float := (STensor.zeros [2, 6]).reshape [3, 5]
```

```
error: Tactic `decide` proved that the proposition
  STensor.prod [2, 6] = STensor.prod [3, 5]
is false
```

### 5.3 改善計畫（實作期）

1. **delaborator**：`STensor [m, n] α` 顯示為 `Mat m n α`（目前 expected 顯示 Mat、
   actual 顯示 STensor，不對稱）。Lean core 的 `@[delab]` 可做。
2. **broadcast 專屬 elaborator/macro**：`badd` 改由 macro 展開，
   先在 elaboration 期算 `bcast`，失敗時拋自訂錯誤
   「broadcast: [3,4] 與 [5,4] 不相容（第 0 軸 3 ≠ 5）」。
   或退一步：通用 broadcast 只提供字面形狀版 + 特化運算覆蓋符號場景（§2.4 分層）。
3. **矩陣字面值語法**（可選）：`mat![[1,2],[3,4]] : Mat 2 2 Float`，
   elaborator 檢查各列等長並把形狀寫進型別，解決 `ofList2D` 的 existential 問題。
4. reshape 證明義務改名/加 doc：錯誤訊息已可讀，維持。

以上 1–3 未原型驗證，列入實作計畫第三期（§6.2），不擋核心交付。

---

## 6. 實作計畫

### 6.1 檔案佈局

roadmap 寫的落點 `sci/tensor/Tensor/Shape.lean` 已被 NDArray 執行期形狀操作占用
（254 行，`Tensor.Shape` 模組）。選項：

- **(a) 新檔 `sci/tensor/Tensor/Typed.lean`**（模組 `Tensor.Typed`）：零衝突，推薦。
- (b) 把形狀型別加進既有 `Shape.lean`：檔案變大、兩種抽象混雜。
- (c) 改名既有 `Shape.lean` 為 `ShapeOps.lean`，新設計佔 `Shape.lean`：
  動到既有 import，churn 不值得。

子模組規劃（依規模拆，避免單檔上千行）：

```
sci/tensor/Tensor/Typed.lean          -- STensor 核心、別名、轉換、建立
sci/tensor/Tensor/Typed/Ops.lean      -- elementwise/broadcast/reduction/形狀操作
sci/tensor/Tensor/Typed/Matrix.lean   -- matmul/bmatmul/transpose/linalg 包裝
ai/nn/NN/Typed.lean               -- SVar、Linear/MLP/GPT 形狀版（路線甲）
sci/tensor/tests/TypedCheck.lean      -- 正向測試
sci/tensor/tests/TypedNegative.lean   -- 負向測試（#guard_msgs 鎖定錯誤訊息）
ai/nn/tests/TypedCheck.lean       -- MLP/GPT 形狀版訓練 smoke test
```

`sci/tensor/Tensor.lean` 加 `import Tensor.Typed`（及子模組）；
lakefile 不需改（`lean_lib Tensor where srcDir := "tensor"` 已涵蓋）。

### 6.2 分期與規模估計

| 期 | 內容 | 估計 |
|---|---|---|
| 一 | 核心型別 + 轉換 + 建立 + elementwise/addBias + matmul/transpose + reshape/concat/split + sumRows/Cols + softmaxRows/layerNorm + 正/負向測試 | ~700 行 |
| 二 | SVar + Linear/MLP/GPT 形狀版 + 訓練 smoke test（MNIST 小批、GPT 小配置 loss 下降）+ 與動態版數值對照 | ~600 行 |
| 三 | 通用 broadcast elaborator、delaborator、矩陣字面值、bmatmul、gather/embedding、slice 完整版 | ~500 行 |
| 四（可選） | permute/任意軸 reduction、irnn 整合評估 | 待估 |

### 6.3 測試計畫

- **正向**：每個運算與 NDArray 版數值對照（同輸入、同輸出）；MLP/GPT 形狀版
  與現有動態版同 seed 同參數前向輸出一致、訓練 loss 軌跡一致（容差內）。
- **負向**：`#guard_msgs` 鎖定 §5 的錯誤訊息（matmul/addBias/reshape/broadcast
  各至少一例），確保「寫錯真的編譯不過」且訊息不退化。
  core-only 有 `#guard_msgs`（Lean 4.36 內建），不需 Mathlib。
- **邊界**：pack/unpack 往返、checked 轉換拒絕錯誤形狀、existential 資料集打包。
- **效能 sanity**：形狀版 MLP 前向 vs 動態版計時，確認包裝零成本（§7.4）。

### 6.4 驗收（對齊 roadmap）

1. nn 的 MLP/GPT 形狀型別版存在且訓練 smoke test 通過、與動態版數值對照一致。
2. 故意寫錯維度示範：編譯期錯誤訊息文件化（教學新增一節或附錄）。
3. `#print axioms` 無 `sorryAx`（unchecked 包裝若用 unsafe 機制，須在此揭露其
   axiom 足跡——見決策 S6，這是驗收的誠實性關鍵）。

---

## 7. 風險與限制

### 7.1 elaboration 成本

List 字面值形狀 unify 便宜（原型整檔編譯 ~1.7 秒，含 matmul 實作）。
風險在：`4*d`、`m+k`、`prod s` 這類符號項在深層運算鏈中累積，
unify 需要 defeq 檢查（`Mat (2+3) 5` vs `Mat 5 5` 靠 Nat 字面值化簡，OK；
`Mat (m+k) n` vs `Mat (k+m) n` 不 defeq，需證明改寫——concat 順序交換這類
操作會要求使用者 `cast`）。緩解：API 設計避免產生需要交換律的形狀項；
提供 `castShape` 輔助（證明 `s = t` 後轉換）。

### 7.2 證明負擔

- 字面維度：幾乎零（decide/rfl/omega 自動）。
- 符號維度：reshape、slice、broadcast 需手給證明；omega/simp 多半能解，
  但每處都是摩擦。緩解：特化運算覆蓋常用 pattern（addBias 等零證明），
  通用運算才要證明。
- dependent pattern matching：對形狀 List 做 match 的通用函數
  （任意軸 reduction/permute）需要 generalize motive，是已知痛點，
  故列二期/可選。

### 7.3 broadcast 複雜度

尾端對齊 + 符號維度 + 好錯誤訊息三者難兼得（§2.4、§5.2 實測）。
分層 API 是務實解：特化（零證明、訊息好）+ 通用（字面形狀、訊息普通）。
若使用者期待 NumPy 式任意 broadcast 零摩擦，這點要先講清楚。

### 7.4 效能

證明欄位抹除，`STensor` 執行期 = `NDArray` 包裝一層 structure。
Lean 編譯器對單欄位有效載荷的 structure 通常不額外配置（但不保證；
且 `.val` 投影在熱迴圈外，運算本體仍是 NDArray 的 Array 迴圈）。
§6.3 計時驗證。真正的效能瓶頸仍是 NDArray 本身（naive 實作），
形狀層不改變這點——README 已明示 naive 實作定位。

### 7.5 動態形狀場景

生成迴圈（§4.4）、執行期組裝的 Sequential、資料驅動的層寬——
這些場景形狀型別幫不上忙甚至礙事。定位是「與動態版並存」，
不是取代。文件與教學需明示何時用哪個。

### 7.6 ir 後端

irnn 的 Tensor 與 NDArray 是兩套型別、兩套 autograd。
形狀層先只包 NDArray/nn；irnn 若要形狀安全，需另包 `IRNN.Tensor`
（設計可複用，實作另計）或先統一兩套 Tensor（大工程，不在本項範圍）。
MPS/CPU 派發在 irnn 內部，形狀層不介入。

### 7.7 unchecked 包裝的信任邊界

§2.3 路線 2 若採用，形狀保證的強度 = unchecked 呼叫點的正確性。
必須：集中單一模組、逐處註解為何形狀必然正確、debug 版執行期 assert、
`#print axioms` 足跡揭露。替代是全證明（路線 1）但成本數倍——決策 S6 請確認取捨。

---

## 8. 待確認決策

- **S1 形狀表示法**：推薦 **List Nat 核心 + Vec/Mat/Scalar 別名**（§2.3）。
  替代：純固定 rank（無 3 維，GPT batched 受限）/ Vec Nat n（成本高無收益）。
- **S2 batch/序列維度**：推薦 **型別變數量化 + 邊界 existential 打包**（§4.4）。
  替代：固定編譯期 batch（簡單但每種 batch 重編譯、生成迴圈仍卡）。
- **S3 broadcast 範圍**：推薦 **分層**（addBias/addRow/addCol/scalar 特化 +
  通用 badd 字面形狀版）。替代：只做特化（最簡單）/ 全通用 + elaborator（最完整、最貴）。
- **S4 dtype**：推薦 **保持 α 泛型、nn 特化 Float、不編碼 f32/f16**（§3.7）。
- **S5 autograd 整合深度**：推薦 **路線甲**（SVar 包裝、tape 不動、形狀版 MLP/GPT
  與動態版並存）。替代：路線乙（tape dependent 化，成本爆炸，不推薦）。
- **S6 unchecked 包裝**：推薦 **混合**（便宜運算自算 data 證明免費；
  matmul/linalg 受控 unchecked + debug assert + axiom 足跡揭露）。
  替代：全證明（慢數倍）/ 全 unchecked（快但信任邊界大）。
- **S7 命名與落點**：推薦型別名 **`STensor`**、檔案 **`sci/tensor/Tensor/Typed.lean`**
  （避開既有 `Shape.lean`）。替代：`ShapeTensor` / 加進 `Shape.lean` / 改名既有檔。
- **S8 irnn 整合**：推薦 **本項不做**，只包 NDArray/nn；irnn 形狀化另列後續。
  替代：同步包 IRNN.Tensor（工作量約加倍）。

回覆方式：逐項回「照推薦」或調整；或整體「照推薦執行」。
確認後依 §6.2 分期實作，每期驗證後同步。

---

## 附錄：原型驗證紀錄

原型檔（/tmp，未進 repo）：`shape_proto.lean`（核心 + MLP + 打包 + broadcast）、
`shape_attn.lean`（attention/GPT block/bmatmul/row/sliceRows）、
`shape_err.lean`（故意錯誤，§5 輸出來源）。
以最小 NDArray 替身（shape+data+matmul+transpose）驗證型別機制，
未接真實 `Tensor.NDArray`——接真實 NDArray 時 `shape_eq`/`valid` 證明欄位
與運算實作需重新對齊，屬實作期工作，設計結論不受影響。
`wrapUnchecked` 原型用 `sorry` 佔位，正式實作禁止（§2.3、§7.7）。

## 已確認決策（2026-12-12，使用者確認：全部照推薦）

- **S1** List Nat 核心 + Vec/Mat/Scalar 別名
- **S2** 型別變數量化 + 邊界 existential 打包
- **S3** broadcast 分層（特化 + 通用字面形狀版）
- **S4** α 泛型、nn 特化 Float、不編碼 f32/f16
- **S5** 路線甲（SVar 包裝、tape 不動、並存）
- **S6** 混合 unchecked（便宜運算自證、matmul/linalg 受控 unchecked + debug assert + axiom 足跡揭露）
- **S7** `STensor` / `sci/tensor/Tensor/Typed.lean`
- **S8** irnn 整合本項不做
