# MuEqTuring — 圖靈機與 μ-遞迴函數的等價性

> 對應實作：`Ct.Turing`（單帶圖靈機 + 多帶 `MTM` + 通用機 `UTM`）、
> `Ct.Mu`（μ-遞迴函數語法樹 `Code` 與燃料解釋器 `eval`）。
> 本文說明兩個模型**為何等價**、雙向模擬的具體構造，
> 以及在 leanai 中的實作狀態。

## 1. 問題陳述

Church–Turing 論題的具體形式：

 $\text{圖靈機可計算} \;=\; \mu\text{-遞迴可計算}$

兩個模型定義摘要：

| 模型 | leanai 實作 | 計算載體 |
|---|---|---|
| 圖靈機 | `Ct.Turing.TM`（單帶、`delta` 動作表、`fuel` 執行） | 帶子上的符號 |
| μ-遞迴函數 | `Ct.Mu.Code`（`zero`/`succ`/`proj`/`comp`/`prec`/`mu`） | 自然數上的偏函數 |

等價性要證明兩個方向：

1. **方向一（遞迴函數 $\preceq$ 圖靈機）**：每個 `Code` 都能編譯成一台圖靈機
2. **方向二（圖靈機 $\preceq$ 遞迴函數）**：每台圖靈機的行為都能用 `Code` 寫出

```mermaid
flowchart LR
    A["Code（μ-遞迴）"] -->|"方向一：逐建構子編譯"| B["TM"]
    B -->|"方向二：Gödel 編碼 + μ 搜尋"| A
    A --- A2["零 / 後繼 / 投影<br/>合成 / 原始遞迴 / μ"]
    B --- B2["帶子 / 狀態機<br/>無限磁帶 / 可能不停機"]
```

## 2. 方向一：μ-遞迴函數 ⇒ 圖靈機

對語法樹歸納：為每個建構子構造一台機器，約定帶上資料格式為
「 $k$ 個一進制數，以 $\#$ 分隔」——每台編譯出的機器都維持此格式。

| 建構子 | 圖靈機的構造 |
|---|---|
| `zero` | 清掉第一段（寫成空白） |
| `succ` | 走到第一段末尾，補一個 1 |
| `proj i` | 複製第 $i$ 段到帶首（來回搬運 $|x_i|$ 次） |
| `comp f gs` | 依序執行 $g_1,\dots,g_k$ 的機器（各機器輸出格式 = 輸入格式），再串接 $f$ 的機器 |
| `prec f g` | 遞迴計數器迴圈：先跑 $f$ 得 $R(\bar x, 0)$ ；之後每輪把「遞迴變數 − 1」、套 $g$ 一次 |
| `mu f` | 無界搜尋迴圈： $y = 0, 1, 2, \dots$ 逐個套 $f(\bar x, y)$ ，等於 0 就停機輸出 $y$ |

`prec` 與 `mu` 的迴圈結構：

```mermaid
flowchart TD
    A["prec f g：帶上 x̄ # n"] --> B["跑 f：得 R(x̄, 0)"]
    B --> C{"計數器 n = 0？"}
    C -->|是| D["輸出 R(x̄, n)"]
    C -->|否| E["跑 g：R(x̄, k+1) = g(x̄, k, R(x̄, k))<br/>n := n − 1"]
    E --> C
```

```mermaid
flowchart TD
    A["mu f：帶上 x̄"] --> B["y := 0"]
    B --> C["跑 f(x̄, y)"]
    C -->|結果 = 0| D["輸出 y（停機）"]
    C -->|結果 ≠ 0| E["y := y + 1"]
    E --> C
    E -.->|可能永不輸出| F["不停機 ↔ 偏函數"]
```

**關鍵觀察**：`zero`/`succ`/`proj`/`comp`/`prec` 的機器**必然停機**
（結構組合有界）；只有 `mu` 引入「可能不停機」——這精確對應
μ-遞迴函數是**偏**函數。

