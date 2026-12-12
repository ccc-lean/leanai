# lm — 專門學習 Lean 的小型語言模型

用 **Lean 本身**（leanai 的 **irnn** 引擎）訓練的、專門學習 Lean 程式碼的
小型字元級語言模型。作法仿照 tiny-lm：先在 Lean 程式碼語料上**預訓練**，
再在「提示 → Lean 程式碼」語料上**微調**，最後依提示生成 Lean 程式碼。

專案位置：`leanai/model/lm/`（巢狀在 leanai 樹裡的獨立 Lake 套件，
`require leanai from "../.."`，不修改 leanai 本體）。

## 設計

| 項目 | 內容 |
|---|---|
| 引擎 | leanai 的 irnn：小型 GPT（單頭因果自注意力 + 前饋網路）+ tape 自動微分 + AdamW；matmul 走 ir 後端（macOS：Cranelift + Metal MPS；Linux：CPU 後備） |
| 模型 | 字元級 GPT，dim 40、ctx 160、vocab 109、**28,149 個參數** |
| 預訓練語料 | `../../data/corpus/lean-pretrain.txt`（128,836 字元，1,570 份文件）：程式合成的 Lean 宣告片段（def / theorem / inductive / structure / #eval，名字與數字隨機變化）+ 從 leanai 原始碼過濾出的乾淨程式碼區塊（70 塊、20,690 字元） |
| 微調語料 | `../../data/corpus/lean-finetune.txt`（61,651 字元，650 個範例）：固定格式「`-- Q: 提示` → Lean 程式碼 → `§` 結尾」 |
| 字彙表 | 兩份語料的全部字元，109 個（ASCII + 常見 Lean Unicode 符號 → ∀ ∃ λ α β ≤ ≥ ≠ ∈ ⟨ ⟩ ∧ ∨ ¬ 等） |
| 語料產生 | `DataGen.lean`（純 Lean、固定種子、可重現），`lake exe data-gen` 重新產生兩份語料 |

微調範例長這樣：

```lean
-- Q: prove that n + 0 = n
theorem add_zero (n : Nat) : n + 0 = n := by
  simp
§
```

> 語料路徑說明：目前語料放在專案內的 `../../data/corpus/lean-pretrain.txt` 與
> `../../data/corpus/lean-finetune.txt`。`Main.lean` 的 `runTrain` 把路徑集中在兩個
> 變數（`prePath` / `ftPath`），可用 `--pretrain-data` / `--finetune-data`
> 參數覆寫。日後 leanai 重構把語料移到 `leanai/data/corpus/` 時，
> 只需改這兩個預設值（或傳入 `../../data/corpus/pretrain.txt` 等路徑）。

## 怎麼跑

前置條件：先建好 leanai 的 ir 後端（macOS 上會建 Cranelift + Metal MPS，
之後訓練/生成自動使用 MPS；Linux 上建 CPU 後備）：

```bash
cd leanai/model/lm
sh ../../ir/build.sh        # 只需做一次（或後端有更新時）
lake build                  # 建置 lm 與 data-gen
```

訓練（預訓練 1100 步 + 微調 3000 步）與生成：

```bash
lake exe lm                                  # 完整訓練 + 生成範例
lake exe lm train --pretrain-steps 1100 --finetune-steps 3000
lake exe lm generate                         # 載入 checkpoint.bin 用預設提示生成
lake exe lm generate --prompt "-- Q: prove that n + 0 = n
" --n 160 --seed 3
lake exe lm generate --checkpoint checkpoint-pretrain.bin   # 只預訓練的模型
lake exe data-gen                                 # 重新產生語料（固定種子）
```

輸出檔案：

- `checkpoint-pretrain.bin` — 預訓練後的權重（含設定與字彙表，irnn 格式）
- `checkpoint.bin` — 微調後的權重
- `train_log.txt` — 兩階段每 50 步的 loss 紀錄
- `samples.txt` — 預訓練自由生成 + 微調後依提示生成的範例

## 實測結果（Linux CPU，1.5 核）

- 建置：`lake build data-gen lm` 成功（leanai 函式庫已快取時約 10 秒）。
- 訓練：預訓練 1100 步 loss **3.56 → 2.22**；微調 3000 步 loss
  **1.90 → 0.19**；總時間 **351 秒**（含生成範例）。
  學習率預訓練 0.005、微調 0.003，皆線性衰減到 10%。
- 生成：溫度 0.5 抽樣（`--temp` 可調，0 為 greedy；irnn 內建 `generate`
  是溫度 1，小模型容易散掉，所以 Main.lean 用 `gptLogitsValue` 自己實作
  溫度抽樣）。checkpoint 存/載往返驗證：新程序載入 `checkpoint.bin`
  生成結果與訓練結束時一致（同 seed）。
- 品質（誠實評估）：微調後的模型對常見模板能生成**完全正確**的 Lean
  （見下方 add_comm、fact、triple），格式（`-- Q:` 提示 → 宣告 → `§`）
  學得很穩；但也會把定理敘述寫錯（如把 `n + 0 = n` 生成成
  `theorem zero_add (n : Nat) : n + n = n`）、函數名拼錯、數字對不上，
  inductive 型別定義與 #eval 提示的生成仍然很差。預訓練後的自由生成
  只有 Lean 關鍵字碎片，離可讀程式碼還很遠。

生成範例（節錄自 `samples.txt`）：

```lean
-- Q: prove that a + b = b + a for natural numbers
theorem add_comm (a b : Nat) : a + b = b + a := by
  omega

-- Q: define factorial recursively
def fact : Nat → Nat
  | 0 => 1
  | n + 1 => (n + 1) * fact n

-- Q: define a function triple that multiplies a natural number by 3
def triple (n : Nat) : Nat := 3 * n
```

也有這種「格式對、內容錯」的：

```lean
-- Q: prove that n + 0 = n
theorem zero_add (n : Nat) : n + n = n := by
  simp
```

## 誠實的限制

- 這是 2.8 萬參數的小模型，生成的 Lean 是「看起來像 Lean」：關鍵字、括號、
  證明骨架（`theorem ... := by simp/omega`）學得不錯，但**一般不能通過
  Lean 編譯**，定理敘述與證明經常對不上，不要拿它產生的證明當真的。
- 上下文只有 160 個字元，學不到長距離依賴；單頭注意力、無 LayerNorm，
  是 irnn 小型 GPT 的既有設計。
- 語料是合成模板 + leanai 片段，風格偏向初學者範例，不代表真實大型
  Lean 專案（如 Mathlib）的寫法。
- 生成預設溫度 0.5 隨機抽樣，同一提示每次結果不同（seed 固定時可重現）；
  溫度拉高到 1 會明顯變差，greedy（`--temp 0`）則容易重複。
