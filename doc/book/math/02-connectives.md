# 第二章：邏輯連接詞——自己動手定義一遍

> **執行本章完整程式**：`lake env lean doc/book/math/code/02-connectives.lean`
> **notebook**：[notebook/02-connectives.ipynb](notebook/02-connectives.ipynb)

Lean 的 `And`、`Or`、`True`、`False` 都是普通的歸納型別。
這一章自己定義一份（前綴 `My`），看清「邏輯規則 = 建構子與消除器」——
這就是科里–霍華對應的實戰版。

## 1. 合取 $\land$ ：證明是一對

一條 **intro 規則**（建構子）：要證 $A \land B$ ，同時給 $A$ 與 $B$ 的證明。
兩條 **elim 規則**：有了合取，就能取出任一邊。

```lean
inductive MyAnd (A B : Prop) : Prop where
  | intro (left : A) (right : B) : MyAnd A B

def MyAnd.left {A B : Prop} (h : MyAnd A B) : A :=
  match h with | .intro l _ => l
```

## 2. 選言 $\lor$ ：兩條 intro、一條 elim

```lean
inductive MyOr (A B : Prop) : Prop where
  | inl (h : A) : MyOr A B
  | inr (h : B) : MyOr A B

def MyOr.elim {A B C : Prop} (h : MyOr A B) (hA : A → C) (hB : B → C) : C :=
  match h with
  | .inl hl => hA hl
  | .inr hr => hB hr
```

`elim` 就是**分情況討論**：要從 $A \lor B$ 得到 $C$ ，
得在「 $A$ 成立」與「 $B$ 成立」兩種情況下都能給出 $C$ 。

## 3. 恆真 $\top$ 與矛盾 $\bot$

```lean
inductive MyTrue : Prop where
  | intro : MyTrue

inductive MyFalse : Prop where
  -- 沒有建構子：這個型別沒有值 = 命題為假

def MyFalse.elim {C : Prop} (h : MyFalse) : C :=
  nomatch h   -- 沒有建構子可分：任何命題都成立（爆炸原理）
```

$\bot$ 的消除就是爆炸原理（ex falso quodlibet）：矛盾推出一切。

## 4. 否定與定理

$\neg A$ 定義為 $A \to \bot$ 。有了這些，定理就是普通函數：

```lean
theorem myAndComm {A B : Prop} (h : MyAnd A B) : MyAnd B A :=
  .intro h.right h.left

theorem myOrComm {A B : Prop} (h : MyOr A B) : MyOr B A :=
  h.elim .inr .inl

/-- 分配律：$A \land (B \lor C) \to (A \land B) \lor (A \land C)$ -/
theorem myDistrib {A B C : Prop} (h : MyAnd A (MyOr B C)) :
    MyOr (MyAnd A B) (MyAnd A C) :=
  match h.right with
  | .inl hb => .inl (.intro h.left hb)
  | .inr hc => .inr (.intro h.left hc)
```

## 5. 證明項長什麼樣？

分配律的證明項展開來是一棵**決策樹**——輸入 $A \land (B \lor C)$ 的證明，
依 $\lor$ 的左右分成兩路，各自組出 $\lor$ 的一邊：

```mermaid
flowchart TD
    A["輸入：h : A ∧ (B ∨ C)"] --> B["取出 h.right : B ∨ C"]
    B -->|inl hb| C["inl ⟨h.left, hb⟩<br/>: (A ∧ B) ∨ (A ∧ C)"]
    B -->|inr hc| D["inr ⟨h.left, hc⟩<br/>: (A ∧ B) ∨ (A ∧ C)"]
```

## 6. 與 Lean 內建定義對照

```lean
#check @And          -- structure：⟨left, right⟩
#check @Or           -- inductive：inl / inr
#check @Iff          -- ⟨mp, mpr⟩：雙向蘊含
#check @False.elim
```

結構一模一樣——內建的 `And`/`Or` 不是魔法，就是歸納型別。

## 7. 規則總表

| 邏輯 | 建構子（intro） | 消除（elim） |
|---|---|---|
| $A \land B$ | 同時給兩個證明 | 投影 `.1` / `.2` |
| $A \lor B$ | 給左證明或右證明 | 分情況討論 |
| $\top$ | `True.intro` | 無（沒有資訊） |
| $\bot$ | 無 | 爆炸原理 |
| $\neg A$ | 把 $A$ 推向矛盾 | 套用後得矛盾 |

## 練習

1. 證明 `myAndSelf : A → MyAnd A A`
2. 證明分配律的另一邊： $A \lor (B \land C) \to (A \lor B) \land (A \lor C)$
3. 證明 `MyNot (MyTrue) → MyFalse`（提示：就是套用）

**下一章**：[03-quantifiers.md](03-quantifiers.md)——量詞與相依型別。