## 3. 方向二：圖靈機 ⇒ μ-遞迴函數

難點：帶子無限、狀態離散。解法：**把整個計算編碼成一個自然數**。

### 3.1 帶子編碼

把帶子從讀寫頭切成兩半，各編成二進位數：

 $L = \sum_{i \ge 1} b_{-i} \cdot 2^{\,i-1} \qquad R = \sum_{j \ge 0} b_j \cdot 2^{\,j}$

其中 $b_0$ 是讀寫頭所在格、 $b_{-1}$ 是左一格、 $b_1$ 是右一格。
（空白格 = 0，所以空白半無限帶 = 數字 0，無需特別處理。）

單步的帶子操作全部是**原始遞迴**的算術：

| 動作 | 算術 |
|---|---|
| 讀取頭符號 | $b = R \bmod 2$ |
| 寫入 $b'$ 、右移 | $L' = 2L + b$ 、 $R' = \lfloor R/2 \rfloor$ （先寫： $R' = (R - b) + b'$ ） |
| 寫入 $b'$ 、左移 | $b_L = L \bmod 2$ 、 $L' = \lfloor L/2 \rfloor$ 、 $R' = 2R + b'$ |
| 不動 | 只改寫： $R' = (R - b) + b'$ |

其中 $\bmod\,2$ 、 $\lfloor \cdot / 2 \rfloor$ 都是原始遞迴
（`Ct.Mu` 標準庫的 `mod2`、`div2` 正是這兩個函數）。

### 3.2 組態編碼

加上狀態 $q$ （有限個，用小自然數），整個組態用**配對函數**編成一個數：

$$c \;=\; \langle L, \langle R, q \rangle \rangle, \qquad
\langle x, y \rangle = 2^x (2y + 1)$$

配對的逆運算也是原始遞迴的： $x$ = $c$ 的 2-adic 賦值
（能連除 2 的次數）， $y$ = 連除後再 $\lfloor \cdot / 2 \rfloor$ 。

### 3.3 單步轉移函數是原始遞迴的

 $\mathrm{step}(c)$ 要做的：

1. 解碼出 $q$ 、 $b$ （有限個情況： $q$ 只有 $|Q|$ 種、 $b$ 只有 2 種）
2. 從轉移表選出 $(q', b', D)$ ——**有限個 case 的條件運算**，
   用 `ite`（第三章的條件原語）的巢狀組合表達
3. 依 3.1 的算術改寫帶子、依 $D$ 移動、狀態改為 $q'$

因為 $|Q| \times 2$ 是有限數，整個 $\mathrm{step}$ 是
**原始遞迴函數**（不含 μ）。

### 3.4 $t$ 步演化與停機時刻

走 $t$ 步 = 對 $t$ 做原始遞迴：

 $\mathrm{conf}(0) = \mathrm{encode}(w), \qquad \mathrm{conf}(t+1) = \mathrm{step}(\mathrm{conf}(t))$

接受判定：機器進入接受狀態後凍結（無離開接受狀態的規則），
所以「 $M$ 接受 $w$ 」等價於

 $\exists t,\ \mathrm{state}(\mathrm{conf}(t)) \in \mathrm{accept}$

這是一個**半可判定謂詞**：

- 若已知會停機： $t$ 有界，用原始遞迴的有界搜尋即可
- 若不知道：用無界 $\mu$ 搜尋——找不到就搜下去，**正好對應不停機**

### 3.5 停機時刻與 μ

 $\mu t.\ \bigl(\mathrm{state}(\mathrm{conf}(t)) \in \mathrm{accept}\bigr)$

- 機器停機 → 搜尋成功，回傳停機時刻
- 機器不停機 → 搜尋永不終止 → μ-遞迴函數在該輸入上**無定義**

這就是兩個模型中「不可判定性」的精確對應：
圖靈機的**不停機** ↔ μ-遞迴函數的**無定義**。

