# 附錄：指令速查表

忘記指令時查這裡。所有指令都在**儲存庫根目錄**執行（除非特別註明）。章節教學見 [README](README.md)。

## 基本建置與執行

```bash
lake build                     # 建置全部函式庫（第一次數分鐘）
lake build Tensor Data NN      # 只建置指定的 lean_lib
lake build imgtool             # 建置單一執行檔
lake exe imgtool info a.bmp    # 建置（若需要）並執行，參數直接跟在後面
./.lake/build/bin/imgtool info a.bmp   # 直接執行已建置的執行檔
lake env lean 你的檔案.lean             # 編譯並執行 #eval / #query 等（不需 main）
lake env lean --run 你的檔案.lean       # 執行檔案裡的 main
lean --version                 # 應為 Lean 4.36.0（lean-toolchain 指定）
```

在自己的 Lean 檔案裡引入：`import Leanai`（主要函式庫一次全引入），或只引入需要的：`import Tensor`、`import Data`、`import NN`、`import IRNN`、`import ML`、`import RStat`、`import RPlot`、`import Web`、`import DB`、`import Agent`、`import GUI`、`import Image`、`import FFmpeg`、`import Expert`、`import PExpert`、`import Mc`、`import Sym`（及 `DE`/`GR`/`NM`/`QM`）、`import Ct`、`import Tex`、`import Crypto`、`import Graph`、`import World`、`import IR`、`import Lib`。新函式庫不在 `Leanai` 裡，要另外引入：`import Cli`（[16 章](16-cli.md)）、`import Office`（[17 章](17-office.md)）、`import Notebook`（[18 章](18-notebook.md)）、`import Anim`（[19 章](19-anim.md)）、`import LLM`（[20 章](20-llm.md)）；形狀型別 Tensor 在 `import Tensor` 裡（`Tensor.Typed`，字面值另加 `import Tensor.Typed.Elab`，[21 章](21-typed-tensor.md)）。

## 執行檔一覽（lakefile.lean 的 lean_exe）

「前置」欄是連結該執行檔前要先建置的原生後端（見下一節）；「—」表示純 Lean、直接可跑。

| 執行檔 | 用途 | 前置 |
|---|---|---|
| `gpt` | 字元級 GPT 訓練/生成（`lake exe gpt [語料] [步數] [模型路徑]`、`--load` 載入生成） | — |
| `mnist` | MNIST MLP/CNN 訓練（`lake exe mnist [mlp\|cnn] [步數] [樣本數]`） | —（需 MNIST 資料，見下） |
| `frozenlake` | 凍湖環境動畫（`--mode ansi\|human\|none`、`--episodes N`、`--port P`） | web TLS |
| `cartpole` | 倒立擺環境動畫（參數同上） | web TLS |
| `world` | world 隨機策略模擬（`lake exe world --episodes 5`） | — |
| `gymenv` | Gymnasium 環境隨機策略（`--env <id>` 必填，如 `Pong-v4`） | — |
| `agent` | LLM 程式助理（REPL / 單次 / `--jsonl`，見 [13 章](13-agent.md)） | web TLS + API 金鑰 |
| `dbtest` | db 測試 | db |
| `dbdemo` | db 示範（記憶體 SQLite） | db |
| `videomlp` | 影片 → 畫格 → 張量 → irnn MLP 推論示範 | ffmpeg + ir |
| `ffmpegtest` | ffmpeg 測試（媒體現場生成） | ffmpeg |
| `guihello` | GUI 計數器/問候示範（字串協定） | gui native |
| `guiprogress` | GUI 素數進度示範（JSON 協定；在 `util/gui/` 目錄下執行） | gui native |
| `guiprotocoltest` | GUI 協定單元測試 5 項（不需視窗） | — |
| `irnndemo` | irnn 展示（對應 nn/Demo 的範例） | ir |
| `irnnconnect4` | AlphaZero 重力四子棋（`train` / `eval` / `play` / `selftest`） | ir |
| `world_ppo` | PPO 訓練/評估/播放（`--env <id>`、`--mode train\|eval\|play`、`--selftest`） | ir |
| `irnnmnist` | irnn 版 MNIST（參數同 `mnist`，第 4 參數可覆寫資料路徑） | ir（需 MNIST 資料） |
| `irnngpt` | irnn 版字元級 GPT（參數同 `gpt`） | ir |
| `irnntest` | irnn 測試 | ir |
| `irtest` | ir 後端測試 11 項（含 MPS 檢查，見下） | ir |
| `imgtool` | 影像處理命令列（`info`/`gray`/`pipe`/`convert`…，見 [12 章](12-gui-image-ffmpeg.md)） | — |
| `gomoku` | 五子棋（`lake exe gomoku <p\|c> <p\|c>`，p=人 c=電腦） | — |
| `llm` | SmolLM2-135M 推論（`--prompt "..." --max-tokens 32`、`--temp/--top-k/--top-p/--seed`、`--instruct`、`--show-ids`，見 [20 章](20-llm.md)） | —（需下載權重，見下） |
| `notebookdemo` | Streamlit 式 ML 遊樂場（`--port 8501`，瀏覽器開 http://127.0.0.1:8501/，見 [18 章](18-notebook.md)） | web TLS |

