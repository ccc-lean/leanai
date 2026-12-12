# tensor 功能藍圖（對齊 NumPy / SciPy）

本文件記錄 `tensor` 套件尚未支援、但 NumPy 或 SciPy 已有的重要功能，以及預計的實作順序。
已完成的功能見根目錄 `README.md` 與 `sci/tensor/Demo.lean`。

規劃原則：

- 不與 `rstat` 重疊（描述統計、分佈、檢定歸 rstat）。
- 不與 `nn` 重疊（自動微分、訓練歸 nn）。
- 全部純 Lean 實作，只用 `#eval` 或終端機文字輸出檢查，不繪圖。
- 演算法選擇以「正確、可驗證」優先，速度其次（與既有樸素實作一致）。

## 第一階段：索引與形狀（✅ 已完成）

NumPy 最核心的日常操作，目前只有 `row`/`col`，補齊後大部分程式才寫得動。

已於 `Tensor/Shape.lean` 實作並在 `sci/tensor/Demo.lean` 驗證：`sliceAxis`（含負索引；反轉用 `flip`，故 `step` 限定正整數）、`concatenate`、`squeeze`/`squeezeAxis`、`expandDims`、`permuteAxes`、`tile`（`reps` 長度需與維度相同）、`repeatAxis`（`repeat` 為 Lean 保留字）、`flip`、`roll`（支援負位移）、`triu`/`tril`（`k` 為 `Int`）、`pad`（所有軸兩側補常數）。

| 函數 | NumPy 對應 | 說明 |
|---|---|---|
| `sliceAxis` | `a[1:3, :, ::2]` | 沿軸切片：起點、終點、步長（負步長即反轉）；回傳新 NDArray |
| `concatenate` | `np.concatenate([a, b], axis)` | 任意軸串接（`vstack`/`hstack` 變成特例） |
| `squeeze` | `np.squeeze(a)` | 移除大小為 1 的維度（可指定軸） |
| `expandDims` | `np.expand_dims(a, axis)` | 插入大小為 1 的維度 |
| `permuteAxes` | `np.transpose(a, axes)` | 任意軸排列的廣義轉置（現有 `transpose` 是 `(1,0)` 特例） |
| `tile` | `np.tile(a, reps)` | 沿各軸重複 |
| `repeat` | `np.repeat(a, n, axis)` | 沿軸重複元素 |
| `flip` | `np.flip(a, axis)` | 沿軸反轉 |
| `roll` | `np.roll(a, shift, axis)` | 沿軸循環位移 |
| `triu` / `tril` | `np.triu` / `np.tril` | 上/下三角（含第 k 條對角線位移） |
| `pad` | `np.pad(a, width)` | 邊緣補值（常數模式即可） |

實作要點：切片與 permute 都能用現有 `strides`/`unravel` 的索引換算完成；先做「拷貝式」實作（不做 view/惰性），與現有設計一致。

## 第二階段：比較、邏輯與遮罩（✅ 已完成）

已於 `Tensor/UFunc.lean` 實作並在 `sci/tensor/Demo.lean` 驗證：`gt`/`ge`/`lt`/`le`/`eqCmp`/`neqCmp`（廣播，回傳 `NDArray Bool`，限定 Float）、`logicalAnd`/`logicalOr`/`logicalNot`、`anyAll`/`allAll`/`anyAxis`/`allAxis`、`nonzero`/`countNonzero`、`whereMask`、`tanh`/`sigmoid`/`sign`、`maximum`/`minimum`（廣播）、`arcsin`/`arccos`/`arctan`/`arctan2`。

| 函數 | NumPy 對應 | 說明 |
|---|---|---|
| `gt`/`ge`/`lt`/`le`/`eq`/`neq` | `a > b` 等 | 逐元素比較（支援廣播），回傳 `NDArray Bool` |
| `logicalAnd`/`logicalOr`/`logicalNot` | `&`、`\|`、`~` | Bool 陣列邏輯運算 |
| `anyAll` / `allAll` | `np.any` / `np.all` | 全域判斷 |
| `anyAxis` / `allAxis` | `np.any(a, axis)` | 沿軸判斷 |
| `nonzero` | `np.nonzero(a)` | 非零元素的多維索引 |
| `countNonzero` | `np.count_nonzero(a)` | 非零元素個數 |
| `whereMask` | `a[mask]` | 用 Bool 遮罩取值（回傳 1 維） |
| `tanh`/`sigmoid`/`sign` | — | 常用活化函數形 ufunc |
| `maximum`/`minimum` | `np.maximum` / `np.minimum` | 成對逐元素極值（支援廣播） |
| `arcsin`/`arccos`/`arctan`/`arctan2` | — | 反三角函數 |

