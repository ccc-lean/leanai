# 第 7 章 model/ 導覽：權重、語料與 lm

> **對應 Python 生態**：Hugging Face 的 model zoo + datasets——訓練好的權重集中放、語料集中放，各模型共用。leanai 的對應物就是 `model/weights/` 與 `data/`。
> **程式位置**：`model/`（所有模型程式碼）、`data/corpus/`（語料）、`data/mnist/`（MNIST 資料）。
> **前置章節**：[第 5 章 nn](05-nn.md)、[第 6 章 irnn](06-irnn.md)。

## 學完能做什麼

- 說出 `model/` 每個子目錄是做什麼的、該去哪一章學。
- 找到每個訓練好的權重檔、知道是哪個執行檔產生的、怎麼載入使用。
- 跑 lm：載入 checkpoint 依提示生成 Lean 程式碼，或完整重訓一次。
- 準備 MNIST 資料與語料，知道哪些檔案不進 git、怎麼補回來。

## 核心概念

### 直覺：程式、權重、資料分開放

一個訓練好的模型 = **程式**（架構）+ **權重**（訓練出的數字）+ **資料**（訓練材料）。leanai 把三者分開：

```text
model/            程式：每個子目錄一種模型方法
  nn/ irnn/       神經網路（第 5、6 章）
  ml/             傳統機器學習（第 4 章）
  agent/          LLM 程式助理（第 13 章）
  expert/ pexpert/ 專家系統／機率專家系統（第 14 章）
  game/           遊戲（五子棋 gomoku）
  mc/             機率程式設計與 MCMC（仿 PyMC）
  ppo/            PPO 強化學習（環境在 world/，見第 11 章）
  lm/        專門學習 Lean 的小型語言模型（本章主角）
  weights/        訓練好的權重集中放這裡
data/
  corpus/         文字語料（GPT 與 lm 共用）
  mnist/          MNIST IDX 資料檔（不進 git，下載腳本補回）
```

模組名不隨目錄改變：`import NN`、`import IRNN`、`import ML` 照常使用，`lakefile.lean` 用 `srcDir` 把各 `lean_lib` 指到子目錄。

### model/ 各子目錄一覽

| 目錄 | 內容 | 章節／執行檔 |
|---|---|---|
| `model/nn/` | 純 Lean 神經網路：autograd、Sequential、GPT、MNIST、`.pt` 存取 | [第 5 章](05-nn.md)；`gpt`、`mnist` |
| `model/irnn/` | 加速版神經網路 + AlphaZero 框架與四子棋 | [第 6 章](06-irnn.md)；`irnndemo`、`irnnmnist`、`irnngpt`、`irnnconnect4`、`irnntest` |
| `model/ml/` | 類 scikit-learn 的傳統 ML（迴歸、樹、SVM、聚類…） | [第 4 章](04-ml.md) |
| `model/agent/` | 類 Claude Code 的命令列程式助理（OpenAI 相容 API + 工具） | [第 13 章](13-agent.md)；`agent` |
| `model/expert/` | Datalog 風格專家系統 + DSLExpert 語法 | [第 14 章](14-expert-sym.md) |
| `model/pexpert/` | 機率式專家系統（貝氏網路 + 變數消去，Lean DSL） | [第 14 章](14-expert-sym.md) |
| `model/game/gomoku/` | 五子棋 | 執行檔 `gomoku` |
| `model/mc/` | 機率程式設計與 MCMC（仿 PyMC：分布、後驗抽樣、R-hat…） | 模組 `Mc` |
| `model/ppo/` | PPO 強化學習（策略／價值 MLP、GAE；環境經 `world/` 的 Gym 橋接） | [第 11 章](11-world.md)；`world_ppo` |
| `model/lm/` | 學習 Lean 程式碼的字元級 GPT（獨立 Lake 套件） | 本章；`lm`、`data-gen` |
| `model/weights/` | 訓練好的權重（見下表） | — |

### weights/：每個檔案的來歷

| 檔案 | 產生者 | 怎麼用 |
|---|---|---|
| `gpt.bin` | `lake exe gpt`（nn 版字元 GPT） | `lake exe gpt --load` |
| `irnn-gpt.bin` | `lake exe irnngpt`（irnn 版字元 GPT） | `lake exe irnngpt --load` |
| `c4_az.bin` | `lake exe irnnconnect4 train`（AlphaZero 四子棋） | `eval`／`play model/weights/c4_az.bin`；`train --resume` 接續 |
| `cartpole_ppo.bin` | `lake exe world_ppo --env CartPole-v1` | `--mode eval`／`play`，或 `--resume` 接續訓練 |
| `frozenlake_ppo.bin` | `lake exe world_ppo --env FrozenLake-v1` | 同上 |
| `walker2d_ppo.bin` | `lake exe world_ppo`（Walker2d 環境，經 Python Gymnasium 橋接） | 同上 |

