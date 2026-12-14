# 00 入門：安裝、建置與第一支程式

- **對應 Python**：安裝 Python + `pip install` 一整套科學計算/網頁/ML 套件
- **學完能做什麼**：建置 leanai、執行內建範例與執行檔、把 leanai 當相依套件用在自己的專案

## 直覺：一個套件，整個工具箱

Python 的世界是「需要什麼裝什麼」：NumPy、pandas、PyTorch、Flask 各自安裝、
版本互相牽制。leanai 反過來：**單一 Lake 套件**，裡面每個子領域是一個
`lean_lib`（`Tensor`、`NN`、`ML`、`Web`、`Data`……），`lakefile.lean`
用 `srcDir` 把它們指向 `sci/tensor/`、`ai/nn/`、`data/` 等資料夾。
你只需要建置一次，之後 `import Leanai` 全到手，或只 `import` 你要的那個。

## 1. 安裝工具鏈

需要 [elan](https://github.com/leanprover/elan)（Lean 的版本管理器）：

```bash
# macOS / Linux
curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh
```

重新開啟終端機後確認：

```bash
lake --version
lean --version   # 應為 Lean 4.36.0
```

leanai 根目錄的 `lean-toolchain` 寫著 `leanprover/lean4:v4.36.0`，
elan 會自動安裝並切換到這個版本，不需手動設定。

選用工具（用到對應執行檔時才需要）：

| 工具 | 用途 |
|---|---|
| Rust（cargo） | `db`、`web` TLS、`gui`、`ir`（macOS）的原生後端 |
| FFmpeg/libav 開發函式庫 | `ffmpeg` 影音處理 |
| Python + scipy | rstat 對照驗證腳本（非必要） |

## 2. 建置

在儲存庫根目錄：

```bash
lake build
```

第一次需要數分鐘（編譯全部函式庫與總入口 `Leanai`）；之後只重編有變動的檔案。
建置完成後就可以引入：

```lean
import Leanai   -- 主要函式庫一次全引入
-- 或只引入需要的：
-- import Tensor
-- import Data
-- import NN
```

## 3. 第一支程式

把下面存成根目錄的 `Hello.lean`（或任意位置，用 `lake env lean` 執行）：

```lean
import Tensor

open Tensor

def main : IO Unit := do
  let m : NDArray Int := (NDArray.ofList2D [[1, 2, 3], [4, 5, 6]]).toOption.get!
  IO.println s!"m = {m}"
  IO.println s!"m.shape = {m.shape}"
  IO.println s!"linspace 0 1 5 = {NDArray.linspace 0 1 5}"
```

```bash
lake env lean --run Hello.lean
```

預期輸出：

```
m = [1, 2, 3]
[4, 5, 6]
m.shape = #[2, 3]
linspace 0 1 5 = [0.000000, 0.250000, 0.500000, 0.750000, 1.000000]
```

幾個觀察，之後每章都會遇到：

- `NDArray.ofList2D` 回傳 `Except String (NDArray Int)`——形狀不合法時是
  **值層級的錯誤**，不是例外。範例用 `.toOption.get!` 簡化，正式程式請處理錯誤。
- `lake env lean --run` 用套件的搜尋路徑執行單一檔案，不需要先宣告執行檔；
  這是快速實驗的標準做法。內建 demo 都這樣跑，例如
  `lake env lean --run sci/tensor/Demo.lean`。

## 4. 執行內建執行檔

`lakefile.lean` 宣告了許多 `lean_exe`，用 `lake exe <名稱> <參數>` 執行
（會自動先建置）：

```bash
lake exe world --episodes 5                    # 強化學習環境隨機策略
lake exe gpt data/corpus/gpt-zh.txt 4000       # 字元級 GPT 訓練+生成
lake exe mnist mlp 1000 60000                  # MNIST MLP 訓練
lake exe imgtool                               # 影像工具（無參數印用法）
lake exe gomoku                                # 五子棋對弈
```

完整執行檔清單與參數見[附錄速查](appendix-cheatsheet.md)。

## 5. 原生後端前置步驟（重要）

純 Lean 函式庫（tensor、nn、ml、rstat、rplot、data、graph、image、crypto…）
不需要任何後端。但連結原生程式碼的執行檔，第一次要先建後端：

```bash
sh util/ir/build.sh        # ir/irnn 加速後端：macOS 建 Cranelift JIT + Metal MPS；
                      # Linux 自動改建純 C CPU 後端（同一組 FFI 符號）
sh util/db/build.sh        # 資料庫 Rust/sqlx 驅動（dbtest/dbdemo 需要）
sh web/tls/build.sh   # HTTPS TLS 後端（agent、world 動畫需要）
sh util/gui/native/build.sh  # GUI Tauri 原生層（guihello/guiprogress 需要）
```

驗證加速後端（macOS 上這一步同時確認 MPS 可用）：

```bash
sh util/ir/build.sh && lake build irtest && ./.lake/build/bin/irtest
```

MNIST 資料不在 repo 裡（`.gitignore` 排除），第一次跑 mnist 前下載：

```bash
sh data/mnist/download.sh
```

## 6. 把 leanai 當相依套件

在你自己的 Lake 專案 `lakefile.lean` 加一行（路徑依你的佈局調整）：

```lean
require leanai from "../leanai"
```

之後即可 `import Tensor`、`import Data`、`import NN` 等，模組名與在
leanai 內部使用時完全相同。若你的執行檔要連結 ir 加速後端，
參考 `ai/lm/lakefile.lean` 的平台條件連結參數寫法
（macOS 連 Cranelift + MPS，Linux 連 CPU 後端）。

## 常用指令表

| 目的 | 指令 |
|---|---|
| 建置全部 | `lake build` |
| 建置單一函式庫 | `lake build Tensor`（換成任一 lib 名） |
| 執行單檔程式 | `lake env lean --run MyFile.lean` |
| 只檢查編譯 | `lake env lean MyFile.lean` |
| 執行內建執行檔 | `lake exe <名稱> <參數>` |
| 建加速後端 | `sh util/ir/build.sh` |
| 下載 MNIST | `sh data/mnist/download.sh` |

## 練習

1. 改 `Hello.lean`，印出 `NDArray.eye 3` 與 `NDArray.linspace 0 10 11`，
   先猜輸出再執行驗證。（提示：`eye` 是單位矩陣。）
2. 跑 `lake env lean --run sci/tensor/Demo.lean`，挑一個你沒看過的函數，
   在 `sci/tensor/Tensor/` 裡找到它的定義讀一遍。
3. 建一個自己的小專案目錄，用 `require leanai from "..."` 引入，
   寫一支 `import Data` 的程式印出 `Data` 裡任一型別的名稱。
   （提示：`lake new` 建專案後改 `lakefile.lean` 與 `lean-toolchain`。）

## 下一步

依興趣選路線（見[教學首頁](README.md)），或直接進
[01 Tensor](01-tensor.md) 從陣列開始。