## 原生後端建置腳本

純 Lean 函式庫不需要任何後端；只有連結它們的執行檔需要。各自建置一次即可：

| 後端 | 指令 | 需要 | 誰用它 |
|---|---|---|---|
| ir（加速） | `sh util/ir/build.sh` | macOS：cargo + clang（Cranelift JIT + Metal MPS）；Linux：自動改走 `ir/cpu` 純 C 後端（只需 cc） | `irtest`、`irnn*`、`world_ppo`、`videomlp` |
| ir CPU（手動） | `sh util/ir/cpu/build.sh` | cc | 同上（Linux 時 `util/ir/build.sh` 已自動呼叫） |
| db | `sh util/db/build.sh` | cargo、cc | `dbtest`、`dbdemo` |
| web TLS | `sh web/tls/build.sh` | cargo、cc | `agent`、`frozenlake`、`cartpole`、`notebookdemo` |
| gui native | `sh util/gui/native/build.sh` | cargo、cc；Linux 另需 WebKitGTK 開發套件 | `guihello`、`guiprogress` |
| ffmpeg shim | `sh util/ffmpeg/build.sh` | cc、pkg-config、libav 開發函式庫 | `ffmpegtest`、`videomlp` |

補充：

- `util/ffmpeg/build.sh` 也被宣告成 Lake target，建置 `ffmpegtest`/`videomlp` 時會自動執行；手動先跑一次可以提早發現缺套件。CLI 部分（probe/剪輯）另外需要 PATH 上有 `ffmpeg`/`ffprobe`，或設 `LEANAI_FFMPEG` 指向工具目錄。
- Linux GUI 前置套件（Ubuntu 24.04）：`sudo apt-get install -y libwebkit2gtk-4.1-dev libgtk-3-dev libayatana-appindicator3-dev librsvg2-dev`；macOS 需 Xcode 命令列工具與 Rust。
- 後端腳本會刪掉舊的執行檔強制重連結，改完後端程式碼重跑腳本 + `lake build <執行檔>` 即可。

### MPS（Apple GPU）檢查

MPS 只在 macOS 上，經由 ir 後端提供（大 matmul 走 Metal Performance Shaders）。在 Mac 上確認整條鏈正常：

```bash
sh util/ir/build.sh                              # Cranelift JIT + Metal MPS
lake build irtest && ./.lake/build/bin/irtest    # 11 項測試應全過
lake build irnntest && ./.lake/build/bin/irnntest
```

Linux 沒有 MPS：`sh util/ir/build.sh` 自動建置 `ir/cpu` 純 C 後端（相同 FFI 符號），功能相同、只是 CPU 執行。

## 資料與模型路徑

模型程式與權重集中在 `ai/`，資料檔與資料程式集中在 `data/`（模組名不隨資料夾改變，`import NN`/`import Data` 照常）：

```
ai/
├── nn/ irnn/ ml/          # 神經網路 / 加速版 / 古典 ML
├── expert/ pexpert/ mc/   # 專家系統 / 貝氏網路 / 機率建模
├── agent/ game/ ppo/      # 程式助理 / 五子棋 / PPO
├── lm/               # 學 Lean 的小語言模型（獨立 Lake 套件，在其目錄內建置）
├── llm/              # LLM 推論；llm/weights/ 放 SmolLM2 權重（不進 git）
└── weights/               # 權重 .bin：gpt.bin、irnn-gpt.bin、c4_az.bin、
                           #   frozenlake_ppo.bin、cartpole_ppo.bin、walker2d_ppo.bin
data/
├── Data/                  # Data 函式庫程式碼（DataFrame、MNIST 載入、Datasets…）
├── mnist/                 # MNIST IDX 資料檔（download.sh 下載，不進 git）
├── corpus/                # 語料：gpt-zh.txt、lean-pretrain.txt、lean-finetune.txt
└── examples/              # iris.csv 等範例資料
```

