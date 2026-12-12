# ir 功能藍圖（Cranelift / LLVM IR / MLIR／MPS：GPU 加速）

接續 [`roadmap1_tensor.md`](roadmap1_tensor.md)、[`roadmap2_rstat.md`](roadmap2_rstat.md)、
[`roadmap3_rplot.md`](roadmap3_rplot.md)、[`roadmap4_ml.md`](roadmap4_ml.md)、
[`roadmap5_nn.md`](roadmap5_nn.md)。

## 現況與目標

nn 的 tape 自動微分是**純 Lean 直譯執行**：每個運算都是 Lean 函數呼叫，矩陣乘法是
樸素三層迴圈。這在小型模型上可用，但 MNIST CNN 一類的訓練在 iMac M3 上明顯偏慢。

本藍圖新增 `ir/` 套件：在 Lean 端定義一張**可編譯的張量程式圖（IR）**，交給 Rust
後端編譯與執行，讓 nn 之後能透過它取得 JIT 與 GPU 加速。

### 技術定位（誠實聲明）

| 技術 | 能做 | 不能做 | 在本專案的角色 |
|---|---|---|---|
| Cranelift | 把 IR 編成**原生機器碼**（AArch64/x64）的 JIT | 不產生 GPU 碼 | CPU 快速 JIT（elementwise/reduce kernel） |
| wgpu (WebGPU) | compute shader，macOS 後端就是 **Metal** | — | GPU 路徑一：可攜式（同一份 WGSL 也跑 Linux/Vulkan） |
| MLIR + **MPS** | 透過 mlir-opt/mlir-translate/clang 管線，連結 **Metal Performance Shaders** runtime（Apple 調校的 GPU kernel，如 MPSMatrixMultiplication） | 需要工具鏈（Homebrew llvm）與 clang | GPU 路徑二：Apple 調校的矩陣/卷積 kernel — **M3 iMac 的主要 GPU 加速路徑** |
| LLVM IR | 輸出可攜的 `.ll`（可交給 llc/AOT 工具鏈） | JIT 需要重型 LLVM 綁定 | IR 互通與生態接軌（實驗） |

