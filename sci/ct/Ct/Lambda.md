# Lambda.lean — λ 演算：以 Lean 為宿主語言

> 對應程式：[`Ct/Lambda.lean`](Ct/Lambda.lean)
> （仿照 `lambdaCalculus/lambdaCalculus.py` 的概念，但**不是**直譯器——
> 直接用 Lean 自己的 `fun` 語法寫 λ term，讓 Lean 的規約機制當引擎）

## 1. 理論背景：λ 演算與 Church–Turing

λ 演算由 Alonzo Church（1930s）提出，是「函數」的極簡數學：

$$e ::= x \mid \lambda x.\ e \mid e_1\ e_2$$

只有變數、抽象（建函數）、應用（呼叫）三種構造，
唯一的計算規則是 **β 規約**：

$$(\lambda x.\ e_1)\ e_2 \;\rightsquigarrow\; e_1[e_2/x]$$

Church 證明：λ 演算與圖靈機等價（Church–Turing 論題的另一支柱）。
這裡「等價」的內容與 [`MuEqTuring.md`](MuEqTuring.md) 相同——
兩個模型能計算同一類偏函數。

## 2. 本檔的方法：Lean 當宿主

**不是**寫一個 λ 演算直譯器，而是直接用 Lean 自己的
`fun x => ...` 寫 λ term——Lean 的核心（kernel）在檢查 `rfl` 時
自動做 β 規約（定義性相等，definitional equality）。
所以每個 λ 演算性質都能用 `rfl` 證明：

```lean
example : S x y z = x z (y z) := rfl
```

這行 `rfl` 的意思是：S 組合子的定義與其展開式**定義上相同**——
β 規約在型別檢查器裡已經發生。

## 3. 基本組合子

| 組合子 | 定義 | 意義 |
|---|---|---|
| $\mathsf{I} = \lambda x.\ x$ | 恆等 | 什麼都不做 |
| $\mathsf{K} = \lambda x.\lambda y.\ x$ | 常數製造 | 丟掉第二個參數 |
| $\mathsf{S} = \lambda x.\lambda y.\lambda z.\ x\,z\,(y\,z)$ | 分配應用 | 與 K、I 完備 |
| $\mathsf{B} = \lambda x.\lambda y.\lambda z.\ x\,(y\,z)$ | 函數複合 | `∘` |
| $\mathsf{C} = \lambda x.\lambda y.\lambda z.\ x\,z\,y$ | 翻轉參數 | — |

$\mathsf{S}$ 與 $\mathsf{K}$ 兩個就**完備**：所有 λ 項都能由它們組合出來
（$\mathsf{I} = \mathsf{S}\,\mathsf{K}\,\mathsf{K}$）——一小組函數組合子
就能表達一切可計算性。

## 4. Church Boolean：真假 = 選擇

$$\mathsf{true} = \lambda t.\lambda f.\ t \qquad \mathsf{false} = \lambda t.\lambda f.\ f$$

「真假」編碼成「從兩個候選中挑哪一個」。邏輯運算全是函數組合：

```lean
def cnot (p : CB (CB α)) : CB α := p cfalse ctrue
def cand (p : CB (CB α)) (q : CB α) : CB α := p q cfalse
def cor  (p : CB (CB α)) (q : CB α) : CB α := p ctrue q
```

`cand p q = p q false`：若 p 為真（選第一參數）就回傳 q，否則回傳 false——
**短路的語意**自然湧現，沒有任何條件判斷的語法。

## 5. Church Numerals：數字 = 迭代次數

$$\bar{n} = \lambda f.\lambda x.\ f^n(x)$$

數字 $n$ 編碼成「把 $f$ 套用 $n$ 次」的高階函數。算術全部由迭代組合：

| 運算 | 定義 | 直覺 |
|---|---|---|
| $\mathrm{succ}(\bar n)$ | $\lambda f.\lambda x.\ f\,(\bar n f x)$ | 再套一次 f |
| $\bar m + \bar n$ | $\lambda f.\lambda x.\ \bar m f\,(\bar n f x)$ | 先加 n 再加 m |
| $\bar m \times \bar n$ | $\lambda f.\ \bar m\,(\bar n f)$ | 把「m 次」迭代 n 遍 |
| $\bar m^{\bar n}$ | $\bar n\,(\mathsf{mul}\ \bar m)\,\bar 1$ | 把「乘 m」迭代 n 遍 |

`#eval c3 (· + 1) 0` 把 Church 數字「執行」成真正的整數——
**編碼（λ 項）與觀察（Int）分離**，是 Church encoding 的核心手法。

## 6. Church Pair：資料也是函數