## 第三階段：排序與集合（✅ 已完成）

已於 `Tensor/UFunc.lean` 實作並在 `sci/tensor/Demo.lean` 驗證：`sortAxis`、`argsortAll`、`argsortAxis`、`unique`、`searchsorted`（泛型 `[LT α]`，遞增排序；相同鍵值順序不定）。

| 函數 | NumPy 對應 | 說明 |
|---|---|---|
| `sortAxis` | `np.sort(a, axis)` | 沿軸排序 |
| `argsortAxis` | `np.argsort(a, axis)` | 沿軸排序索引（`argsortAll` 為攤平特例） |
| `unique` | `np.unique(a)` | 去重並排序（回傳 1 維） |
| `searchsorted` | `np.searchsorted(a, v)` | 在已排序陣列中插入位置 |

## 第四階段：線性代數補完（✅ 已完成；numpy.linalg / scipy.linalg）

已於 `Tensor/Decomp.lean` 實作並在 `sci/tensor/Demo.lean` 驗證：`lstsq`（SVD 截斷，命中 NumPy 文件範例 [1, -0.95]）、`pinv`（A @ pinv A = I）、`matrixPower`（快速冪，支援負次方）、`expm`（平方縮放 + 泰勒級數 20 項）、`slogdet`（奇異回 (0, -inf)）、`cond`（2 範數條件數）、`solveTriangular`（前/反向代回）。

| 函數 | 對應 | 說明 |
|---|---|---|
| `lstsq` | `np.linalg.lstsq` | 最小平方解 `x = V diag(1/σ) Uᵀ b`，直接用現有 `svd` |
| `pinv` | `np.linalg.pinv` | Moore-Penrose 偽反矩陣，同上由 SVD 組合 |
| `matrixPower` | `np.linalg.matrix_power` | 整數次方（快速冪；負次方用 `inv`） |
| `expm` | `scipy.linalg.expm` | 矩陣指數：Padé 近似或泰勒級數 + 平方縮放 |
| `slogdet` | `np.linalg.slogdet` | 行列式的對數（避免溢位），重用 `gaussElim` |
| `cond` | `np.linalg.cond` | 條件數 `σ_max / σ_min`，重用 `svd` |
| `solveTriangular` | `scipy.linalg.solve_triangular` | 三角矩陣求解（前/反向代回，O(n²)） |
| `schur` | `scipy.linalg.schur` | 實 Schur 形式，可由 `eigC` 的 QR 迭代順帶累積 Q |
| `sqrtm` | `scipy.linalg.sqrtm` | 矩陣平方根（經 Schur 形式） |

## 第五階段：SciPy 經典數值功能（✅ 已完成）

已於新模組 `Tensor/Numerics.lean` 實作並在 `sci/tensor/Demo.lean` 驗證：

- `convolve`（full/same/valid，命中 `np.convolve([1,2,3],[0,1,0.5])` = [0,1,2.5,4,1.5]）
- `fft`/`fftC`/`ifft`/`ifftC`（遞迴 Cooley-Tukey，長度需為 2 的冪；`fft([1,2,3,4])` = [10, -2+2i, -2, -2-2i]，ifft 完整還原）
- `trapz`（可給取樣點 x 或間距 dx）、`simpson`（偶數個等距區間；∫₀²x²dx = 8/3）
- `cdist`（euclidean / manhattan / cosine）
- `polyfit`（Vandermonde + lstsq，三點二次擬合精確得 [1,1,1]）、`polyval`（霍納法）、`polyvalOn`
- `interp`（線性內插，端點夾值，同 `np.interp`）

