# 第 1 章：Tensor — 多維陣列（對應 NumPy）

> **對應 Python 套件**：NumPy（＋一點 SciPy）
> **前置**：[00-getting-started.md](00-getting-started.md)（會用 `lake env lean --run` 跑程式即可）
> **原始碼**：`sci/tensor/`，模組名 `Tensor`

## 學完能做什麼

- 建立一維、二維、多維陣列，知道 `shape` 是什麼
- 用廣播（broadcasting）把不同形狀的陣列相加，不必寫迴圈
- 沿軸歸約（加總、平均），做矩陣乘法、行列式、反矩陣、解線性方程組
- 產生**可重現**的隨機陣列（同種子同結果），這是之後所有模型訓練的基礎

## 核心概念

### 直覺：陣列就是「有形狀的一串數字」

想像一張成績表：2 個學生、3 科成績。它在電腦裡可以攤平成一串
`[1, 2, 3, 4, 5, 6]`，再附上形狀 `#[2, 3]`（2 列 × 3 行），
就知道哪三個數字屬於同一個學生。leanai 的 `NDArray α` 正是這樣：
`shape : Array Nat` 加上攤平的 `data : Array α`（row-major，先列後行）。
`α` 可以是 `Float`、`Int`、`Bool` 等。

和 NumPy 最大的不同有兩點，先講清楚免得踩坑：

1. **沒有運算子多載**：不能寫 `a + b`，要寫 `a.add b`、`a.mul b`。
2. **會失敗的運算回傳 `Except String`**：形狀不合、矩陣奇異等錯誤
   不是丟例外，而是回傳 `.error "訊息"`。所以範例裡有個小幫手
   `must`，把 `Except` 轉成 `IO`（失敗就印錯誤並中止）；
   你在自己的程式裡也可以用 `match ... with | .ok v => ... | .error e => ...`
   逐一處理。

### 廣播：小陣列自動「複製」去配合大陣列

`2×3` 陣列加上長度 3 的向量 `[10, 20, 30]`：向量會被當成
「每一列都加同一組偏移」，結果還是 `2×3`。純量（`NDArray.scalar 100.0`，
形狀 ` #[]`）則加到每個元素上。這和 NumPy 的規則相同：
從最右邊的軸開始對齊，長度 1（或缺席）的軸自動擴張；
對不齊就回傳 `.error`。

### 軸（axis）：歸約時「消掉哪一個方向」

`sumAxis 0` 是沿著第 0 軸（列的方向）加總，結果每個行剩一個數
（行加總）；`sumAxis 1` 則是每列加總。記法：被指定的軸會消失。

### 隨機：狀態自己傳，結果才可重現

leanai 的亂數核心是 `Lib.Rng`（PCG32）。它不是全域狀態，
而是一個值：`Lib.Rng.setSeed 42` 造出產生器，
每次抽樣回傳 `(結果, 新的產生器)`，下一次要用新的那個。
好處是同種子必同序列，實驗可重現；代價是要自己把狀態傳下去
（範例裡的 `rng1`）。`Tensor.Random` 的 `rand`（均勻 [0,1)）、
`randn`（常態）、`randPerm`（洗牌排列）都遵守這個模式。

## 完整可跑範例

存成 `tut01.lean`，在 leanai 根目錄執行
`lake env lean --run tut01.lean`：