$$\mathrm{pair}\ a\ b = \lambda f.\ f\ a\ b \qquad \mathrm{fst}\ p = p\ (\lambda a.\lambda b.\ a)$$

配對、投影、甚至**資料結構本身**都是函數。
`fst (pair a b) = a` 用 `rfl` 證明——編碼的正確性在型別層級直接成立，
因為 Church 編碼就是「把資料定義成它的消除規則」。

## 7. 前驅與指數：經典難點

- **前驅** $\mathrm{pred}(\bar n)$：Church 數字只能「往前加」，
  「往回減」需要 pair 迭代技巧：
  $(\mathrm{prev}, \mathrm{curr}) \to (\mathrm{curr}, \mathrm{succ}\ \mathrm{curr})$
  從 $(0, 0)$ 迭代 n 次後取 `prev`——用「帶著前一步」的方式克服
  數字無法回頭的本性。
- **指數** $\bar m^{\bar n} = \bar n\,(\mathsf{mul}\ \bar m)\,\bar 1$：
  把 $n$ 當成「重複套用 mul m」。

兩者都需要**多型**——數字要「套到另一個型別上」，
展示有型 λ 演算（predicative type system）的細節：
型別系統的限制會精確反映在哪些編碼能寫。

## 8. Y 組合子與遞迴：有型 vs 無型的分水嶺

無型 λ 演算用 **Y 組合子**製造遞迴：

$$Y = \lambda f.\,(\lambda x.\ f\ (x\ x))\,(\lambda x.\ f\ (x\ x))$$

`x x`（自我套用）是遞迴的來源，但在**有型**系統中會造成型別循環
（$x$ 的型別需要 $x$ 自己的型別），無法寫出。

Lean 的對應物：

```lean
partial def fact (n : Nat) : Nat :=
  if n == 0 then 1 else n * fact (n - 1)
```

`partial` 明確標記「可能不停機的一般遞迴」。這就是
**有型 λ 演算**與**無型 λ 演算**最大的差別：

| 系統 | 遞迴來源 | 停機性 |
|---|---|---|
| 無型 λ 演算 + Y | 自我套用 | 不保證（= 圖靈完備） |
| 有型 λ 演算（本檔） | 不存在 | 強正規化（必停機） |
| Lean | `partial` / 燃料 | 顯式標記非終止 |

**強正規化**（strong normalization：所有項都停機）解釋了
為什麼 Lean 的 `Prop` 證明不產生計算——證明項必然停機，
只有標記 `partial` 的部分才有圖靈完備的行為。

## 9. 與其他模組的關聯

```mermaid
flowchart TD
    L["Lambda.lean<br/>有型 λ（Lean 宿主）"] <-->|"自製語法樹 + 型別判斷<br/>+ subject reduction"| C["CurryHoward.lean<br/>證明項 = λ 項"]
    L <-->|"兩種函數式編碼"| M["Mu.lean<br/>μ-遞迴函數"]
    L -->|"計算等價"| T["Turing.lean<br/>圖靈機"]
    M --- T
```

- **與 `CurryHoward.lean`**：本檔把 Lean 當宿主（λ 項就是 Lean 項）；
  CurryHoward 用**自製的** de Bruijn λ 項 `Tm` 與型別判斷 `HasType`
  重做同樣的事，並證明 subject reduction（化簡保持型別）——
  兩檔合讀就是「λ 演算 = 邏輯」的實作與證明
- **與 `Mu.lean`**：λ 演算與 μ-遞迴是兩種「函數 = 計算」的編碼——
  Church–Turing 論題說它們等價；本檔的 Church 數字算術
  與 `Ct.Mu` 的 `addCode`/`mulCode` 是同一批函數的兩種寫法

## 10. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| β 規約 | `rfl`（定義性相等） |
| Church Boolean 的邏輯封閉性 | `cnot`/`cand`/`cor` 的定義 |
| Church Numerals 的算術封閉性 | `succ`/`add`/`mul`/`pow` |
| 編碼正確性 | `fst (pair a b) = a := rfl` |
| 有型系統的強正規化 | `partial` 顯式標記 |
| SK 完備性 | 未實作（`I = S K K` 的驗證） |

## 練習

1. 證明 $\mathsf{I} = \mathsf{S}\,\mathsf{K}\,\mathsf{K}$（用 `rfl` 或 `simp`）
2. 用 Church numerals 寫減法（提示：需要 pred）
3. 寫 Church list（cons = λh.λt.λc.λn. c h (t c n)）並實作 length
4. 用 `#print axioms` 檢查本檔所有定義的公理依賴（應全為空）