常用預設路徑（都在根目錄執行時相對成立）：

| 用途 | 路徑 |
|---|---|
| GPT 權重 | `ai/weights/gpt.bin`（`gpt` 預設）、`ai/weights/irnn-gpt.bin`（`irnngpt` 預設） |
| 四子棋權重 | `ai/weights/c4_az.bin`（`irnnconnect4 --out` 預設） |
| PPO 權重 | `ai/weights/<環境>_ppo.bin`（`world_ppo --save` 預設） |
| GPT 語料 | `data/corpus/gpt-zh.txt`（例：`lake exe gpt data/corpus/gpt-zh.txt 4000`） |
| MNIST | `data/mnist/train-images-idx3-ubyte` 等 4 個 IDX 檔 |
| SmolLM2 權重 | `ai/llm/weights/model.safetensors`（269 MB，下載見下）+ `config.json`/`tokenizer.json` |

### MNIST 下載

IDX 資料檔不進 git，clone 後下載一次（冪等，已存在就跳過；需要 curl 或 wget）：

```bash
sh data/mnist/download.sh
```

`mnist` 的資料路徑寫死為 `data/mnist/...`，所以要在根目錄執行；`irnnmnist` 可用第 4 個參數覆寫資料目錄。

### SmolLM2 權重下載

`model.safetensors`（269 MB）不進 git，clone 後下載一次（`config.json`、`tokenizer.json` 已在 repo 裡）：

```bash
cd ai/llm/weights
curl -L -o model.safetensors \
  https://huggingface.co/HuggingFaceTB/SmolLM2-135M/resolve/main/model.safetensors
md5 model.safetensors   # 應為 ed84ea35562527c34d9f6785c9494b2c
cd ../../..
lake build llm && ./.lake/build/bin/llm --prompt "The capital of France is" --max-tokens 32
```

純 Lean CPU 約 0.6 tok/s，32 tokens 約 1 分鐘（見 [20 章](20-llm.md)）。

## 常用測試指令

```bash
lake env lean --run ai/agent/tests/Check.lean   # agent 離線測試（不需金鑰）
lake env lean --run ai/mc/tests/Check.lean      # mc 18 項
lake env lean ai/expert/Expert/DSLExamples.lean # expert 範例
lake env lean ai/pexpert/PExpert/ProbDSLExamples.lean
lake env lean sci/sym/Sym/Examples.lean                # sym 範例
lake env lean sci/sym/Sym/SelfCheck.lean               # 每行應為 "OK..."
lake env lean sci/sym/DE/Tests.lean                    # 每行應為 true（GR/NM/QM 同理）
lake env lean util/tex/tests/Test3.lean                 # 無輸出即通過
lake build guiprotocoltest && ./.lake/build/bin/guiprotocoltest
lake env lean --run util/cli/tests/CliCheck.lean        # Cli 74 項
lake env lean --run util/office/tests/OfficeCheck.lean  # Office 32 項
lake env lean --run util/notebook/tests/NotebookCheck.lean  # Notebook 30 項
lake env lean --run sci/anim/tests/AnimCheck.lean      # Anim 36 項
lake env lean --run ai/llm/tests/LlmCheck.lean     # LLM 33 項（需權重）
lake env lean --run sci/tensor/tests/TypedCheck.lean   # 形狀 Tensor（編譯期 + 30 項）
```

## 疑難排解