## 4. 為什麼剛好等價

```mermaid
flowchart LR
    subgraph 圖靈機
        T1["無限帶子"] --> T2["狀態機跳躍"]
        T2 --> T3["可能不停機"]
    end
    subgraph μ-遞迴函數
        M1["數字編碼資料<br/>（Gödel）"] --> M2["原始遞迴<br/>（有界結構化重複）"]
        M2 --> M3["μ 無界搜尋<br/>（可能無定義）"]
    end
    T1 <-.-> M1
    T2 <-.-> M2
    T3 <-.-> M3
```

兩邊唯一「超越有界計算」的機制——不停機與無界搜尋——
互相對應：都是在說「**有限描述 + 無限耐心**」能計算什麼。

更進一步的 **Kleene 範式定理**：存在一個固定的原始遞迴謂詞 $T(e, \bar x, t)$
（「機器 $e$ 在輸入 $\bar x$ 上於 $t$ 步內停機」）與原始遞迴函數 $U$ ，使

 $f(\bar x) = U\bigl(\mu t.\ T(e, \bar x, t)\bigr)$

——所有 μ-遞迴函數共用**同一個** $T$ 與 $U$ ，只有編碼 $e$ 不同。
`Ct.Turing.lean` 的 `UTM`（通用圖靈機）正是機器層次的對應物：
一台固定的機器，解譯任何編碼過的機器。

## 5. 在 leanai 中的實作狀態

| 項目 | 狀態 | 位置 |
|---|---|---|
| 圖靈機模型（單帶、fuel） | ✅ 已實作 | `Ct.Turing.TM` / `TM.run` |
| 多帶機器 + 通用機 | ✅ 已實作 | `Ct.Turing.MTM` / `UTM.tm` |
| μ-遞迴 DSL + 解釋器 | ✅ 已實作 | `Ct.Mu.Code` / `eval` |
| DSL 標準庫（mod2/div2/配對…） | 🔶 部分（mod2/div2/odd/monus 已有；exp2/配對待補） | `Ct.Mu` |
| 方向一：`Code` → TM 編譯器 | ⬜ 未實作（本文第 2 節為規格） | — |
| 方向二：TM → `Code`（組態編碼 + μ） | ⬜ 未實作（本文第 3 節為規格） | — |
| 有限範圍的計算檢驗 | ✅（兩模型各自的 `#guard`） | `Ct.Mu`、`Ct.Turing` |

## 6. 為什麼「有限範圍檢驗」不等於證明

`Ct.Mu` 的 `#guard`（如 `isqrt` 對 0…200 逐點一致）只檢查了
**測試過的輸入**；等價性是對**所有輸入**的全稱命題，需要歸納證明：

- 方向一：對 `Code` 的結構歸納（每個建構子的機器正確性引理）
- 方向二：對計算步數 $t$ 歸納（組態演化模擬正確性引理），
  再加上「停機 ⟺ μ 搜尋成功」的等價引理

這些引理的陳述在本文第 2、3 節都已是具體的規格；
形式化工作量主要在帶子編碼的簿記。Mathlib 的
`Mathlib/Computability/` 目錄有這個結果的完整形式化可參考。

## 7. 參考

- Wikipedia：[μ-recursive function](https://en.wikipedia.org/wiki/%CE%9C-recursive_function)、
  [Equivalence of TM and μ-recursive functions](https://en.wikipedia.org/wiki/Church%E2%80%93Turing_thesis)
- Cutland, *Computability: An Introduction to Recursive Function Theory*（第 6–7 章）
- Mathlib `Mathlib/Computability/PrimRec.lean`、`Mathlib/Computability/TuringMachine.lean`
- 本專案：`Ct.Turing.lean`（圖靈機、UTM）、`Ct.Mu.lean`（μ-遞迴 DSL）、
  `TmEqRecursive.lean`（雙向模擬，進行中）
