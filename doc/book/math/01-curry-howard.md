# 第一章：科里–霍華對應——命題即型別、證明即程式

> **執行本章完整程式**：`lake env lean doc/book/math/code/01-curry-howard.lean`
> **notebook**：[notebook/01-curry-howard.ipynb](notebook/01-curry-howard.ipynb)

1930 年代有兩條平行發展的線：數學家 Heyting 與 Brouwer 發展**直覺主義邏輯**，
電腦科學家 Church 與 Curry 發展**λ 演算**。1960 年代 Curry 與 Howard
發現：這兩套系統**是同一套東西**。這就是科里–霍華對應——
本書整本的理論基礎。

## 1. 命題就是型別

在 Lean 裡，命題的型別是 `Prop`：

```lean
#check (True : Prop)          -- 恆真命題是一個型別
#check (1 = 1 : Prop)         -- 等式命題也是型別
#check (1 + 1 = 3 : Prop)     -- 假命題也是型別：只是沒有值（沒有證明）
```

關鍵觀念：**一個命題「為真」，意思就是它有值**——而那個值就是證明。
假命題是「空型別」：沒有值，所以沒有證明。

## 2. 證明就是程式

```lean
def pTrue : True := True.intro        -- True 的建構子
def pRefl : 1 + 1 = 2 := rfl          -- rfl =「兩邊定義上相同」
def pAnd : 1 = 1 ∧ 2 = 2 := ⟨rfl, rfl⟩  -- 匿名建構子 ⟨⟩ 給出合取的證明
def pOr : 2 = 2 ∨ 1 = 3 := Or.inl rfl -- Or.inl 選左邊
```

`pRefl : 1 + 1 = 2` 是一個型別為命題的常數——那就是 $1+1=2$ 的證明。
`#check @pRefl` 可以看到它的型別就是這個命題。

## 3. 蘊含就是函數

$P \to Q$ 同時是「蘊含」與「函數型別」——兩者根本是同一件事。

```lean
def modusPonens {P Q : Prop} (hImp : P → Q) (hP : P) : Q := hImp hP
```

modus ponens（肯定前件）就是**函數應用**。合取的證明可以拆開使用：

```lean
def andElim1 {P Q : Prop} (h : P ∧ Q) : P := h.1
def andElim2 {P Q : Prop} (h : P ∧ Q) : Q := h.2
```

## 4. 科里化： $(A \land B) \to C \cong A \to (B \to C)$

「給一個合取的證明」與「給兩個證明」是同一件事——
這正是函數式編程裡的 currying：

```lean
def curry {A B C : Prop} (h : A ∧ B → C) : A → B → C :=
  fun ha hb => h ⟨ha, hb⟩

def uncurry {A B C : Prop} (h : A → B → C) : A ∧ B → C :=
  fun hab => h hab.1 hab.2
```

## 5. 否定： $P \to \bot$

「 $P$ 為假」定義成「 $P$ 蘊含矛盾」：

```lean
def MyNot (P : Prop) : Prop := P → False

def exFalso {Q : Prop} (h : False) : Q := h.elim   -- 爆炸原理
def notEqExample : ¬(1 = 2) := by omega
```

`False` 是沒有建構子的型別：有 `False` 的證明就能推導任何命題。

## 6. 對應總表

```mermaid
flowchart LR
    subgraph 邏輯
        P1["命題 $P$"]
        P2["證明"]
        P3["$P \\to Q$"]
        P4["$P \\land Q$"]
        P5["$P \\lor Q$"]
        P6["$\\neg P$"]
    end
    subgraph 程式
        C1["型別 `P : Prop`"]
        C2["型別為 P 的項"]
        C3["函數型別"]
        C4["配對 (prod)"]
        C5["和型別 (sum)"]
        C6["P → False"]
    end
    P1 --- C1
    P2 --- C2
    P3 --- C3
    P4 --- C4
    P5 --- C5
    P6 --- C6
```

## 練習

1. 寫出 $\land$ 的交換律：`andComm : P ∧ Q → Q ∧ P`（一個函數）
2. 寫出 `modusTollens : (P → Q) → ¬Q → ¬P`（提示：`fun hImp hNQ hP => hNQ (hImp hP)`）
3. 用 `#check @modusPonens` 觀察證明的型別

**下一章**：[02-connectives.md](02-connectives.md)——把邏輯連接詞自己定義一遍。
