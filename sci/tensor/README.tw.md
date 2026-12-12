# tensor：類 NumPy 的多維陣列函式庫

[English](README.md) | [繁體中文](README.tw.md)

純 Lean 實作的 `NDArray`（row-major 扁平存放），提供廣播、歸約、線性代數、矩陣分解、自動微分、稀疏矩陣、零拷貝 View 與可重現隨機陣列，API 對齊 NumPy/SciPy。只依賴 `lib`（`Tensor.Random` 的亂數核心、`eigC` 所需的複數）。

## 模組與功能

| 模組 | 內容 |
|---|---|
| `Tensor.Core` | `NDArray` 結構（shape + 扁平 data）、索引、`reshape`、`map`、`strides` |
| `Tensor.Ops` | 廣播逐元素運算、軸向歸約（`sumAxis`、`meanAxis`…）、統計（`var`、`std`、`cov`） |
| `Tensor.Linalg` | `matmul`、`dot`、`transpose`、`matvec` |
| `Tensor.Shape` | 建立（`linspace`、`eye`、`diag`、`arange`）、`sliceAxis`、`concatenate`、`squeeze`／`expandDims`、`permuteAxes`、`tile`、`repeatAxis`、`flip`、`roll`、`triu`／`tril`、`pad` |
| `Tensor.UFunc` | NumPy ufunc 風格：比較（`gt`／`lt`／`eqCmp`…，廣播成 `NDArray Bool`）、`logicalAnd/Or/Not`、`anyAll`／`allAll`／軸向版本、`nonzero`、`whereMask`、`tanh`／`sigmoid`、`maximum`／`minimum`、`arctan2` 等 |
| `Tensor.Matrix` | `det`、`inv`、`solve`（部分軸選主元的高斯消去）、`Cholesky`、`eye`／`diagFlat` |
| `Tensor.Decomp` | `qr`、`lu`、`svd`、`eig`（一般特徵值，QR＋反迭代）、`eigSym`（對稱矩陣） |
| `Tensor.CMatrix` | 複數矩陣：`toComplex`、四則、`cMatvec`、`eigC`（一般複數特徵分解，Wilkinson 位移 QR） |
| `Tensor.Numerics` | SciPy 風格數值功能：`convolve`、FFT（`fft`／`ifft`）、積分（`trapezoid`／`simpson`）、距離（歐氏／餘弦等）、多項式（`polyfit`／`polyval`）、內插（`interp`） |
| `Tensor.AutoDiff` | 反向模式自動微分：在 `AD.ADM` 單子中組合運算，`grad out xs` 取梯度（廣播的梯度自動縮回原形狀） |
| `Tensor.Sparse` | CSR 稀疏矩陣：稠密轉 CSR、CSR↔稠密、`csrMatvec`／`csrMatmat` |
| `Tensor.View` | 零拷貝步幅式 View：`View.ofDense`、鏈式 `slice`、`transpose`、`broadcast`；以 `toDense` 具體化 |
| `Tensor.Random` | PCG32 隨機陣列（純函數式狀態傳遞）：`rand`（U[0,1)）、`uniform`、`randn`、`bernoulliMask`、`randPerm`、`xavierUniform`、`heNormal` |

## 使用範例

```lean
import Tensor
open Tensor

def a : NDArray Float := (NDArray.ofList2D [[1.0, 2.0], [3.0, 4.0]]).toOption.get!

-- 廣播與歸約
#eval a.add (NDArray.scalar 10.0)  -- Except.ok [[11,12],[13,14]]（無 + 運算子多載）
#eval a.sumAxis 0                   -- 行加總 [4, 6]
#eval a.matmul a                    -- 矩陣乘法

-- 線性代數
#eval NDArray.det a                 -- Except.ok (-2)
#eval NDArray.inv a                 -- Except.ok [[-2,1],[1.5,-0.5]]

-- 隨機陣列（可重現）
#eval (rand #[3] (Lib.Rng.setSeed 42)).1
```

## 執行方式

```bash
# 在儲存庫根目錄執行
lake env lean --run sci/tensor/Demo.lean   # 完整示範：形狀、廣播、線性代數、分解、eigC、自動微分、稀疏、View、隨機
```

## 備註

- 所有運算都是樸素實作（稠密迴圈），速度遠慢於 NumPy，目標是學習與小型模型。
- 分解與求解器僅支援 Float；複數只涵蓋 `eigC` 所需的範圍。
- View 只是步幅等後設資料，不改基底陣列就會同步反映變化。
