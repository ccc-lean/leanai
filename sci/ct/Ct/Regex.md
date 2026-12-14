# Regex.lean — 正規表達式與 Brzozowski 導數

> 對應程式：[`Ct/Regex.lean`](Ct/Regex.lean)

## 1. 理論背景

Kleene（1956）證明正規表達式與有限自動機描述**同一類語言**
（正規語言，見 [`Fsm.md`](Fsm.md)／[`Automata.md`](Automata.md)）。
正規表達式的語意：

$L(\emptyset) = \emptyset \quad L(\varepsilon) = \{\varepsilon\} \quad L(a) = \{a\}$
$L(r \mid s) = L(r) \cup L(s) \quad L(r\,s) = L(r) \cdot L(s) \quad L(r^*) = L(r)^*$

## 2. Brzozowski 導數（1964）

匹配的聰明做法不是「編譯成 DFA 再跑」，而是對**正規表達式本身**做微分：

$\partial_a(r) = \{\, w : aw \in L(r) \,\}$

「吃掉一個字母 a 之後剩下的語言」。規則：

| r | $\partial_a(r)$ |
|---|---|
| $\emptyset$ / $\varepsilon$ | $\emptyset$ |
| 字母 b | $\varepsilon$ （若 $a = b$ ）否則 $\emptyset$ |
| $r \mid s$ | $\partial_a r \mid \partial_a s$ |
| $r\,s$ | $(\partial_a r)\,s \;\mid\; \partial_a s$ 若 $r$ 可匹配空字串 |
| $r^*$ | $(\partial_a r)\,r^*$ |

關鍵是串接的 case：若 $r$ 可匹配空字串（**nullable**），
$as \in L(rs)$ 有兩種可能（ $a \in L(r)$ 開頭，或 $r$ 吃掉空字串、 $a \in L(s)$ 開頭）。

**匹配演算法**：對字串逐字母取導數，最後檢查 nullable——

```lean
def matchRe : List α → Bool
  | [] => nullable r
  | a :: w => matchRe (deriv a r) w
```

正規表達式**本身就是狀態機**：每個導數是一個「狀態」，
nullable 標記接受狀態。不需要另外編譯成 NFA/DFA。

## 3. 與 NFA/子集構造的關係

Brzozowski 導數的狀態空間 = 正規表達式在導數下的閉包——
它**就是**子集構造的語意版本（每個導數對應子集構造中的一個狀態集合）。
[`Automata.md`](Automata.md) 的測試驗證了這一點：

```lean
-- 包含 "01" 的字串：NFA 子集構造與正規表達式 (0|1)*01(0|1)* 逐點一致
#guard (upTo 6).all (fun w => reContains01.matchRe w == contains01.toDFA.accepts w)
```

Kleene 定理（正規表達式 = 正規語言）在這個層次的
可執行驗證：窮舉長度 ≤ 6 的所有二進制字串。

## 4. 導數方法的優點與限制

| 優點 | 限制 |
|---|---|
| 無需中間自動機表示 | 導數可能不自動化簡（狀態爆炸） |
| 正規表達式可直接執行 | 需要正規化（如 ACIDIC 演算法）才能保證有限狀態數 |
| 純函數式，易證明 |  |

`deriv` 的規則已內建了部分化簡
（`cat` 的 nullable 分支、`alt` 保持結構），
但 `star` 的展開會持續成長——
實務上常搭配聰明建構子（smart constructors）做恆等化簡。

## 5. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| 正規語言的語意 | `Re` 歸納型別 |
| nullable（可匹配空字串） | `nullable` |
| Brzozowski 導數 | `deriv` |
| 匹配 = 導數迭代 + nullable | `matchRe` |
| Kleene 定理（與 DFA 等價） | `Ct2Demo` 的窮舉比對（`Tests.lean` 概念） |

## 6. 練習

1. 實作聰明建構子：`alt empty r = r`、`cat empty r = empty` 等
2. 用導數實作子字串搜尋（對照 `Ct2Demo` 的 contains01）
3. 證明 `deriv` 的語意引理： $w \in L(\partial_a r) \iff aw \in L(r)$
   （在 `Lang` 函數層級，模仿 `Automata.lean` 的 `runSet_spec`）
