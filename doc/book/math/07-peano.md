# 第七章：在 Lean 裡重建自然數——皮亞諾公理變成型別

> **執行本章完整程式**：`lake env lean doc/book/math/code/07-peano.lean`
> **notebook**：[notebook/07-peano.ipynb](notebook/07-peano.ipynb)

不用內建的 `Nat`，從零定義一個 `MyNat`，把皮亞諾公理逐條「變成型別」，
再用遞迴定義加法、乘法，證明基本算術律。這一章是
「科里–霍華對應」的完整實戰：**公理就是建構子，歸納就是遞歸子**。

## 1. 皮亞諾公理 → 歸納型別

```lean
inductive MyNat where
  | zero : MyNat                                -- 公理 1：0 是自然數
  | succ (n : MyNat) : MyNat                    -- 公理 2：後繼是自然數
```

五條皮亞諾公理的落點：

| 皮亞諾 | Lean |
|---|---|
| $0 \in \mathbb{N}$ | 建構子 `zero` |
| $n \in \mathbb{N} \Rightarrow \mathrm{succ}(n) \in \mathbb{N}$ | 建構子 `succ` |
| $0 \neq \mathrm{succ}(n)$ | 建構子不碰撞（`nomatch` 可證） |
| $\mathrm{succ}$ 單射 | 建構子參數可反解（`cases h`） |
| 歸納公理 | `MyNat.rec`（Lean 自動生成） |

後兩條「公理」其實是**免費的定理**：

```lean
theorem succInjective {a b : MyNat} (h : succ a = succ b) : a = b := by
  cases h
  rfl

theorem zeroNotSucc (n : MyNat) : zero ≠ succ n := by
  intro h
  exact nomatch h
```

顯示函數也遞迴定義（一元表示法）：

```lean
def MyNat.toString : MyNat → String
  | .zero => "0"
  | .succ m => s!"S({MyNat.toString m})"

#eval ToString.toString (succ (succ (succ zero)))   -- "S(S(S(0)))"，即 3
```

## 2. 加法：遞迴定義

$$a + 0 = a, \qquad a + \mathrm{succ}(b) = \mathrm{succ}(a + b)$$

```lean
def add : MyNat → MyNat → MyNat
  | a, .zero => a
  | a, .succ b => .succ (add a b)

instance : Add MyNat where add := add
```

乘法同理：

```lean
def mul : MyNat → MyNat → MyNat
  | _, .zero => .zero
  | a, .succ b => add (mul a b) a
```

## 3. 算術律——與第六章同構，但這次全是自己的定義

```lean
theorem addZero (a : MyNat) : add a .zero = a := rfl
theorem addSucc (a b : MyNat) : add a (.succ b) = .succ (add a b) := rfl

theorem zeroAdd (a : MyNat) : add .zero a = a := by
  induction a with
  | zero => rfl
  | succ k ih => rw [addSucc, ih]

theorem addComm (a b : MyNat) : add a b = add b a := by
  induction b with
  | zero => rw [addZero, zeroAdd]
  | succ k ih => rw [addSucc, succAdd, ih]
```

## 4. 證明與計算合而為一

$2 + 3 = 5$ 直接用定義算出來：

```lean
#eval ToString.toString (add (succ (succ zero)) (succ (succ (succ zero))))
-- "S(S(S(S(S(0)))))"

example : add (succ (succ zero)) (succ (succ (succ zero)))
    = succ (succ (succ (succ (succ zero)))) := rfl
```

**定理與程式共用同一條定義路徑**——`rfl` 既是證明也是執行。

## 5. 歸納型別 vs 公理系統

```mermaid
flowchart TD
    A["皮亞諾公理（數學傳統）"] -->|「0 是數」| B["建構子 zero"]
    A -->|「後繼封閉」| C["建構子 succ"]
    A -->|「無碰撞、單射」| D["歸納型別自動保證"]
    A -->|「歸納公理」| E["MyNat.rec（自動生成）"]
    B --> F["遞迴定義 add / mul"]
    C --> F
    E --> G["歸納證明 addComm …"]
    F --> G
```

## 練習

1. 定義 `pred : MyNat → MyNat`（前驅；0 的前驅是 0）並證明
   `pred (succ n) = n`
2. 定義 `MyNat.le`（模仿第八章）並證明自反性
3. 證明 `addZero` 的對稱形式 `zeroAdd`（本章已給），
   並解釋為什麼其中一個是 `rfl`、另一個要歸納

**下一章**：[08-orders-classical.md](08-orders-classical.md)——次序與古典邏輯。