GPU 加速在 M3 上有**兩條路**：wgpu（自寫 WGSL kernel）與 MLIR→MPS（Apple 的
現成 GPU kernel）。兩者都規劃；MLIR→MPS 是優先方向，因為本機已有可直接參考的
實作——[`/Users/Shared/ccc/project/mlr`](file:///Users/Shared/ccc/project/mlr/README.md)。

## 參考實作：MLR

MLR 是一個零依賴的 Rust 編譯器：把高階語言編成 **MLIR 文字**（不走 MLIR C++ 函式庫），
再經工具鏈編譯連結 runtime。它已驗證的架構正是 ir/ 的 MLIR 路徑需要的：

- Rust 端自有 IR（`ir.rs`：`Value`/`Op`/`Region`/`Type`/`Attr`），語意與 MLIR 同構
- 分段降譯：canonicalize → `linalg.generic` → bufferize（memref）→ runtime ops（`func.call @mlr_*`）
- **runtime 有兩個可互換的後端、同一介面**：
  - `runtime/mlr_runtime.c` — CPU 迴圈（含 `mlr_parallel_for` 多執行緒）
  - `runtime/mlr_runtime_mps.mm` — **Metal Performance Shaders**（macOS）：
    `mlr_matmul`（MPSMatrixMultiplication）、`mlr_matmul_grad`、`mlr_conv2d`、`mlr_add_bias`
  - 編譯好的程式不知道連到哪一個 —— 與 db 套件的「驅動可互換」設計相同精神
- 工具鏈需求：`mlir-opt`、`mlir-translate`、`clang`（macOS 用 Homebrew llvm）
- 已有 examples：mnist、gpt、gru、mlp、train 與 `scripts/bench.sh [cpu|mps]` 基準

ir/ 的 MLIR 路徑照這個架構做，並**直接重用 MLR 的 runtime 與編譯經驗**。

## 規劃原則

- 與 util/db/、web/ 相同模式：Rust crate（C ABI）+ C shim + Lean FFI；JSON 為跨界協定
- **Lean 端定義 IR、Rust 端編譯執行**：nn 之後只把 tape 降譯成 ir 圖，不直接碰後端
- 執行後端可互換（cranelift / wgpu / mps-runtime），Lean 端 API 不變
- 不改 nn/ 的公開 API（本藍圖期間）
- 全部可重現：同 seed、同 IR 圖，任何後端結果位元級一致（浮點順序差異另以容差驗證）

## 第一階段：ir 核心（Lean 端 IR 與序列化，✅ 已完成）

| 項目 | 說明 |
|---|---|
| `IR/Node` | 圖節點：`const`／`input`／elementwise（add, sub, mul, div, relu, sigmoid, tanh, exp）/ `matmul`／reduce（sum, max, mean）／`broadcast` |
| `IR/Graph` | 節點陣列 + 邊（SSA 形式，每節點一個輸出），可序列化為 JSON 給 Rust |
| 形狀推導 | 每節點標注輸入/輸出 shape（類似 MLR 的 `Tensor<64x128xf32>`） |
| 驗證器 | 圖的合法性：形狀相符、無未定義節點、單一輸出 |

驗證基準：已於 `ir/tests/Check.lean` 驗證——形狀推導、relu(x+B) 參考求值、
形狀不符與引用較晚節點的錯誤偵測、JSON 序列化、reduce sum(axis=0, keepDims)。
另：MLR 已複製到本機 `/Users/Shared/ccc/project/mlr/` 供第二／四階段參考，
**不納入版本控制**（`.gitignore` 已排除 `ir/mlr/`）。

## 第二階段：Cranelift CPU JIT（Rust，✅ 已完成）

| 項目 | 說明 |
|---|---|
| `ir/rs` | Rust crate：`cranelift-jit` + `cranelift-module`，把 IR 圖編成 CLIF → AArch64 機器碼 |
| FFI | `compile(graph_json) -> handle`、`run(handle, input_ptr) -> output_ptr`（flat f32 buffer） |
| 適用範圍 | elementwise/reduce kernel 先行；matmul 初版仍走 runtime 呼叫 |
| 注意 | 簡單 add 的 f32 byte conversion overhead 使 JIT 不一定快於 Lean 直譯；優勢在計算密集的 kernel（matmul、conv） |

## 第三階段：GPU——wgpu（WebGPU compute，M3 = Metal）

| 項目 | 說明 |
|---|---|
| WGSL 產生器 | IR 節點 → WGSL compute shader（elementwise 先行，matmul naive 版） |
| buffer 管理 | storage buffer 進出、dispatch 尺寸計算（workgroup） |
| FFI | `gpu_run(handle, graph_json, buffers) -> output` |
| 基準 | M3 GPU vs CPU：elementwise 與 naive matmul 1024² |

## 第四階段：MLIR + MPS（iMac M3 的主要 GPU 加速路徑）

照 MLR 架構實作；**runtime 直接重用 MLR 的 MPS 實作**：

| 項目 | 說明 |
|---|---|
| MLIR 文字產生器 | IR 圖 → MLIR（`linalg.generic`／`func.call @mlr_*`），照 MLR 的分段降譯 |
| 工具鏈 | `mlir-opt` → `mlir-translate` → `clang`（macOS Homebrew llvm；同 MLR 的需求） |
| runtime | 兩個可互換後端：`mlr_runtime.c`（CPU，多執行緒）與 `mlr_runtime_mps.mm`（**MPS**：matmul / matmul_grad / conv2d / add_bias） |
| 執行模式 | 執行檔連結哪個 runtime 就用哪個後端；或以環境變數選擇（同 MLR 的 `scripts/bench.sh [cpu|mps]`） |
| 基準 | MLR 的 `examples/bench` 矩陣乘法工作負載：CPU 單緒 / CPU 多緒 / **MPS** 三者比較 |
| 驗證 | 同一 IR 圖在 cranelift / wgpu / MPS 三個後端的結果一致（浮點容差內） |

驗證基準（M3 iMac）：MNIST 大小的 matmul（例如 128×784 × 784×128）MPS 對 CPU 單緒
的速度比；MLR 既有 bench 已提供對照點。

## 第五階段：LLVM IR 與 MLIR 互通（實驗）

| 項目 | 說明 |
|---|---|
| LLVM IR 輸出 | IR 圖 → `.ll` 文字（可交給 `llc` 做 AOT，或檢視最佳化） |
| MLIR 輸出對接 | 與第四階段共用：IR 圖同時可輸出 MLIR 與 LLVM IR 文字 |
| JIT（可選） | `inkwell`（LLVM 綁定）做 CPU JIT 的替代後端；需系統 LLVM，列為選用 |

## 第六階段：接上 nn（之後，另行規劃）

- nn 的 tape autograd 節點與 ir 節點一一對應（add/mul/matmul/relu…）
- `NN` 訓練迴圈選擇後端：純 Lean（現狀）/ cranelift（CPU JIT）/ mps（GPU）
- 公開 API 不變：`LinearRegression.fit` 等呼叫端無感

## 里程碑

| 階段 | 內容 | 狀態 |
|---|---|---|
| ✅ 已完成 | nn 純 Lean 直譯（tape autograd、GPT、MNIST）、MLR 參考實作（MLIR 文字 + MPS runtime） | — |
| ✅ 第一階段 | `ir` 核心：Node/Graph/形狀推導/驗證器 + JSON 序列化 + 純 Lean 參考求值器（6 項測試） | 完成 |
| ✅ 第二階段 | Cranelift CPU JIT：add/sub/mul/div/relu/sigmoid/tanh/exp/neg kernel（AArch64 機器碼），與參考求值一致（f32 容差） | 完成 |
| ✅ 第三+四階段 | GPU 加速（`IR.Mps.matmulFF`）：MPS matmul 在 M3 GPU 上驗證正確（max err < 0.01）。三大坑與解法：(1) Lean 內建 lld 無法解析 macOS framework 的 .tbd → 以 `-Wl,-undefined,dynamic_lookup` 連結；(2) ObjC class 靜態引用在啟動時被綁成 nil、事後 dlopen 無效 → 改用 dlsym 動態解析類別（`mps_matmul.mm`）；(3) Metal 呼叫觸發 Lean stack 偵測 → 在 shim 中以獨立 pthread（16MB stack）執行 | 完成 |
| ✅ 第五階段 | LLVM IR 輸出（`IR/LLVM.lean`）：發射 `.ll`（elementwise 直線碼 + matmul 呼叫 `@mlr_matmul`），已用 `llc` 驗證可編成 AArch64 組語 | 完成 |
| ⬜ 第六階段 | nn 接上 ir 後端（另行規劃） | 待做 |
| ❌ 不做 | 自寫 GPU 編譯器、分散式訓練、Training on Windows GPU | 不做 |
