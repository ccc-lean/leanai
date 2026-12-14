# 第九章：抽象結構——群論當作「帶證明的程式介面」

> **執行本章完整程式**：`lake env lean doc/book/math/code/09-groups.lean`
> **notebook**：[notebook/09-groups.ipynb](notebook/09-groups.ipynb)

structure 就是「介面 + 公理」：定義一個 monoid / group，
之後任何實例都自動享有已證明的定理。這是代數的抽象化威力——
**公理不是註解，是必須交出的證明項**。

## 1. 幺半群：結合律 + 單位元

```lean
structure MyMonoid (α : Type) where
  op : α → α → α
  e : α
  opAssoc : ∀ a b c, op (op a b) c = op a (op b c)
  idLeft : ∀ a, op e a = a
  idRight : ∀ a, op a e = a
```

注意 `opAssoc`/`idLeft`/`idRight` 的型別都是 $\forall$ ——
相依函數（第三章）。造一個 monoid 必須附上這些證明。

## 2. 群：加上反元素

```lean
structure MyGroup (α : Type) extends MyMonoid α where
  inv : α → α
  invLeft : ∀ a, op (inv a) a = e
```

## 3. 第一批定理：純等式鏈（calc）

先證 $\mathrm{inv}(\mathrm{inv}(a)) = a$ ——沒有交換律，全靠結合律與公理：

```lean
theorem groupInvInv {α : Type} (G : MyGroup α) (a : α) : G.inv (G.inv a) = a := by
  calc G.inv (G.inv a)
      = G.op (G.inv (G.inv a)) G.e := (G.idRight _).symm
    _ = G.op (G.inv (G.inv a)) (G.op (G.inv a) a) := by rw [G.invLeft a]
    _ = G.op (G.op (G.inv (G.inv a)) (G.inv a)) a := (G.opAssoc _ _ _).symm
    _ = G.op G.e a := by rw [G.invLeft (G.inv a)]
    _ = a := G.idLeft a
```

然後右反元素：

```lean
theorem groupInvRight {α : Type} (G : MyGroup α) (a : α) : G.op a (G.inv a) = G.e := by
  calc G.op a (G.inv a)
      = G.op (G.inv (G.inv a)) (G.inv a) := by rw [groupInvInv]
    _ = G.e := G.invLeft (G.inv a)
```

## 4. 左消去律： $c \cdot a = c \cdot b \to a = b$

```lean
theorem groupLeftCancel {α : Type} (G : MyGroup α) (c a b : α)
    (h : G.op c a = G.op c b) : a = b := by
  calc a = G.op G.e a := (G.idLeft a).symm
    _ = G.op (G.op (G.inv c) c) a := by rw [G.invLeft c]
    _ = G.op (G.inv c) (G.op c a) := G.opAssoc (G.inv c) c a
    _ = G.op (G.inv c) (G.op c b) := by rw [h]
    _ = G.op (G.op (G.inv c) c) b := (G.opAssoc (G.inv c) c b).symm
    _ = G.op G.e b := by rw [G.invLeft c]
    _ = b := G.idLeft b
```

證明結構：**兩側左乘 $c^{-1}$ ，用結合律移括號，用單位元收尾**——
與紙筆代數完全相同的思路。

## 5. 實例： $(\mathbb{Z}, +, 0)$ 是群

```lean
def myIntAddGroup : MyGroup Int where
  op := (· + ·)
  e := 0
  opAssoc := by intro a b c; omega
  idLeft := by intro a; omega
  idRight := by intro a; omega
  inv := fun a => -a
  invLeft := by intro a; omega
```

定理立刻用在整數上：

```lean
example (a b : Int) (h : myIntAddGroup.op a 3 = myIntAddGroup.op b 3) : a = b :=
  groupLeftCancel myIntAddGroup 3 a b h
```

之後寫的 $(\mathbb{Z}/n, +)$ 、置換群、矩陣群……只要交出公理證明，
**所有群定理立即適用**。

## 6. 冪與指數律

```lean
def powG {α : Type} (G : MyGroup α) (a : α) : Nat → α
  | 0 => G.e
  | k + 1 => G.op (powG G a k) a

theorem powGAdd {α : Type} (G : MyGroup α) (a : α) (m n : Nat) :
    powG G a (m + n) = G.op (powG G a m) (powG G a n) := by
  induction n with
  | zero => rw [Nat.add_zero, powG, G.idRight]
  | succ k ih =>
    rw [Nat.add_succ, powG, powG, ih]
    exact G.opAssoc _ _ _
```

$a^{m+n} = a^m \cdot a^n$ ——對指標 $n$ 歸納，結合律對齊括號即收尾。

## 7. 介面繼承圖

```mermaid
classDiagram
    class MyMonoid {
        +op : α → α → α
        +e : α
        +opAssoc : 結合律
        +idLeft / idRight : 單位元
    }
    class MyGroup {
        +inv : α → α
        +invLeft : inv a ⋅ a = e
    }
    class MyGroupInt {
        實例：ℤ, +, 0, −
    }
    MyMonoid <|-- MyGroup : extends
    MyGroup <|-- MyGroupInt : 實例
    MyGroup ..> 定理 : "groupLeftCancel 等自動適用"
```

## 練習

1. 證明 `groupInvUnique`： $a \cdot b = e \to b = a^{-1}$
2. 證明 `powGComm`（同底數冪可交換）： $a^m \cdot a^n = a^n \cdot a^m$
   （提示：對 n 歸納，用 `powGAdd` 與 `Nat.succ` 的重排）
3. 實例：二元群 $(\mathbb{Z}/2, +)$ ——只有兩個元素 `zero`/`one`

**下一章**：[10-mathlib.md](10-mathlib.md)——走向 Mathlib（終章）。