| 症狀 | 處理 |
|---|---|
| `no configuration file ... lakefile` | `lake` 必須在儲存庫根目錄執行（單一套件） |
| 版本錯誤 | `lean --version` 應為 4.36.0；elan 會依 `lean-toolchain` 自動切換 |
| 連結錯誤提及 `leanai_db` / `leanweb_tls` | 先建置 Rust 後端：`sh util/db/build.sh`、`sh web/tls/build.sh`（只有執行檔需要） |
| 連結錯誤提及 `leanai_ir` / `leanai_ir_cpu` / `leanai_ir_mps` | 先跑 `sh util/ir/build.sh`（Linux 自動走 CPU 後端、macOS 建 MPS） |
| 連結錯誤提及 `leanai_gui_native` / WebKitGTK | 先跑 `sh util/gui/native/build.sh`；Linux 先裝 WebKitGTK 開發套件（見上） |
| `util/ffmpeg/build.sh` 失敗（pkg-config 找不到 libav） | 裝 libav 開發函式庫：macOS `brew install ffmpeg`、Ubuntu `apt install ffmpeg` 與 `libavformat-dev` 等 |
| ffmpeg 操作回傳「無法執行 … 請安裝 ffmpeg」 | PATH 上沒有 util/ffmpeg/ffprobe，或設 `LEANAI_FFMPEG` 指向工具目錄 |
| `lake exe mnist` 找不到檔案 | 在根目錄執行；IDX 不存在時先 `sh data/mnist/download.sh` |
| `guiprogress` 找不到 `examples/progress/page.html` | 它讀相對路徑，要在 `util/gui/` 目錄下執行：`cd gui && ../.lake/build/bin/guiprogress` |
| agent 報「未指定供應商」/「請先設定環境變數」 | 設定 `NVIDIA_API_KEY` 或 `MINIMAX_API_KEY`；或用 `--provider`/`AGENT_PROVIDER` 指定（見 [13 章](13-agent.md)） |
| agent 工具被拒絕 | `bash`/`write_file` 需確認；互動模式回答 `y`，或加 `-y`（JSON Lines 模式要 `"auto": true`） |
| `imgtool` 報不支援的格式 | 輸入支援 bmp/ppm/pgm/pnm/png/jpg；PNG 僅 8 位非交錯（見 [12 章](12-gui-image-ffmpeg.md)） |
| `ignoring missing manifest` 警告 | 不影響編譯，可以忽略 |
| rstat 的 `tests/run_check.sh` 失敗 | 需要 `pip install scipy`（對照驗證用，非必要） |
| `llm` 找不到 `model.safetensors` | 權重不進 git，先下載（見上「SmolLM2 權重下載」）；在根目錄執行或用 `--weights DIR` |
| `llm` 生成很慢 | 純 Lean CPU 約 0.6 tok/s 是目前定位；先減 `--max-tokens`（見 [20 章](20-llm.md)） |
| PDF 裡的中文變 `?` | `Office.Pdf` 內建 Helvetica 不支援 CJK；中文報告改用 xlsx（見 [17 章](17-office.md)） |
| notebook 頁面所有人看到同一狀態 | 單一全域狀態，本機單人工具定位（見 [18 章](18-notebook.md)） |
| anim 的 mp4 編不出來 | 需要編入 librsvg 的 ffmpeg；動畫 SVG 本身不需要（見 [19 章](19-anim.md)） |
| `mat!`/`badd!` 找不到 | 另外 `import Tensor.Typed.Elab`（見 [21 章](21-typed-tensor.md)） |

## 章節地圖

[README](README.md) ·
[00 入門](00-getting-started.md) ·
[01 Tensor](01-tensor.md) ·
[02 DataFrame](02-dataframe.md) ·
[03 統計與繪圖](03-rstat-rplot.md) ·
[04 機器學習](04-ml.md) ·
[05 神經網路 nn](05-nn.md) ·
[06 加速神經網路 irnn](06-irnn.md) ·
[07 模型總覽](07-ai.md) ·
[08 網頁與 HTML](08-web-html.md) ·
[09 資料庫](09-db.md) ·
[10 圖演算法](10-graph.md) ·
[11 強化學習](11-world.md) ·
[12 GUI/影像/影音](12-gui-image-ffmpeg.md) ·
[13 程式助理](13-agent.md) ·
[14 專家與符號](14-expert-sym.md) ·
[15 IR 後端](15-ir.md) ·
[16 CLI 與終端機 UI](16-cli.md) ·
[17 Excel 與 PDF](17-office.md) ·
[18 互動式資料應用](18-notebook.md) ·
[19 數學動畫](19-anim.md) ·
[20 LLM 推論](20-llm.md) ·
[21 形狀型別 Tensor](21-typed-tensor.md)
