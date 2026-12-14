# Fsm.lean — 有限狀態機（DFA）

> 對應程式：[`Ct/Fsm.lean`](Ct/Fsm.lean)（仿照 `finiteStateMachine/finiteStateMachine.py`）

## 1. 理論背景

有限狀態機是計算理論中最原始的計算模型，也是整個 Chomsky 階層的起點。
歷史上它有兩個來源：一是 McCulloch 與 Pitts（1943）的神經元網路模型，
二是 Kleene（1951）對它的數學化——正規事件（regular events）。
後來 Rabin 與 Scott（1959）給出非確定性版本並證明兩者等價，
這個模型才定型為今天的形式。

確定性有限自動機（DFA）由五個部分組成：

$M = (Q,\ \Sigma,\ \delta,\ q_0,\ F)$

- $Q$ ：狀態的有限集合
- $\Sigma$ ：輸入字母表
- $\delta : Q \times \Sigma \to Q$ ：轉移函數
- $q_0 \in Q$ ：起始狀態
- $F \subseteq Q$ ：接受狀態集合

程式中的對應：

| 數學 | 程式 |
|---|---|
| $Q$ （狀態集） | `String` 名稱的集合（隱含在 `actionMap` 與 `finals` 中） |
| $\Sigma$ | 型別參數 `α`（例如 `Char`）——泛型設計 |
| $\delta$ | `actionMap : List ((String × α) × String)` 查找表 |
| $q_0$ | `start : String` |
| $F$ | `finals : List String` |

注意兩個設計選擇：狀態用 `String` 名稱而非編號（可讀性，對照 networkx
的節點命名）；`δ` 用查找表而非全函數——查不到 = 隱式的
trap state（進入即永遠留在那裡並拒絕），這是教科書常見的「補全」寫法。

## 2. 接受語意的機械化

字串 $w = a_1 a_2 \cdots a_n$ 被 $M$ **接受**，定義是存在一列狀態
$r_0, r_1, \dots, r_n$ 滿足：

$r_0 = q_0, \qquad r_i = \delta(r_{i-1},\ a_i) \quad (1 \le i \le n), \qquad r_n \in F$

程式直接把這個鏈式定義寫成遞迴：

```lean
def runFrom (m : Fsm α) (state : String) : List α → Option String
def accept (m : Fsm α) (s : List α) : Bool
```

`runFrom` 逐字元套 `step`；任何一步查不到轉移就回 `none`（拒絕）。
`accept` 把整條鏈的結果化約為一個 Bool——
「接受與否」在 DFA 層級是**可判定**的（有限步內一定有答案），
這與圖靈機的半可判定形成對比（見 `Turing.md`）。

## 3. 範例：三台機器與它們的界限

```mermaid
flowchart LR
    subgraph even0["even0：偶數個 0"]
        E0["s0"] -->|0| E1["s1"]
        E1 -->|0| E0
        E0 -->|1| E0
        E1 -->|1| E1
    end
```

| 機器 | 語言 | 狀態數 | 意義 |
|---|---|---|---|
| `even0` | 含偶數個 0 的字串 | 2 | 只需記住「奇偶」一個位元的資訊 |
| `an` | $a^n$ | 1 | 什麼都不用記 |
| `anbm` | $a^n b^m$ （先全部 a 再全部 b） | 3 | 記住「已經進入 b 階段」 |

`#eval` 系列示範了接受的行為：`even0.accept "10100"` 為真
（兩個 0）、`anbm.accept "aabaa"` 為假（b 之後又出現 a）。

## 4. DFA 的能力界限：為什麼 $a^n b^n$ 不行

DFA 只有有限個狀態，而「記住已經讀了幾個 a」需要
無限多種可能。這個直覺由**泵引理**（pumping lemma）形式化：

$$\text{若 } L \text{ 是正規語言，則存在 } p \text{ 使得任何 } w \in L,\ |w| \ge p
\text{ 都能寫成 } w = xyz \text{ 且 } xy^k z \in L \text{ 對所有 } k \ge 0$$

對 $a^n b^n$ ：取 $w = a^p b^p$ ， pumping $y$ （全為 a）會破壞
a 與 b 的個數平衡——矛盾，故 $a^n b^n$ 不是正規語言。

這個「不可能性」是 **Chomsky 階層嚴格性的第一個證據**：
要辨識 $a^n b^n$ 必須升級到**下推自動機**（堆疊）——
對應 [`Grammar.md`](Grammar.md) 的 $a^n b^n$ 生成文法。

## 5. Myhill–Nerode：DFA 的深層理論

Myhill–Nerode 定理給出 DFA 的代數刻劃：定義等價關係
$x \sim y \iff$ 「對所有後綴 $z$ ， $xz$ 與 $yz$ 同時屬於或不屬於 $L$ 」。
則：

$L \text{ 是正規語言} \iff \sim \text{ 的等價類有限}$

且最簡 DFA 的狀態數恰為等價類個數。這解釋了 `even0` 為什麼
只要兩個狀態：「0 的奇偶」只有兩種等價類——
**狀態數 = 需要記住的最少資訊量**。

## 6. 確定性與非確定性

本檔的 `Fsm` 是確定性的（DFA）。Rabin–Scott 的 NFA
允許 $\delta : Q \times \Sigma \to 2^Q$ （多個可能轉移）與
$\varepsilon$ 轉移。**子集構造**（subset construction）證明
NFA 與 DFA 等價——但狀態數可能指數成長。
`actionMap` 用 `List.lookup` 實作，若同一鍵出現多次
`lookup` 取第一個，行為上仍是確定性的。

## 7. 與其他模組的關聯

```text
Fsm.lean（3 型：正規語言的辨識器）
   ↕ Chomsky 階層：正規 ⊂ CFL ⊂ CSL ⊂ 遞迴可列舉
Grammar.lean（生成觀點：2 型與 1 型的文法）
   → Turing.lean（0 型：圖靈機辨識遞迴可列舉語言）
```

- `Grammar.lean` 的 `anbn` 生成文法展示 2 型語言——
  它有生成文法但**沒有** DFA（泵引理）
- 正規語言的封閉性（聯集、串接、star）由標準的
  乘積自動機、Thompson 構造實現——本檔未實作，
  是自然的練習方向

## 8. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| DFA 接受語意（鏈式定義） | `runFrom` 的遞迴 |
| 接受性可判定 | `accept : Bool`（有限步必有答案） |
| 確定性 | `actionMap` 查找表的唯一性 |
| 隱式 trap state | `step` 回 `none` 即拒絕 |
| Myhill–Nerode 最小性 | 未實作（狀態最小化演算法） |
| 泵引理 | 未實作（不可能性的證明工具） |
| $a^n b^n \notin$ 正規 | 沒有對應的 DFA 範例——本身就是證據 |

## 9. 練習

1. 寫一個 DFA 辨識「含子字串 101」的語言（需要 4 個狀態）
2. 實作狀態最小化演算法（等價類合併）
3. 實作乘積構造：兩台 DFA 的交集機器（驗證 `even0` ∩ `an`）
4. 用泵引理的構造寫一個「找 pump 點」的程式