| 函數 | 對應 | 說明 |
|---|---|---|
| `convolve` | `scipy.signal.convolve` | 一維/二維摺積（'full'/'same'/'valid' 模式） |
| `fft` / `ifft` | `scipy.fft` | Cooley-Tukey FFT（複數，依賴 `complex` 套件；長度補 2 的冪） |
| `trapz` | `scipy.integrate.trapezoid` | 梯形積分 |
| `simpson` | `scipy.integrate.simpson` | 辛普森積分 |
| `cdist` | `scipy.spatial.distance.cdist` | 兩組向量的成對距離矩陣（歐氏/曼哈頓/餘弦） |
| `polyfit` | `np.polyfit` | 多項式擬合（用 `lstsq` + Vandermonde 矩陣） |
| `polyval` | `np.polyval` | 多項式求值 |
| `interp` | `np.interp` | 一維線性內插 |

## 第六階段（大型，部分完成）

- ✅ `tensordot` / `tensordotN` / `einsum`（已於 `Tensor/Numerics.lean`）：einsum 支援 1–2 個運算元的完整標籤收縮，包括批次維（`bij,bjk->bik` 批次矩陣乘法，已手算驗證）、省略 `->` 的推斷、收縮後加總；限制：不支援同運算元內重複標籤（對角線）。
- ✅ 稀疏矩陣（已於 `Tensor/Sparse.lean`）：CSR 壓縮列格式，含 `ofDense`/`toDense`（往返轉換）、`get`、`nnz`、`isValid`、`matvec`（O(nnz)）、`matmulDense`（CSR×稠密）、`matmul`（CSR×CSR）、`add`、`transpose`（CSR↔CSC 計數分散法），Demo 全數與稠密運算對照一致。
- ✅ tensor 自動微分（已於 `Tensor/AutoDiff.lean`）：操作級反向模式 AD（`StateT Tape (Except String)` 計算圖），支援 add/sub/mul/scale/matmul/exp/tanh/sigmoid/relu/sum，廣播梯度自動縮回原形狀（`unbroadcast`）；Demo 含梯度下降線性迴歸收斂至最小平方解。
- ✅ view/惰性求值（已於 `Tensor/View.lean`）：步幅式 View（`shape` + 可負 `strides` + `offset` + 底層陣列），`slice`/`flip`/`permute`/`expand`（步幅 0 廣播）/`row`/`col`/`squeezeAxis` 皆為 O(1) 後設資料操作，讀值時以 `get` 依步幅計算，`toDense` 物化拷貝；Demo 與稠密版 sliceAxis/flip/permuteAxes 逐一比對一致。
- 泛化 `Complex` 以外的元素型別：`eigC` 等目前綁定 `Complex Float`。

## 驗證方針

- 每階段完成後在 `sci/tensor/Demo.lean` 加文字示範，數值與手算或 NumPy/SciPy 對照。
- 線性代數類（lstsq、pinv、expm、schur、sqrtm）比照 `sci/rstat/tests/` 的做法：寫 `tests/Check.lean` 輸出高精度數值，用 Python + NumPy/SciPy 產生參考值逐項比對（相對誤差 1e-7 以內）。
- FFT 與 `ifft` 互為反運算、Parseval 定理、對已知訊號（常數、正弦）的頻譜檢查。

## 里程碑對照

| 階段 | 內容 | 對應 NumPy/SciPy 版圖 |
|---|---|---|
| ✅ 已完成 | 廣播、歸約、廣義轉置前的基本形狀、ufunc、det/inv/solve/cholesky/QR/LU/SVD/eig（實與複數） | numpy + numpy.linalg 核心 |
| 🔄 第一、二階段 | ~~切片、串接~~（✅）、~~遮罩、邏輯~~（✅） | numpy 日常操作補齊 |
| ⬜ 第三、四階段 | ~~排序~~（✅）、~~lstsq/pinv/expm 等~~（✅） | numpy.linalg + scipy.linalg 補完 |
| ⬜ 第五階段 | ~~FFT、積分、距離、多項式~~（✅） | scipy.signal/fft/integrate/spatial |
| ✅ 第六階段 | einsum、tensordot、AD、稀疏、view 全部完成 | 進階 |
