# 《lean——從函數到數學證明》

一本從**函數式編程**出發，走到**數學證明**的 Lean 4 入門書。
以科里–霍華對應（Curry–Howard correspondence）為主軸：
命題即型別、證明即程式——你已經會的函數式編程，就是數學證明。

> **前置**：[《lean 語言入門》](../basic/README.md)（型別、函數、歸納型別、do 記法）
> **所有程式碼**：[code/](code/) 下每章一支，`lake env lean` 直接執行

## 三種學習環境

```bash
# ① 終端機 REPL（快速試算）
.lake/build/bin/leanrepl

# ② 執行程式檔（在 leanai 根目錄下）
lake env lean doc/book/math/code/01-curry-howard.lean

# ③ notebook：瀏覽器 Colab 式環境
lake build colabkernel colabdemo
lake exe colabdemo --port 8502 --file doc/book/math/notebook/01-curry-howard.ipynb
```

## 目錄

| 章 | 檔案 | notebook | 主題 | 關鍵詞 |
|---|---|---|---|---|
| 1 | [01-curry-howard.md](01-curry-howard.md) | [ipynb](notebook/01-curry-howard.ipynb) | 科里–霍華對應 | Prop、證明即項、蘊含即函數、currying |
| 2 | [02-connectives.md](02-connectives.md) | [ipynb](notebook/02-connectives.ipynb) | 邏輯連接詞 | And/Or/True/False、intro/elim、爆炸原理 |
| 3 | [03-quantifiers.md](03-quantifiers.md) | [ipynb](notebook/03-quantifiers.ipynb) | 量詞與相依型別 | ∀=Pi、∃=Sigma、Even、選擇函數 |
| 4 | [04-equality.md](04-equality.md) | [ipynb](notebook/04-equality.ipynb) | 相等型別 | Eq.refl、替換原理、transport |
| 5 | [05-tactics.md](05-tactics.md) | [ipynb](notebook/05-tactics.ipynb) | 戰術模式 | intro/apply/rw/simp/omega/calc |
| 6 | [06-induction.md](06-induction.md) | [ipynb](notebook/06-induction.ipynb) | 數學歸納法 | Nat 歸納、addComm、遞迴=歸納 |
| 7 | [07-peano.md](07-peano.md) | [ipynb](notebook/07-peano.ipynb) | 重建自然數 | 皮亞諾公理、MyNat、add/mul |
| 8 | [08-orders-classical.md](08-orders-classical.md) | [ipynb](notebook/08-orders-classical.ipynb) | 次序與古典邏輯 | ≤ 歸納定義、排中律、Decidable |
| 9 | [09-groups.md](09-groups.md) | [ipynb](notebook/09-groups.ipynb) | 群論初步 | Monoid/Group、消去律、冪 |
| 10 | [10-mathlib.md](10-mathlib.md) | [ipynb](notebook/10-mathlib.ipynb) | 走向 Mathlib | ring、抽象層次、知識地圖 |

## 這本書的主線

```mermaid
flowchart LR
    A[函數式編程<br/>型別 / 函數 / 歸納型別] -->|命題即型別| B[科里–霍華對應]
    B --> C[邏輯連接詞<br/>= 歸納型別]
    B --> D[量詞<br/>= 相依型別]
    C --> E[證明組合<br/>= 函數組合]
    D --> E
    E --> F[戰術模式<br/>證明狀態機]
    E --> G[歸納法<br/>= 結構化遞迴]
    F --> H[自製算術<br/>皮亞諾 → 群論]
    G --> H
    H --> I[Mathlib<br/>社群數學庫]
```

## 這本書怎麼教證明

- **不變的比喻**：每個邏輯概念都先給「程式版」再給「數學版」
- **自己動手定義**：連接詞、量詞、自然數、 $\le$ 全部自製一遍，
  Lean 內建版只是對照
- **證明與程式同構**：遞迴函數寫對了，歸納證明就寫對了一半
- **TeX 可渲染**：數學式以 GitHub 能顯示的 `$...$` 書寫

## 前置需求

- 已建置 leanai（見 [入門教學](../../tutorial/00-getting-started.md)）
- 讀過 [《lean 語言入門》](../basic/README.md)（特別是歸納型別與 do 記法）

## 授權與回饋

本書隨 leanai 專案發布（見根目錄 LICENSE）。發現錯誤請開 issue。
