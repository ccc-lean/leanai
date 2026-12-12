# irnn：加速神經網路函式庫（JIT + GPU）

[English](README.md) | [繁體中文](README.tw.md)

`irnn` 是建構在 `ir/` 編譯後端之上的神經網路函式庫——`model/nn/` 的加速版。它保留相同的 tape 自動微分設計，但每個熱點運算都派發到編譯過的核心：

| 運算 | 後端 |
|---|---|
| 逐元素（`add`/`sub`/`mul`/`div`、`relu`/`sigmoid`/`tanh`/`exp`/`neg`） | **Cranelift CPU JIT**（原生 AArch64/x64 機器碼） |
| `matmul`（大矩陣） | **Apple MPS GPU**（Metal Performance Shaders，M1–M3） |
| `matmul`（小矩陣） | CPU 參考實作（避免 per-call GPU overhead） |
| 後備 | 純 Lean 參考實作——後端失敗時永遠算得出來 |

`model/nn/` 維持純 CPU、純 Lean 的定位，**與 `ir/`、`model/irnn/` 沒有任何依賴關係**。要硬體加速時改用 `irnn`。

## 模組與功能

| 模組 | 內容 |
|---|---|
| `IRNN.Base` | 廣播（NumPy 規則）、`transposeT`、`unbroadcast`、xorshift 隨機（`randTensor`、`uniform`、`bernoulliMask`、`randPerm`、`nextBounded`）、後端派發（`binAccel`/`unAccel`/`matmulAccel`、GPU 尺寸門檻 `setGpuThreshold`） |
| `IRNN.Autograd` | 連續 f32 張量的 tape 自動微分：加速的逐元素與 matmul 前向、`logV`/`transposeV`/`reshapeV`/`gatherV`（支援 im2col）、反向模式 `backwardTape`、`paramGrads` |
| `IRNN.Func` | `logSoftmax`/`softmaxV`、`mseLoss`、`crossEntropyLoss`（數值穩定） |
| `IRNN.Layers` | `Linear`（Glorot 初始化、權重存於 `IO.Ref`）、`mlpV`、`mse` 損失 |
| `IRNN.Optim` | `sgdStep`、`Adam`（含偏差修正）、列表版 `adamStep`/`adamStepWd`（AdamW）、`AdamCfg`、`trainStep`、`evalLoss` |
| `IRNN.Seq` | `Layer`/`Sequential`（類似 `torch.nn.Sequential`）、`sgdUpdateWd`、`fit`/`fitMiniBatch`（洗牌切批、可重現）、inverted `dropoutMask`/`dropoutVar`、`stepLR` 排程 |
| `IRNN.Transformer` | 小型 GPT：嵌入 + 位置編碼、單頭因果自注意力、前饋網路、`gptLogits`/`gptLossGraph`、自迴歸 `generate` |
| `Data.Text` | 字元級 `Vocab`、`buildVocab`、語料工具（在 `data/`） |
| `IRNN.Checkpoint` | GPT checkpoint 存／載（自訂二進位格式、float 以 IEEE 754 bits 精確保存） |
| `IRNN.MNIST` | `mlpModel`（784→H→10）與 `cnnModel`（3×3 卷積 im2col + 2×2 平均池化）、Adam 批次訓練、測試集準確率 |

## 範例（與 `model/nn/` 完全對齊）

| 執行檔 | 內容 | 結果 |
|---|---|---|
| `lake exe irnndemo` | 線性迴歸、XOR（SGD + AdamW）、自動微分、minibatch 訓練、StepLR／weight decay／dropout 檢查 | 每個期望值都相符 |
| `lake exe irnnmnist [mlp\|cnn] [步數] [樣本數]` | MNIST MLP（784→64→10）與 CNN（3×3 卷積 + 池化），Adam 訓練 | 僅 400/200 步即達 MLP 89.6% / CNN 87.2% |
| `lake exe irnngpt data/corpus/gpt-zh.txt 3000` | 字元級 GPT 訓練、checkpoint 存檔 + 逐位元載入驗證、生成 | loss 3.7 → 1.0；生成連貫的接續文字 |

內嵌用法：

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
.lake/build/bin/irnntest   # 11 項測試：JIT/GPU 正確性、廣播、
                           # 梯度檢查（MLP / cross-entropy / gather）、
                           # XOR 訓練、SGD、checkpoint 往返
```

`m·n·k ≥ 16384` 時自動使用 GPU；可用 `IRNN.setGpuThreshold` 調整。
MNIST 資料檔在 `data/mnist`（不存在時先 `sh data/mnist/download.sh`）（可傳第 4 個參數覆寫路徑）。

## AlphaZero（四子棋）

`IRNN.AZ` 是與遊戲無關的 AlphaZero 框架（`IRNN/AlphaZero.lean`、`IRNN/AlphaZeroTrain.lean`）：
帶 Dirichlet 根節點雜訊的 PUCT MCTS、附對稱增強的自我對弈、策略／價值 MLP（IRNN 自動微分）、
經驗回放、Adam，以及與隨機玩家的評估。`IRNN.Connect4` 以 `AZ.Game` 的實例實作遊戲（7×6 重力棋盤）。

```sh
lake build irnnconnect4
.lake/build/bin/irnnconnect4 selftest                       # 規則、MCTS 立即勝著、損失下降
.lake/build/bin/irnnconnect4 train --minutes 10                # 訓練 10 分鐘（存到 model/weights/c4_az.bin）
.lake/build/bin/irnnconnect4 train --resume --minutes 60       # 從存檔接續，再訓練 60 分鐘
.lake/build/bin/irnnconnect4 eval model/weights/c4_az.bin            # 對隨機玩家的勝/和/負
.lake/build/bin/irnnconnect4 play model/weights/c4_az.bin            # 你（X，先手）對 AI（O）
```

網路採殘差 CNN（3×3 卷積以 im2col + matmul 實作，見 `IRNN/Conv.lean`），結構同參考專案但預設較小（32 濾波器、2 殘差塊；可用 `--filters`／`--blocks` 改）。

`train` 參數：`--minutes M`（本次執行的牆鐘時間預算；時間到時自我對弈提早結束，該輪仍會訓練並存檔）、
`--iters N`（輪數上限，未指定 `--minutes` 時使用）、`--resume`（從 `--out`（預設 `model/weights/c4_az.bin`）接續：
網路、Adam 狀態、回放緩衝與輪數都會還原）。沒有 `--resume` 時，既有的 `--out` 檔不會被覆蓋。

存檔格式：`IRNAZ003`（網路＋訓練狀態，供 `--resume` 使用）或 `IRNAZ002`（只有網路）。
兩者都可用於 `eval`／`play`。不是 PyTorch 的 `.pt`。
