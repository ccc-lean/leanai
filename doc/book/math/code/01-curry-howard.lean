/-
  第一章：科里–霍華對應——命題即型別、證明即程式

  執行：lake env lean doc/book/math/code/01-curry-howard.lean
-/
set_option linter.defProp false

/-! ## 1. 命題就是型別

在 Lean 裡，命題的型別是 `Prop`。一個命題「為真」，
意思就是它**有值**——而那個值就是證明。 -/

#check (True : Prop)          -- 恆真命題是一個型別
#check (1 = 1 : Prop)         -- 等式命題也是型別
#check (1 + 1 = 3 : Prop)     -- 假命題也是型別：只是沒有值（沒有證明）

/-! ## 2. 證明就是程式

`def p : P := ...` 定義一個型別為命題 P 的項——那就是證明。 -/

def pTrue : True := True.intro        -- True 的建構子
def pRefl : 1 + 1 = 2 := rfl          -- rfl =「兩邊定義上相同」
def pAnd : 1 = 1 ∧ 2 = 2 := ⟨rfl, rfl⟩  -- 匿名建構子 ⟨⟩ 給出合取的證明
def pOr : 2 = 2 ∨ 1 = 3 := Or.inl rfl -- Or.inl 選左邊

/-! ## 3. 蘊含就是函數

`P → Q` 同時是「蘊含」與「函數型別」——兩者根本是同一件事。
代入函數就是 modus ponens（肯定前件）。 -/

def modusPonens {P Q : Prop} (hImp : P → Q) (hP : P) : Q := hImp hP

/-- 合取的證明可以拆開使用：`h.1` 與 `h.2` -/
def andElim1 {P Q : Prop} (h : P ∧ Q) : P := h.1
def andElim2 {P Q : Prop} (h : P ∧ Q) : Q := h.2

/-! ## 4. 科里化：$(A \land B) \to C$ 與 $A \to (B \to C)$ 同構

「給一個合取的證明」與「給兩個證明」是同一件事——
這正是函數式編程裡的 currying。 -/

def curry {A B C : Prop} (h : A ∧ B → C) : A → B → C :=
  fun ha hb => h ⟨ha, hb⟩

def uncurry {A B C : Prop} (h : A → B → C) : A ∧ B → C :=
  fun hab => h hab.1 hab.2

/-! ## 5. 否定：$P \to \text{False}$

「P 為假」定義成「P 蘊含矛盾」。`False` 是沒有建構子的型別：
有 `False` 的證明就能推導任何命題（爆炸原理，ex falso）。 -/

def MyNot (P : Prop) : Prop := P → False

def exFalso {Q : Prop} (h : False) : Q := h.elim

/-- 1 = 2 之類的假等式：交給 `omega`（線性算術自動證明器） -/
def notEqExample : ¬(1 = 2) := by omega

/-! ## 6. 實際跑跑看

下面的 `#check` 顯示：這些「定理」就是普通的常數，型別是命題。 -/

#check @modusPonens
#check @curry
#check pRefl

/-! 小結：

| 邏輯 | 程式 |
|---|---|
| 命題 $P$ | 型別 `P : Prop` |
| 證明 | 型別為 `P` 的項 |
| $P \to Q$ | 函數型別 |
| modus ponens | 函數應用 |
| $P \land Q$ | `And P Q`（有一對證明） |
| $P \lor Q$ | `Or P Q`（有左或右的證明） |
| $\neg P$ | `P → False` |
| $\bot$（False） | 沒有建構子的型別 |
-/