```lean
import Tensor

open Tensor

def must {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok v => pure v
  | .error msg => throw (IO.userError msg)

def main : IO Unit := do
  -- 建立：二維陣列（ofList2D 會檢查每列等長，所以回傳 Except）
  let a ← must (NDArray.ofList2D [[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]])
  IO.println s!"a = {a}"
  IO.println s!"a.shape = {a.shape}, a.ndim = {a.ndim}, a.size = {a.size}"
  IO.println s!"linspace 0 1 5 = {NDArray.linspace 0 1 5}"
  IO.println s!"eye 3 = {NDArray.eye 3}"
  IO.println s!"zeros #[2,2] = {NDArray.zeros (α := Float) #[2, 2]}"

  -- 廣播：2x3 加上長度 3 的向量，每列都加同一組偏移
  let offset := NDArray.ofList [10.0, 20.0, 30.0]
  let b ← must (a.add offset)
  IO.println s!"a + [10,20,30]（廣播）= {b}"
  -- 純量廣播：先做成 scalar 再加
  let c ← must (a.add (NDArray.scalar 100.0))
  IO.println s!"a + 100（純量廣播）= {c}"
  IO.println s!"scale a 2 = {NDArray.scale a 2}"

  -- 歸約
  IO.println s!"sumAll a = {NDArray.sumAll a}, mean a = {NDArray.mean a}"
  let colSum ← must (a.sumAxis 0)
  let rowSum ← must (a.sumAxis 1)
  IO.println s!"sumAxis 0（行加總）= {colSum}"
  IO.println s!"sumAxis 1（列加總）= {rowSum}"

  -- 線性代數
  let m ← must (NDArray.ofList2D [[4.0, 2.0], [1.0, 3.0]])
  let mm ← must (m.matmul m)
  IO.println s!"m @ m = {mm}"
  IO.println s!"det m = {← must (NDArray.det m)}"
  let inv ← must (NDArray.inv m)
  IO.println s!"inv m = {inv}"
  let x ← must (NDArray.solve m (NDArray.ofList [1.0, 1.0]))
  IO.println s!"solve m [1,1] = {x}   -- 解 m x = [1,1]"

  -- 隨機：種子固定 => 可重現；狀態要自己傳下去
  let (r1, rng1) := rand #[3] (Lib.Rng.setSeed 42)
  let (r2, _) := rand #[3] rng1
  let (r1again, _) := rand #[3] (Lib.Rng.setSeed 42)
  IO.println s!"rand #[3] seed=42 = {r1}"
  IO.println s!"接著抽下一組 = {r2}"
  IO.println s!"同種子重抽相同 = {r1.data == r1again.data}"
  let (g, _) := randn #[4] 0 1 (Lib.Rng.setSeed 7)
  IO.println s!"randn #[4] seed=7 = {g}"
  let (perm, _) := randPerm 8 (Lib.Rng.setSeed 3)
  IO.println s!"randPerm 8 = {perm}"
```

預期輸出（浮點數固定印 6 位小數）：

```text
a = [1.000000, 2.000000, 3.000000]
[4.000000, 5.000000, 6.000000]
a.shape = #[2, 3], a.ndim = 2, a.size = 6
linspace 0 1 5 = [0.000000, 0.250000, 0.500000, 0.750000, 1.000000]
eye 3 = [1.000000, 0.000000, 0.000000]
[0.000000, 1.000000, 0.000000]
[0.000000, 0.000000, 1.000000]
zeros #[2,2] = [0.000000, 0.000000]
[0.000000, 0.000000]
a + [10,20,30]（廣播）= [11.000000, 22.000000, 33.000000]
[14.000000, 25.000000, 36.000000]
a + 100（純量廣播）= [101.000000, 102.000000, 103.000000]
[104.000000, 105.000000, 106.000000]
scale a 2 = [2.000000, 4.000000, 6.000000]
[8.000000, 10.000000, 12.000000]
sumAll a = 21.000000, mean a = 3.500000
sumAxis 0（行加總）= [5.000000, 7.000000, 9.000000]
sumAxis 1（列加總）= [6.000000, 15.000000]
m @ m = [18.000000, 14.000000]
[7.000000, 11.000000]
det m = 10.000000
inv m = [0.300000, -0.200000]
[-0.100000, 0.400000]
solve m [1,1] = [0.100000, 0.300000]   -- 解 m x = [1,1]
rand #[3] seed=42 = [0.381379, 0.611600, 0.861195]
接著抽下一組 = [0.006375, 0.563481, 0.120713]
同種子重抽相同 = true
randn #[4] seed=7 = [-0.808809, 0.248039, 2.059747, -0.139119]
randPerm 8 = #[0, 2, 3, 4, 6, 7, 1, 5]
```

### 解說

- `ofList2D` 回傳 `Except`，因為各列長度不一致時建不出矩陣；
  `ofList` 建一維陣列不會失敗，直接回傳陣列。
- `zeros` 需要註明元素型別 `(α := Float)`，因為光看 `#[2, 2]`
  猜不出要裝什麼型別的 0。`ones`、`full shape v` 同理。
