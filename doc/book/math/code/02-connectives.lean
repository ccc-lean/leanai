/-
  第二章：邏輯連接詞——自己動手定義一遍

  執行：lake env lean doc/book/math/code/02-connectives.lean

  Lean 的 `And`、`Or`、`True`、`False` 都是普通的 inductive 型別。
  這一章自己定義一份（前綴 My），看清「邏輯規則 = 建構子與消除器」。
-/
set_option linter.defProp false

/-! ## 1. 合取 $\land$：證明是一對

一條「intro 規則」：要證 $A \land B$，同時給 $A$ 與 $B$ 的證明。
兩條「elim 規則」：有了合取，就能取出任一邊。 -/

inductive MyAnd (A B : Prop) : Prop where
  | intro (left : A) (right : B) : MyAnd A B

def MyAnd.left {A B : Prop} (h : MyAnd A B) : A :=
  match h with | .intro l _ => l

def MyAnd.right {A B : Prop} (h : MyAnd A B) : B :=
  match h with | .intro _ r => r

/-! ## 2. 選言 $\lor$：兩條 intro、一條 elim（分情況討論）

`match` 就是分情況討論（case analysis / 排中律式的消去）。 -/

inductive MyOr (A B : Prop) : Prop where
  | inl (h : A) : MyOr A B
  | inr (h : B) : MyOr A B

def MyOr.elim {A B C : Prop} (h : MyOr A B) (hA : A → C) (hB : B → C) : C :=
  match h with
  | .inl hl => hA hl
  | .inr hr => hB hr

/-! ## 3. 恆真 $\top$ 與矛盾 $\bot$ -/

inductive MyTrue : Prop where
  | intro : MyTrue

inductive MyFalse : Prop where
  -- 沒有建構子：這個型別沒有值 = 命題為假

def MyFalse.elim {C : Prop} (h : MyFalse) : C :=
  nomatch h  -- 沒有建構子可分：任何命題都成立（爆炸原理）

/-! ## 4. 否定 $\neg A$ := $A \to \bot$ -/

def MyNot (A : Prop) : Prop := A → MyFalse

/-! ## 5. 用新定義證定理

交換律、結合式的分配律——全是普通函數： -/

theorem myAndComm {A B : Prop} (h : MyAnd A B) : MyAnd B A :=
  .intro h.right h.left

theorem myOrComm {A B : Prop} (h : MyOr A B) : MyOr B A :=
  h.elim .inr .inl

theorem myAndSelf {A : Prop} (h : A) : MyAnd A A := .intro h h

/-- 分配律：$A \land (B \lor C) \to (A \land B) \lor (A \land C)$ -/
theorem myDistrib {A B C : Prop} (h : MyAnd A (MyOr B C)) :
    MyOr (MyAnd A B) (MyAnd A C) :=
  match h.right with
  | .inl hb => .inl (.intro h.left hb)
  | .inr hc => .inr (.intro h.left hc)

/-- 與 Lean 內建的 `And`/`Or` 互相对应：證明它們等價 -/
theorem myAndIff {A B : Prop} : MyAnd A B ↔ A ∧ B :=
  ⟨fun h => ⟨h.left, h.right⟩, fun h => .intro h.1 h.2⟩

/-! ## 6. 對照：內建型別的長相

`#check` 看看 Lean 自己的定義——結構一模一樣： -/

#check @And          -- structure：⟨left, right⟩
#check @And.intro
#check @Or           -- inductive：inl / inr
#check @Iff          -- ⟨mp, mpr⟩：雙向蘊含
#check @False.elim

/-! 小結：

| 邏輯 | 建構子（intro） | 消除（elim） |
|---|---|---|
| $A \land B$ | 同時給兩個證明 | 投影 `.1` / `.2` |
| $A \lor B$ | 給左證明或右證明 | 分情況討論 |
| $\top$ | `True.intro` | 無（沒有資訊） |
| $\bot$ | 無 | 爆炸原理 |
| $\neg A$ | 把 $A$ 推向矛盾 | 套用後得矛盾 |
-/
