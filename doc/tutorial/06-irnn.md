# 第 6 章 irnn：加速神經網路（JIT + GPU）

> **對應 Python 套件**：PyTorch 的加速路徑——`device="mps"`／`"cuda"` 把運算丟到 GPU，`torch.compile` 把運算編譯成原生碼。irnn 是這兩件事的 leanai 版。
> **程式位置**：`model/irnn/`，模組名 `IRNN`（`import IRNN`），底層後端在 `ir/`（[第 15 章](15-ir.md)）。
> **前置章節**：[第 5 章 nn](05-nn.md)——irnn 的設計與 nn 幾乎一模一樣，先懂 nn 再看這章。

## 學完能做什麼

- 判斷一個任務該用 `nn`（純 Lean）還是 `irnn`（加速版）。
- 建置加速後端，跑 irnn 的 demo、MNIST、GPT 執行檔。
- 用 `Linear` + `Adam` 的命令式 API 寫自己的訓練迴圈。
- 訓練／評估／對弈 AlphaZero 四子棋（`irnnconnect4`）。

## 核心概念

### 直覺：同一台車，換上引擎

[第 5 章](05-nn.md)的 `nn` 每個運算都是 Lean 直譯逐元素算的，像用腳踏車送貨：正確、透明，但慢。`irnn` 保留**完全相同的 tape 自動微分設計**（建圖、反向、取梯度），只把熱點運算派發到編譯過的核心：

| 運算 | macOS | Linux（非 macOS） |
|---|---|---|
| 逐元素（add/sub/mul/div、relu/sigmoid/tanh/exp/neg） | Cranelift CPU JIT（原生機器碼） | `ir/cpu` 純 C 後端（相同 FFI 符號） |
| 大矩陣 matmul（`m·n·k ≥ 16384`） | Apple MPS GPU（Metal，M1–M3） | 同上 C 後端（CPU 計算） |
| 小矩陣 matmul | CPU 參考實作（避免 GPU 呼叫開銷） | CPU 參考實作 |
| 後端失敗時 | 自動退回純 Lean 參考實作 | 同左 |

兩個平台共用同一份 Lean 程式碼：`ir/build.sh` 依平台分流建置，連結參數在 `lakefile.lean` 的 `irExeLinkArgs` 裡依平台切換。**MPS 支援只在 macOS**；Linux 上沒有 GPU 路徑，但功能完全相同、結果一致（浮點容差內）。門檻可用 `IRNN.setGpuThreshold` 調整。

另一個差別是數值型別：nn 用 `NDArray Float`（Float64），irnn 用 `IR.Tensor`，FFI 邊界上是 float32。所以 irnn 的結果與 nn 不會逐位元相同，但應該非常接近。

### nn 還是 irnn？

| 情境 | 選 |
|---|---|
| 學習原理、看懂每一行、寫小範例、需要 `.pt` 與 PyTorch 互通 | `nn`（純 Lean，免建置後端，`#eval` 就能跑） |
| MNIST／GPT 訓練步數多、矩陣大、在 Mac 上想用 GPU | `irnn` |
| AlphaZero、PPO 等強化學習（自我對弈需要大量推論） | `irnn`（它們就建在 irnn 上） |
| 不想碰 FFI／原生函式庫建置 | `nn` |

### 兩套 API：Sequential 與 Linear refs

irnn 提供兩種寫法：

1. **`Sequential` 版**（與 nn 對齊）：`{ layers := [linearLayer 2 8 1, .tanh, ...] }`，`fit`／`fitMiniBatch`／`predict`。差別只在回傳型別多了 `IO`（因為要呼叫後端）：`fit` 回傳 `IO (Except String (Sequential × Float))`。運算名稱加了 `V` 後綴（`addV`、`matmulV`、`tanhV`…），入口是 `inputV`／`paramV`，反向是 `backwardTape tape loss.id`，建圖用 `runTape` 執行。
2. **`Linear` refs 版**（命令式，像 PyTorch 的 `nn.Module`）：`Linear.create inDim outDim seed` 建一層，權重存在 `IO.Ref` 裡、原地更新；`Adam.create lr` 建最佳化器；`trainStep layers 啟動函式 X Y 更新函式` 做一步「建圖 → 前向 → 反向 → 更新」並回傳 loss。AlphaZero 與 PPO 用的是這套。

## 完整範例

### 步驟 0：建置後端（只需一次）

