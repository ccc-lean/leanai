# nn

[English](README.md) | [繁體中文](README.tw.md)

以 Lean 4 實作的小型深度學習工具，包含三個部分：

- **tensor**：類似 NumPy 的多維陣列函式庫（廣播、歸約、矩陣乘法）。
- **nn**：類似 PyTorch 的反向模式自動微分與神經網路套件，包含 Linear、激活函式、損失函式、SGD／Adam、小型 GPT，以及 **PyTorch `.pt` 格式的模型存取**。
- **範例**：線性迴歸、XOR、字元級 GPT、MNIST（MLP 與 CNN）。

所有數值計算都在 Lean 內完成，沒有外部的數值套件或 FFI。

## 環境需求

- [elan](https://github.com/leanprover/elan)（Lean 的版本管理器）
- Lean **4.36.0**（由 `lean-toolchain` 自動安裝）

安裝 elan：

```bash
# macOS / Linux
curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh
```

Windows 請到 elan 的 release 頁面下載安裝程式。安裝後重新開啟終端機，確認 `lake --version` 有輸出。

## 目錄結構

```
project/
├── tensor/                  # 陣列函式庫（nn 依賴它）
│   ├── lakefile.lean
│   ├── lean-toolchain
│   ├── Tensor.lean
│   ├── Tensor/
│   │   ├── Core.lean         # NDArray 結構、索引、reshape、map
│   │   ├── Ops.lean          # 廣播、逐元素運算、軸向歸約、統計
│   │   └── Linalg.lean       # matmul、dot、transpose
│   └── Demo.lean
└── nn/
    ├── lakefile.lean         # require tensor from "../tensor"
    ├── lean-toolchain
    ├── NN.lean           # 根模組
    ├── NN/
    │   ├── Autograd.lean     # 計算圖、可微分運算、backward（含 gather）
    │   ├── Functional.lean   # mseLoss、logSoftmax、softmax、交叉熵
    │   ├── Layers.lean       # Layer、Sequential、參數初始化（Tensor.Random 的 Xavier 均勻）
    │   ├── Optim.lean        # SGD（含 weight decay）、minibatch 訓練（fitMiniBatch）、StepLR、predict
    │   ├── Adam.lean         # Adam／AdamW、GPT 單步訓練
    │   ├── PT.lean           # PyTorch .pt 模型檔：saveParams／loadParams、Sequential.save／loadInto
    │   ├── Transformer.lean  # 小型 GPT（因果注意力）、生成
    │   ├── Text.lean         # 字元字彙表、切行、EOS
    │   └── MNIST.lean        # MLP／CNN 模型、IDX 讀取、訓練、評估
    ├── Demo.lean             # 線性迴歸、XOR、梯度檢查
    ├── GptMain.lean           # 執行檔 gpt：字元級 GPT
    ├── MnistMain.lean        # 執行檔 mnist：MNIST
    ├── input.txt             # GPT 的訓練語料（147 行中文短句）
    └── data/                 # MNIST 的四個 IDX 檔案（未壓縮）
```

## 快速開始

```bash
cd nn
lake build
```

`lake build` 會編譯 tensor 與 nn 的函式庫。`gpt` 與 `mnist` 兩個執行檔會在第一次執行 `lake exe` 時自動編譯；若想預先編譯，可執行 `lake build gpt mnist`。第一次編譯大約需要數分鐘，之後只會重新編譯有改動的檔案。

## 範例執行方法

### 1. tensor 陣列範例

```bash
cd tensor
lake env lean Demo.lean
```

內容包含形狀、加總、軸向加總、轉置、矩陣乘法、廣播加法、平均值與開根號。

### 2. nn 自動微分與訓練範例

```bash
cd nn
lake env lean Demo.lean
```

這個範例是用直譯器執行，大約需要 20 秒。內容包括：

- 線性迴歸：用 `y = 2x + 1` 的資料訓練一個 Linear 層。
- XOR：用 tanh 隱藏層加 sigmoid 輸出的 MLP 學習異或。
- 梯度檢查：`y = (x·w)²`，`x = [1, 2]`、`w = [3, 4]`，手算的 `dL/dw` 為 `[22, 44]`。

### 2b. 模型檔存取（PyTorch `.pt` 格式）

```bash
cd nn
lake env lean --run tests/Check.lean     # 存取 roundtrip（含 ZIP／pickle 單元測試）
python3 tests/pt_cross.py && lake env lean --run tests/LoadTorch.lean
                                         # 與 torch.save／torch.load 雙向互通（需 pip install torch）
```

```lean
import NN
open NN

-- 整個模型：鍵名 "0.weight"、"0.bias"、"2.weight"…（linear 層序號）
m.save "/tmp/model.pt"
let m2 ← m.loadInto "/tmp/model.pt"

-- 自訂鍵名（對應 PyTorch 模型的 state_dict 鍵）：
saveParams "/tmp/model.pt" #["layer.weight", "layer.bias"] params
let loaded ← loadParams "/tmp/model.pt"   -- List (String × NDArray Float)
```

格式為 `torch.save(state_dict, ...)` 的 zip+pickle（protocol 2）：Lean 端以 float32 寫出
（`Float.toFloat32` 硬體捨入）、讀入 float32 自動升為 float64，支援 DoubleStorage 與
非連續 stride 的視圖；與 PyTorch（≥1.6）雙向互通，已在 torch 2.12 驗證。

### 3. 字元級 GPT（`gpt`）

```bash
cd nn
lake exe gpt input.txt 4000
```

參數依序為語料路徑（預設 `input.txt`）與訓練步數（預設 `5000`）。

模型設定為：嵌入維度 16、單頭因果注意力、MLP 隱藏層 32、單一 Transformer 區塊、Adam（學習率 0.01）。訓練資料每行後面接上換行字元 `\n` 作為句子結束符號（EOS），生成遇到 `\n` 就停止，最多生成 40 個字元。

換成自己的語料只要替換 `input.txt`，每行一句即可。

### 4. MNIST（`mnist`）

```bash
cd nn
lake exe mnist mlp 1000 60000     # MLP，1000 步，全部 60000 筆訓練資料
lake exe mnist cnn 1000 10000     # CNN，1000 步，10000 筆訓練資料
```

參數依序為模型（`mlp` 或 `cnn`）、訓練步數、訓練樣本數。預設值是 `mlp`、1000 步、60000 筆。

- MLP：784 → 64 → 10，ReLU。
- CNN：3×3 卷積（8 個濾波器）→ ReLU → 2×2 平均池化 → 全連接層到 10 類。
- 批次大小 32，Adam 學習率 0.002。
- 評估使用測試集前 1000 筆。

CNN 每步大約比 MLP 慢 3 倍，完整的 1000 步 CNN 大約需要 10 分鐘。建議先用較少的步數或樣本數試跑。

## 訓練結果

以下數字是在 Linux 容器中，以 Lean 4.36.0 實際執行的紀錄（非 macOS）。你的機器上數字會略有差異。

### tensor 範例

```
{ shape := #[2, 3], data := #[1, 2, 3, 4, 5, 6] }
#[2, 3]
21
some { shape := #[3], data := #[5, 7, 9] }        -- 軸 0 加總
some { shape := #[2], data := #[6, 15] }          -- 軸 1 加總
some { shape := #[3, 2], data := #[1, 4, 2, 5, 3, 6] }   -- 轉置
some { shape := #[2, 2], data := #[14, 32, 32, 77] }     -- 矩陣乘法
some { shape := #[2, 3], data := #[11, 12, 13, 14, 15, 16] }  -- 廣播加 10
2.500000                                          -- 平均值
#[1.000000, 1.414214, 1.732051, 2.000000]         -- 開根號
```

以上結果都與手算一致。

### nn 範例（Demo.lean）

| 項目 | 結果 |
|---|---|
| 線性迴歸（500 步，lr 0.05）最終 loss | 0.000000，學到 w = 2、b = 1 |
| XOR（3000 步，lr 0.5）最終 loss | 0.000421 |
| XOR 預測（輸入 `00, 01, 10, 11`） | 0.011、0.979、0.979、0.025 |
| 梯度檢查 `dL/dw` | `[22.0, 44.0]`，與手算一致 |

### 字元級 GPT（`lake exe gpt input.txt 4000`）

語料：147 行，字彙量 96（含 `\n`），上下文長度 9。

| 步數 | loss |
|---|---|
| 500 | 3.978901 |
| 1000 | 1.323392 |
| 1500 | 1.186562 |
| 2000 | 1.116448 |
| 2500 | 1.314366 |
| 3000 | 1.110400 |
| 3500 | 0.821261 |
| 4000 | 0.900575 |

單行語料的 loss 每步波動較大，不單調下降是正常的。生成結果（每個提示詞、取樣的隨機種子固定）：

```
小貓 → 小貓吃了肉
我 → 我喜歡小魚
天上 → 天上有大狗
今天 → 今天很開陽看游
小鳥 → 小鳥吃了蟲
```

句子會在結束處停止，句型與用字取自語料，但語意還不連貫，這在這麼小的模型與資料量下是預期中的結果。

### MNIST（`lake exe mnist`）

| 模型 | 步數 | 訓練樣本 | loss（最後記錄） | 測試準確率（前 1000 筆） | 每步約 |
|---|---|---|---|---|---|
| MLP | 200 | 10000 | 0.474774（step 200） | **86.5%** | 0.17 秒 |
| CNN | 50 | 10000 | — | **81.0%** | 0.6 秒 |
| CNN | 300 | 10000 | 0.293057（step 300） | **89.6%** | 0.6 秒 |

CNN 的 loss 紀錄：step 100 為 0.890632，step 200 為 0.515743，step 300 為 0.293057。

這些是較短的實驗，完整的 1000 步或 60000 筆訓練應有更高的準確率，但我沒有實際跑過。

## 實作重點

- **自動微分**：每次前向都建立計算圖（tape），`backward` 從純量損失反向走訪並累加梯度。廣播的梯度會自動還原形狀。
- **卷積**：沒有獨立的卷積運算。im2col 與池化都以 `gather`（扁平索引收集）實作，它的反向是 scatter-add。
- **注意力**：因果遮罩是加上 -1e9 的常數矩陣，softmax 採用減去列最大值的穩定寫法。
- **位置編碼**：用選擇矩陣切片，因此序列長度可以小於 `ctx`。
- **跨版本相容**：不使用 `String.trim`、`String.mk` 等在 Lean 4.36 中已改名或棄用的 API。

## 已知限制

- GPT 只有單層、單頭注意力，沒有 LayerNorm、Dropout 與 batch 訓練，每步只處理一行語料。
- MNIST 的 CNN 只有一層卷積，沒有 batch normalization。
- 所有陣列運算都是樸素實作（裝箱的 `Float`、逐元素計算索引），速度遠慢於 PyTorch 或 NumPy，適合學習與小模型。
- 沒有 GPU 支援與 IO 併行。

## 疑難排解

- **`no configuration file ... lakefile`**：`lake` 必須在 `nn/` 目錄（含 `lakefile.lean`）下執行，不要在更深的子目錄中執行。
- **找不到 tensor**：`tensor/` 必須與 `nn/` 位於同一層。
- **`lake exe mnist` 找不到檔案**：指令必須在 `nn/` 目錄下執行，因為程式用相對路徑 `data/...` 讀取。
- **版本錯誤**：確認 `lean --version` 為 4.36.0；`lean-toolchain` 檔案內容應為 `leanprover/lean4:v4.36.0`。
- **`lake build` 出現 manifest 警告**：`warning: ... ignoring missing manifest` 不影響編譯，可以忽略。