格式提醒：這些都是 leanai 自訂二進位格式（GPT checkpoint、AlphaZero 的 `IRNAZ003`、PPO 的 `IRNPPO01`），**不是** PyTorch `.pt`，不能互通。`gpt`／`irnngpt` 重新訓練會覆寫對應的 `.bin`；`irnnconnect4 train` 則拒絕覆蓋既有檔（除非 `--resume`）；PPO 訓練每分鐘與結束時自動存檔，中斷後可用 `--resume` 接續。

### data/corpus/：三份語料

| 檔案 | 用途 | 規模 |
|---|---|---|
| `gpt-zh.txt` | `gpt`／`irnngpt` 的中文示範語料，一行一句 | 147 行 |
| `lean-pretrain.txt` | lm 預訓練：合成 Lean 宣告片段 + leanai 原始碼過濾出的乾淨區塊 | 128,836 字元、1,570 份文件 |
| `lean-finetune.txt` | lm 微調：650 個「`-- Q: 提示` → Lean 程式碼 → `§`」範例 | 61,651 字元 |

微調範例長這樣：

```lean
-- Q: prove that n + 0 = n
theorem add_zero (n : Nat) : n + 0 = n := by
  simp
§
```

`§` 是範例結束符號，模型學會生成到 `§` 就停。

### data/mnist/：資料不進 git

MNIST 的四個 IDX 檔（`train-images-idx3-ubyte` 等，合計約 55 MB）被 `.gitignore` 忽略。clone 後執行一次下載腳本（冪等，已存在就跳過；來源為公開鏡像，下載 `.gz` 後解壓成未壓縮 IDX）：

```bash
sh data/mnist/download.sh
```

之後 `lake exe mnist` 與 `lake exe irnnmnist` 都從 `data/mnist/` 讀（在 leanai 根目錄執行）。

## 完整範例：lm

lm（前身 lean-lm）是「用 Lean 本身訓練、專門學習 Lean 程式碼」的小型語言模型：字元級 GPT，**dim 40、ctx 160、vocab 109、28,149 個參數**，引擎是 irnn（[第 6 章](06-irnn.md)）。作法分兩階段，仿照大模型的預訓練 + 微調：先在 `lean-pretrain.txt` 上學 Lean 語法模式，再在 `lean-finetune.txt` 上學「看提示、寫程式碼」。它是巢狀在 leanai 樹裡的獨立 Lake 套件（`require leanai from "../.."`），所以指令要在它自己的目錄下跑。

### 先生成看看（用現成 checkpoint）

```bash
cd model/lm
sh ../../ir/build.sh        # 建 ir 後端，只需一次（macOS 自動用 MPS，Linux 用 CPU 後備）
lake build data-gen lm
lake exe lm generate   # 載入 checkpoint.bin，用預設提示生成
```

自訂提示與參數：

```bash
lake exe lm generate --prompt "-- Q: prove that n + 0 = n
" --n 160 --seed 3
lake exe lm generate --checkpoint checkpoint-pretrain.bin   # 只預訓練、未微調的模型
```

`--n` 是生成字元數（預設 200）、`--temp` 是取樣溫度（預設 0.5，0 為 greedy）、`--seed` 固定隨機種子可重現。生成範例（節錄自 `samples.txt`）：

```lean
-- Q: prove that a + b = b + a for natural numbers
theorem add_comm (a b : Nat) : a + b = b + a := by
  omega

-- Q: define factorial recursively
def fact : Nat → Nat
  | 0 => 1
  | n + 1 => (n + 1) * fact n
```

誠實評估：常見模板能生成**完全正確**的 Lean，格式學得很穩；但也會把定理敘述寫錯（如把 `n + 0 = n` 生成成 `theorem zero_add (n : Nat) : n + n = n`）、函數名拼錯、數字對不上，inductive 與 `#eval` 類提示仍然很差。2.8 萬參數的小模型，生成的是「看起來像 Lean」，**一般不能通過 Lean 編譯**，不要拿它的證明當真的。

### 完整重訓