```bash
sh ir/build.sh   # macOS：Cranelift JIT + Metal MPS；Linux：純 C CPU 後端
```

macOS 需要 Rust/Cargo（Cranelift）與 clang（Metal 部分）；Linux 只需要 C 編譯器。之後執行檔用 `lake exe` 會自動編譯並連結後端。先驗證後端正確：

```bash
lake build irnntest && ./.lake/build/bin/irnntest
```

預期 11 項測試全 PASS：加速運算與純 Lean 參考一致、廣播、梯度檢查（MLP／cross-entropy／gather）、XOR 訓練、SGD、checkpoint 往返。

### 範例 1：irnndemo（與 nn Demo 對齊）

```bash
lake exe irnndemo
```

內容與 `model/nn/Demo.lean` 一一對應：線性迴歸、XOR、自動微分（梯度 `[22.0, 44.0]`）、minibatch、StepLR／weight decay／AdamW／dropout 檢查，每行輸出都附期望值。跑完可以和第 5 章的數字對照，確認加速版算出同樣的答案。

### 範例 2：用 Linear + Adam 寫 XOR 訓練迴圈

```lean
import IRNN
open IRNN IR

def main : IO Unit := do
  let X : IR.Tensor := { shape := #[4, 2], data := #[0, 0, 0, 1, 1, 0, 1, 1] }
  let Y : IR.Tensor := { shape := #[4, 1], data := #[0, 1, 1, 0] }
  let l1 ← IRNN.Linear.create 2 8 7    -- 2 → 8
  let l2 ← IRNN.Linear.create 8 1 8    -- 8 → 1
  let opt ← Adam.create 0.05
  for _ in [0:3000] do
    let _ ← trainStep #[l1, l2] tanhV X Y (Adam.update opt #[l1, l2])
  IO.println (← evalLoss #[l1, l2] tanhV X Y)
```

讀法：`trainStep` 內部把 `#[l1, l2]` 串成 MLP（隱藏層啟動函式 `tanhV`），以 MSE 為損失建圖、反向，再呼叫你傳入的更新函式 `Adam.update opt #[l1, l2]` 原地更新權重 refs，回傳這一步的 loss（`IO (Except String Float)`）。`evalLoss` 只算 loss 不更新。預期：印出的 loss 接近 0（XOR 學會了；此範例改編自 `model/irnn/README.tw.md` 的內嵌範例，步數與 lr 相同）。注意這種寫法**必須編譯成執行檔**才能跑（要連結 FFI 後端），不能用 `#eval` 或 `lake env lean --run` 直譯——那會找不到原生符號。

### 範例 3：irnnmnist 與 irnngpt

與 nn 版相同的介面，只是換了引擎：

```bash
sh data/mnist/download.sh                 # 資料不存在時先下載
lake exe irnnmnist mlp 400 10000          # MLP 784→64→10
lake exe irnnmnist cnn 200 10000          # CNN：3×3 卷積 + 2×2 平均池化
lake exe irnngpt data/corpus/gpt-zh.txt 3000
lake exe irnngpt --load                   # 載入 model/weights/irnn-gpt.bin 生成
```

實測紀錄：MNIST 僅 400／200 步即達 MLP 89.6%／CNN 87.2%（測試集前 1000 筆）；GPT 訓練 3000 步 loss 約 3.7 → 1.0，生成連貫的接續文字，訓練後同樣存檔（預設 `model/weights/irnn-gpt.bin`，會覆寫）並逐位元驗證載入。`irnnmnist` 還可傳第 4 個參數覆寫資料目錄（預設 `data/mnist`）。

### 範例 4：AlphaZero 四子棋（irnnconnect4）

`IRNN.AZ` 是與遊戲無關的 AlphaZero 框架：PUCT MCTS（含 Dirichlet 根節點雜訊）、自我對弈（附左右鏡像對稱增強）、策略／價值殘差 CNN（3×3 卷積以 im2col + matmul 實作，預設 32 濾波器、2 殘差塊）、經驗回放、Adam。`IRNN.Connect4` 把 7×6 重力四子棋實作成 `AZ.Game` 的實例。

