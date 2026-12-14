# Grammar.lean — 生成文法（Chomsky 階層）

> 對應程式：[`Ct/Grammar.lean`](Ct/Grammar.lean)

## 1. 理論背景：從辨識到生成

[`Fsm.md`](Fsm.md) 的有限狀態機是「辨識」觀點——給一個字串，問接不接受。
生成文法是反過來的觀點：**從起始符號出發，長出所有合法的字串**。

生成文法的歷史動機來自語言學：Chomsky（1956）想刻劃自然語言的句法，
發現有限狀態機（當時流行的行為主義語言模型）連
「the man who ... is here」這種中央嵌入式結構都無法描述
（ $a^n b^n$ 的語言學版本）。他因此提出文法階層，
並證明它與自動機階層一一對應。

生成文法 $G = (N, \Sigma, P, S)$ ：

- $N$ ：非終端符號（sentence symbols）——尚未展開的中間結構
- $\Sigma$ ：終端符號（terminal symbols）——最終字串的字元
- $P$ ：改寫規則 $\alpha \to \beta$ （把 $\alpha$ 改寫成 $\beta$ ）
- $S \in N$ ：起始符號

推導（derivation）是從 $S$ 反覆套用規則；文法生成的語言是
$L(G) = \{\, w \in \Sigma^* : S \Rightarrow^* w \,\}$

## 2. Chomsky 階層：依規則形式分四層

| 層級 | 規則形式限制 | 語言類別 | 辨識自動機 |
|---|---|---|---|
| 3 型（正規） | $A \to a$ 、 $A \to aB$ | 正規語言 | 有限狀態機（[`Fsm.lean`](Fsm.md)） |
| 2 型（上下文自由） | $A \to \beta$ （左式單一非終端） | CFL | 下推自動機 |
| 1 型（上下文有關） | $\alpha A \gamma \to \alpha \beta \gamma$ （不縮短） | CSL | 線性有界自動機 |
| 0 型（無限制） | 無 | 遞迴可列舉語言 | 圖靈機（[`Turing.lean`](Turing.md)） |

每層真包含下層（階層嚴格）——本檔的範例正是層層升級的證據。

## 3. 程式展現的概念

**改寫是查找 + 替換**。`rewrite` 做三件事：
用 `leftmost` 找左式在句型中的最左出現位置、
用 `findRule` 按規則表順序選規則、
把該位置替換成選中的右式。
`Grammar.gen` 反覆改寫直到句型全是終端符號。

```mermaid
flowchart TD
    A["S"] -->|套 S → a S b| B["a S b"]
    B -->|套 S → a S b| C["a a S b b"]
    C -->|套 S → ε| D["a a b b"]
    D -->|無非終端| E["完成：L(G) 的成員"]
```

**隨機種子決定推導路徑**。`nextSeed` 是線性同餘產生器
（LCG： $s' = (1103515245\,s + 12345) \bmod 2^{31}$ ，C 語言 `rand` 的經典參數），
`randBelow` 用它選出「第幾條候選規則」。同一個種子產生同一條推導——
**推導的可重現性**。文法定義的是所有推導的集合；
單次 `gen` 只是抽樣其中一條。

## 4. 範例與階層對照

### `anbn`： $a^n b^n$ （2 型）

規則： $S \to aSb \mid \varepsilon$ 。每次套用同時生成一個 a 和一個 b——
**同步生成**保證個數相等。這正是 [`Fsm.md`](Fsm.md) 泵引理證明
DFA 做不到的語言：有限狀態無法「記住已生成幾個 a」。

### `anbncn`： $a^n b^n c^n$ （1 型）

規則需要**兩層同步**（a、b、c 三段個數一致）——
連下推自動機的單一堆疊也不夠。這是層級嚴格性的第二個證據：
1 型文法真包含 2 型。

### `exp`：算術運算式（2 型）

```text
E → E + E | E * E | ( E ) | num
```

程式語言文法的原型——`Grammar.gen` 會生成像
`num + ( num * num ) + num` 這樣的運算式。
二義性（同一字串多棵推導樹）是編譯器設計的核心議題。

### `english`：自然語言片段（2 型）

Chomsky 的原始動機： $S \to NP\ VP$ 之類的句法規則。
`gen` 會生成「the the sheep」這類語法對但語義荒謬的句子——
展示**句法與語義的分離**。

## 5. 推導樹與文法二義性

推導的歷史形成一棵**推導樹**（parse tree）。同一字串若有多棵不同的
推導樹，稱文法**二義**（ambiguous）——`exp` 的 `E → E + E` 規則
使得 `num + num * num` 有兩種讀法（先加或先乘）。
編譯器要求無二義文法或優先級解析。

```mermaid
flowchart TD
    S1["E"] --> P1["E + E"]
    P1 --> A1["num"] 
    P1 --> M1["E * E"]
    M1 --> N1["num"]
    M1 --> N2["num"]
```

## 6. 與其他模組的關聯

```text
Fsm.lean ←── 3 型 ⊂ 2 型 ⊂ 1 型 ⊂ 0 型 ──→ Turing.lean
（DFA 辨識）        （Chomsky 階層）        （圖靈機）
        ↘                本檔：生成觀點              ↙
Lambda.lean / CurryHoward.lean（λ 演算：計算的另一種表達）
```

- **與 `Fsm.lean`**：正規文法 ↔ DFA 等價（3 型）；
  本檔的 `anbn` 證明 2 型超出 DFA
- **與 `Turing.lean`**：0 型文法 = 圖靈機辨識的語言
  （遞迴可列舉）；`tmAnbncn` 圖靈機辨識 $a^n b^n c^n$ ，
  與本檔的 `anbncn` 文法「生成」同一語言——**生成 vs 辨識**
- **與 `Mu.lean`**：文法生成的枚舉本身就是遞迴可列舉的定義——
  枚舉所有推導的圖靈機等價於 μ-遞迴的搜尋

## 7. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| 推導 = 規則的有限套用序列 | `rewrite` 的迭代 |
| $L(G) = \{w : S \Rightarrow^* w\}$ | `gen` 的終止條件（無非終端） |
| 隨機推導的可重現性 | LCG 種子（`nextSeed`） |
| 階層嚴格性 | `anbn`（2 型）、`anbncn`（1 型）的存在 |
| 生成 vs 辨識的等價 | 本檔 ↔ `Fsm.lean` / `Turing.lean` |

## 8. 練習

1. 寫一個 2 型文法生成回文（ $w w^{rev}$ ）
2. 實作推導樹的輸出（不只是最終字串）
3. 寫一個 0 型文法（規則可改寫多符號）並與 `Turing.lean` 的
   `tmAnbncn` 對照
4. 實作 CYK 演算法：給定 2 型文法，判定字串是否屬於 $L(G)$