- `matmul` 是矩陣乘法（NumPy 的 `@`），`mul` 才是逐元素相乘，別搞混。
- `solve m b` 直接解 `m x = b`，比先求 `inv` 再相乘更穩、更快。
- 隨機部分注意 `r2` 是用 `rng1`（抽完 `r1` 後的狀態）抽的，
  所以和 `r1` 不同；用同種子重抽則完全相同。

## 常用 API 表

| 用途 | leanai | NumPy 對照 |
|---|---|---|
| 一維建立 | `NDArray.ofList [1.0, 2.0]` | `np.array([1.,2.])` |
| 二維建立 | `NDArray.ofList2D [[1.0,2.0],[3.0,4.0]]`（Except） | `np.array([[1,2],[3,4]])` |
| 零／一／填滿 | `NDArray.zeros #[2,3]`、`ones`、`full shape v` | `np.zeros((2,3))` 等 |
| 等差數列 | `NDArray.linspace 0 1 5`、`NDArray.arange n` | `np.linspace`、`np.arange` |
| 單位矩陣 | `NDArray.eye 3` | `np.eye(3)` |
| 形狀資訊 | `a.shape`、`a.ndim`、`a.size`、`a.data` | `a.shape`、`a.ndim`、`a.size` |
| 改形狀 | `a.reshape #[3,2]`（Except） | `a.reshape(3,2)` |
| 逐元素四則 | `a.add b`、`a.sub b`、`a.mul b`、`a.div b`（皆 Except、支援廣播） | `a+b` 等 |
| 純量倍乘 | `NDArray.scale a 2` | `a*2` |
| 逐元素函數 | `NDArray.exp a`、`NDArray.sqrt a`、`a.map f` | `np.exp(a)` |
| 全部歸約 | `NDArray.sumAll a`、`NDArray.mean a`、`NDArray.prodAll a` | `a.sum()`、`a.mean()` |
| 沿軸歸約 | `a.sumAxis 0`（Except） | `a.sum(axis=0)` |
| 矩陣乘法 | `a.matmul b`（Except）、`NDArray.dot u v` | `a @ b`、`np.dot` |
| 轉置 | `a.transpose`（Except） | `a.T` |
| 行列式／反矩陣／解方程 | `NDArray.det m`、`NDArray.inv m`、`NDArray.solve m b`（皆 Except） | `np.linalg.det/inv/solve` |
| 切片／拼接 | `NDArray.sliceAxis a axis start stop`、`NDArray.concatenate a b axis`、`vstack`、`hstack` | `a[1:3]`、`np.concatenate` |
| 均勻隨機 | `rand shape rng` → `(陣列, 新 rng)` | `np.random.rand` |
| 常態隨機 | `randn shape mean sd rng` | `np.random.randn` |
| 洗牌排列 | `randPerm n rng` → `(Array Nat, 新 rng)` | `np.random.permutation` |
| 種子 | `Lib.Rng.setSeed 42` | `np.random.seed(42)`（但 leanai 是傳狀態） |

更進階的（QR/SVD/特徵分解 `NDArray.qr`、`svd`、`eig`、自動微分 `AD`、
稀疏矩陣 `CSR`、零拷貝 `View`、FFT/卷積）都在同一個 `import Tensor` 裡，
範例見 `sci/tensor/examples/Demo.lean`。

## 練習題

1. **每科平均**：用範例的 `a`（想像成 2 學生 × 3 科），算出每科的平均分
   與每位學生的總分。
   *提示*：`sumAxis` 後再 `NDArray.scale` 除以人數；或直接對行加總結果縮放。
2. **驗證反矩陣**：算 `m.matmul (← must (NDArray.inv m))`，確認約等於 `eye 2`。
   *提示*：浮點誤差下不會恰好是 1 和 0，印出來看小數位即可。
3. **可重現洗牌**：用 `randPerm 10 (Lib.Rng.setSeed 1)` 抽兩次，
   一次沿用回傳的新 rng、一次重設種子，比較結果並解釋差異。
   *提示*：回傳型別是 `Array Nat × Lib.Rng`，用 `.1`、`.2` 或 pattern match 拆開。

## 下一步

陣列是「純數字」的世界；真實資料還有欄位名、字串、缺值——
那是表格的工作：[02-dataframe.md](02-dataframe.md)。
回到目錄：[README.md](README.md)。