```bash
lake exe irnnconnect4 selftest                          # 規則、MCTS 立即勝著、損失下降檢查
lake exe irnnconnect4 train --minutes 10                # 訓練 10 分鐘，存到 model/weights/c4_az.bin
lake exe irnnconnect4 train --resume --minutes 60       # 從存檔接續（網路、Adam、回放緩衝都還原）
lake exe irnnconnect4 eval model/weights/c4_az.bin      # 對隨機玩家的勝/和/負
lake exe irnnconnect4 play model/weights/c4_az.bin      # 你（X，先手）對 AI（O）
```

注意：沒有 `--resume` 時，若 `--out` 檔案已存在，`train` 會**拒絕覆蓋**（保護已訓練好的權重）；想重練請先改 `--out` 路徑或自行搬走舊檔。`--minutes` 是牆鐘時間預算，到時自我對弈提早結束、該輪仍會訓練並存檔；也可用 `--iters N` 指定輪數。存檔格式是自訂的 `IRNAZ003`（含訓練狀態）／`IRNAZ002`（只有網路），不是 PyTorch `.pt`。

## 常用 API／指令表

| API／指令 | 說明 |
|---|---|
| `sh ir/build.sh` | 建置後端（macOS：Cranelift + MPS；Linux：C CPU 後端），只需一次 |
| `import IRNN`；`open IRNN IR` | 引入模組；張量型別是 `IR.Tensor` |
| `inputV`／`paramV`；`addV subV mulV divV matmulV reluV sigmoidV tanhV expV logV sumV meanV transposeV reshapeV gatherV` | 可微分運算（`V` 後綴） |
| `runTape act`；`backwardTape tape loss.id`；`paramGrads tape grads` | 執行建圖、反向、取梯度 |
| `{ layers := [...] } : Sequential`；`fit`／`fitMiniBatch`／`predict` | 與 nn 對齊的 API（回傳多一層 `IO`） |
| `Linear.create inDim outDim seed`；`Adam.create lr` | 命令式層與最佳化器（權重在 `IO.Ref`） |
| `trainStep layers act X Y update`；`evalLoss layers act X Y` | 一步訓練（回傳 loss）／只評估 |
| `mseLoss`／`crossEntropyLoss`／`logSoftmax`／`softmaxV` | 損失（`IRNN.Func`） |
| `setGpuThreshold n` | 調整 matmul 走 GPU 的門檻（預設 `m·n·k ≥ 16384`） |
| `saveGpt`／`loadGpt` | GPT checkpoint（自訂 `.bin`，magic `IRNGPT01`；與 nn 版 `NNGPT001` 不同，不可互載） |
| `lake exe irnndemo` | 與 nn Demo 對齊的展示 |
| `lake exe irnnmnist [mlp\|cnn] [步數] [樣本數] [資料目錄]` | MNIST（加速版） |
| `lake exe irnngpt <語料> <步數> [模型路徑]`；`--load` | 字元級 GPT（加速版） |
| `lake exe irnnconnect4 selftest\|train\|eval\|play` | AlphaZero 四子棋 |
| `lake build irnntest && ./.lake/build/bin/irnntest` | 後端正確性測試（11 項） |

## 練習

1. **對照 nn 與 irnn**：先跑 `lake exe irnndemo`，再跑 `lake env lean model/nn/Demo.lean`，比較 XOR 最終 loss 與預測。提示：兩邊 seed 與初始化方式不同，數字不會完全相同，但都應收斂到接近 `[0, 1, 1, 0]`。
2. **調 GPU 門檻（macOS）**：在範例 2 的程式開頭加 `setGpuThreshold 1`（所有 matmul 都走 MPS）與 `setGpuThreshold 100000000`（永遠不走），比較 loss 是否一致、時間差多少。提示：XOR 的矩陣很小，GPU 呼叫開銷可能反而更慢——這正是門檻存在的理由。Linux 上兩者都走 CPU，結果應相同。
3. **和 AI 下一盤**：跑 `lake exe irnnconnect4 selftest` 確認框架正常，再用既有權重 `play model/weights/c4_az.bin` 對弈一盤，然後 `eval` 看它對隨機玩家的勝率。提示：輸入欄號（1–7）落子；`--sims` 可調 MCTS 模擬次數，越大越強也越慢。

## 下一步

- 權重、語料、lm 都在哪：[第 7 章 model/ 導覽](07-models.md)。
- 想知道 JIT／MPS 後端怎麼運作：[第 15 章 ir](15-ir.md)。
- 回上一章：[第 5 章 nn](05-nn.md)；目錄：[README](README.md)。
