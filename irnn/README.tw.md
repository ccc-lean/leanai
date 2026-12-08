# irnn：加速神經網路函式庫（JIT + GPU）

[English](README.md) | [繁體中文](README.tw.md)

`irnn` 是建構在 `ir/` 編譯後端之上的神經網路函式庫——`nn/` 的加速版。它保留相同的 tape 自動微分設計，但每個熱點運算都派發到編譯過的核心：

| 運算 | 後端 |
|---|---|
| 逐元素（`add`/`sub`/`mul`/`div`、`relu`/`sigmoid`/`tanh`/`exp`/`neg`） | **Cranelift CPU JIT**（原生 AArch64/x64 機器碼） |
| `matmul`（大矩陣） | **Apple MPS GPU**（Metal Performance Shaders，M1–M3） |
| `matmul`（小矩陣） | CPU 參考實作（避免 per-call GPU overhead） |
| 後備 | 純 Lean 參考實作——後端失敗時永遠算得出來 |

`nn/` 維持純 CPU、純 Lean 的定位，**與 `ir/`、`irnn/` 沒有任何依賴關係**。要硬體加速時改用 `irnn`。

## 模組與功能

| 模組 | 內容 |
|---|---|
| `IRNN.Base` | 廣播（NumPy 規則）、`transposeT`、`unbroadcast`、xorshift 隨機（`randTensor`）、後端派發（`binAccel`/`unAccel`/`matmulAccel`、GPU 尺寸門檻 `setGpuThreshold`） |
| `IRNN.Autograd` | 連續 f32 張量的 tape 自動微分：`inputV`/`paramV`、加速的 `addV`…`matmulV`、`reluV`…`negV`、`sumV`/`sumAxisV`/`scaleV`/`meanV`、反向模式 `backwardTape`（matmul 反向同樣派發 GPU/CPU） |
| `IRNN.Layers` | `Linear`（Glorot 初始化、權重存於 `IO.Ref`）、`mlpV`、`mse` 損失 |
| `IRNN.Optim` | `sgdStep`、`Adam`（含偏差修正）、`trainStep`（建圖 → 前向 → 反向 → 更新）、`evalLoss` |

## 使用範例

```lean
import IRNN
open IRNN IR

-- XOR：MLP 2→8→1，tanh 隱藏層，Adam
let X : IR.Tensor := { shape := #[4, 2], data := #[0, 0, 0, 1, 1, 0, 1, 1] }
let Y : IR.Tensor := { shape := #[4, 1], data := #[0, 1, 1, 0] }
let l1 ← IRNN.Linear.create 2 8 7
let l2 ← IRNN.Linear.create 8 1 8
let opt ← Adam.create 0.05

for _ in [0:3000] do
  let _ ← trainStep #[l1, l2] tanhV X Y (Adam.update opt #[l1, l2])
```

每次 `trainStep` 會重建 tape、經 JIT/GPU 後端跑前向、在 tape 上反向傳播，
再把最佳化器的更新套用到層的權重 refs。

## 建置

加速後端需先在 repo 根目錄建置一次：

```sh
sh ir/build.sh   # Cranelift CPU JIT + Metal MPS runtime
lake build irnntest
.lake/build/bin/irnntest   # 8 項測試：JIT/GPU 正確性、廣播、
                           # 數值梯度檢查、XOR 訓練、SGD
```

`m·n·k ≥ 16384` 時自動使用 GPU；可用 `IRNN.setGpuThreshold` 調整。
