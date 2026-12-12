import IRNN.Layers

/-! # IRNN 卷積層（im2col + matmul，建構在既有的 gather／matmul 之上）

啟動值的版面為「格子優先」的二維矩陣 `[B·H·W, C]`（列 = 某樣本的某格，欄 = 通道），
與 `Tensor` 的 row-major 一致。因此：

- 3×3 卷積（stride 1、padding 1）= 以 `gather` 做 im2col（超出邊界的位置用
  `gather` 既有的「超出範圍填 0」規則補零，反向時 `scatterAdd` 會忽略它們），
  得到 `[B·H·W, 9·C]`，再接一個 `Linear`（權重 `[9·C, F]`）。
- 1×1 卷積 = 直接接 `Linear`。

權重與 `Linear` 相同，因此參數、Adam 與存檔都可沿用 `Linear`。 -/

namespace IRNN
open IR

/-- 3×3、padding 1 的 im2col 索引。輸入 `[B·H·W, C]`，輸出 `[B·H·W, 9·C]`；
    欄 `kk·C + c` 對應鄰格 (h+kh−1, w+kw−1) 的通道 c。超出邊界者指向哨兵值 `B·H·W·C`（填 0）。 -/
def im2colIdx3 (B H W C : Nat) : Array Nat :=
  let sentinel := B * H * W * C
  (Array.range (B * H * W * (9 * C))).map fun k =>
    let q := k / (9 * C)                 -- 輸出列：n·H·W + h·W + w
    let col := k % (9 * C)
    let kk := col / C
    let c := col % C
    let n := q / (H * W)
    let rem := q % (H * W)
    let h : Int := ((rem / W : Nat) : Int) + ((kk / 3 : Nat) : Int) - 1
    let w : Int := ((rem % W : Nat) : Int) + ((kk % 3 : Nat) : Int) - 1
    if 0 ≤ h && h < (H : Int) && 0 ≤ w && w < (W : Int) then
      ((n * H + h.toNat) * W + w.toNat) * C + c
    else sentinel

/-- 3×3 卷積（stride 1、padding 1）。`l` 的權重形狀為 `[9·C, F]`。 -/
def conv3x3 (l : Linear) (x : Var) (B H W C : Nat) : M Var := do
  let g ← gatherV x (im2colIdx3 B H W C) #[B * H * W, 9 * C]
  l.forward g

/-- 1×1 卷積：對每個格子做同一個線性變換，`l` 的權重形狀為 `[C, F]`。 -/
def conv1x1 (l : Linear) (x : Var) : M Var :=
  l.forward x

end IRNN