```bash
cd model/lm
lake exe lm            # 等同 train：預訓練 1100 步 + 微調 3000 步，再生成範例
# 或自訂步數：
lake exe lm train --pretrain-steps 1100 --finetune-steps 3000
lake exe data-gen           # 重新產生兩份語料（純 Lean、固定種子、可重現）
```

實測（Linux CPU）：預訓練 loss **3.56 → 2.22**，微調 loss **1.90 → 0.19**，總時間約 **351 秒**（含生成範例）；學習率預訓練 0.005、微調 0.003，皆線性衰減到 10%。輸出檔案都在 `model/lm/` 裡：`checkpoint-pretrain.bin`（預訓練權重）、`checkpoint.bin`（微調權重）、`train_log.txt`（每 50 步 loss）、`samples.txt`（生成範例）。重訓會覆寫這幾個檔案。語料路徑可用 `--pretrain-data`／`--finetune-data` 覆寫，`--dim`／`--lr`／`--seed` 也可調。

### gpt／mnist 執行檔速查

這兩個在第 5、6 章已詳細介紹，這裡只列「從根目錄跑」的正確形式（路徑都是相對根目錄）：

```bash
lake exe gpt data/corpus/gpt-zh.txt 4000    # 訓練，存 model/weights/gpt.bin（覆寫）
lake exe gpt --load                          # 載入生成
lake exe irnngpt data/corpus/gpt-zh.txt 3000 # 加速版，存 model/weights/irnn-gpt.bin
lake exe mnist mlp 200 10000                 # 需先 sh data/mnist/download.sh
lake exe irnnmnist cnn 200 10000
```

## 常用 API／指令表

| 指令 | 說明 |
|---|---|
| `sh data/mnist/download.sh` | 下載 MNIST IDX 到 `data/mnist/`（冪等） |
| `lake exe gpt <語料> <步數> [模型路徑]`／`--load` | nn 版字元 GPT（第 5 章） |
| `lake exe irnngpt <語料> <步數> [模型路徑]`／`--load` | irnn 版字元 GPT（第 6 章） |
| `lake exe mnist [mlp\|cnn] [步數] [樣本數]` | MNIST（nn 版） |
| `lake exe irnnmnist [mlp\|cnn] [步數] [樣本數] [資料目錄]` | MNIST（irnn 版） |
| `lake exe irnnconnect4 train --minutes 10`／`--resume`／`eval`／`play` | AlphaZero 四子棋，權重 `model/weights/c4_az.bin` |
| `lake exe world_ppo --env CartPole-v1 [--mode train\|eval\|play] [--resume]` | PPO，權重預設 `model/weights/<環境>_ppo.bin` |
| `lake exe gomoku` | 五子棋 |
| `cd model/lm && sh ../../ir/build.sh && lake build data-gen lm` | lm 前置建置 |
| `lake exe lm generate [--prompt "..."] [--n N] [--seed S] [--temp F] [--checkpoint PATH]` | lm 依提示生成（在 `model/lm/` 下） |
| `lake exe lm [train] [--pretrain-steps N] [--finetune-steps N]` | lm 完整重訓 |
| `lake exe data-gen` | 重新產生 lm 語料（在 `model/lm/` 下） |

## 練習

1. **盤點權重**：`ls -la model/weights/`，對照上表說出每個檔案的產生者與載入指令，再實際跑 `lake exe gpt --load` 與 `lake exe irnngpt --load` 比較生成結果。提示：兩者語料相同、引擎不同，輸出不會一樣。
2. **考 lm**：用三個它沒見過的提示生成（例如 `-- Q: define a function double that multiplies a natural number by 2`），把生成結果貼進一個 `.lean` 檔試著編譯，記錄哪些對、哪些錯。提示：`--temp 0`（greedy）與預設 0.5 各試一次，比較穩定性。
3. **看語料學格式**：`head -n 40 data/corpus/lean-finetune.txt`，找出範例的固定格式（提示行、程式碼、`§`），再想一想：如果你要教它新的任務（例如寫 List 函數），該往語料裡加什麼？提示：`lake exe data-gen` 會覆寫語料，改之前先備份或改 `DataGen.lean`。

## 下一步

- 下一章：[第 8 章 web 與 HTML](08-web-html.md)。
- 回顧引擎：[第 5 章 nn](05-nn.md)、[第 6 章 irnn](06-irnn.md)；後端原理：[第 15 章 ir](15-ir.md)。
- 目錄：[README](README.md)。
