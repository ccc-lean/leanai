# 第三章：量詞——相依型別就是邏輯

> **執行本章完整程式**：`lake env lean doc/book/math/code/03-quantifiers.lean`
> **notebook**：[notebook/03-quantifiers.ipynb](notebook/03-quantifiers.ipynb)

$\forall$ 與 $\exists$ 在 Lean 裡分別是**相依函數型別**（Pi type）與
**相依對**（Sigma type）——而你在《語言入門》寫過的泛型函數，
本來就是全稱量詞的證明。

## 1. 全稱量詞 $\forall$ ：相依函數

$\forall x\!:\!\mathbb{N},\ x + 0 = x$ 的型別寫成 `(x : Nat) → x + 0 = x`：
「對每個 x，都要能生出證明」——這正是函數的形狀。

```lean
example : ∀ n : Nat, n + 0 = n := fun n => rfl

/-- 泛型恆等函數：證明了 $\forall \alpha,\ \forall x:\alpha,\ x = x$ -/
def myId {α : Type} (x : α) : α := x

/-- 極座標寫法：顯式寫出 ∀（相依函數型別） -/
def constFun : ∀ (α : Type), α → α := fun _ x => x
```

**泛型就是量詞**：`myId` 的型別參數 `α` 是隱式的全稱量詞。

## 2. 存在量詞 $\exists$ ：見證 + 性質

$\exists x, P(x)$ 的證明 = 給一個具體的 x（見證）和一份 $P(x)$ 的證明。
Lean 內建 `Exists`；自製一份看清結構：

```lean
inductive MyExists {α : Type} (p : α → Prop) : Prop where
  | intro (w : α) (h : p w) : MyExists p
```

消除規則有一個深刻的限制——**不能把見證拿出來直接用**，
只能在分情況討論中「借用」：

```lean
def MyExists.elim {α : Type} {p : α → Prop} {C : Prop}
    (h : MyExists p) (next : ∀ (w : α), p w → C) : C :=
  match h with
  | .intro w hw => next w hw
```

這是直覺主義邏輯的紀律：`∃` 的見證可能無法計算，
邏輯只保證「存在」，不保證「可提取」。

## 3. 例：偶數

$\text{Even}(n) \equiv \exists k,\ n = 2k$

```lean
def Even (n : Nat) : Prop := ∃ k, n = 2 * k

def fourIsEven : Even 4 := ⟨2, rfl⟩

theorem evenAdd {m n : Nat} (hm : Even m) (hn : Even n) : Even (m + n) := by
  obtain ⟨km, hm'⟩ := hm      -- 解構：取出見證 km 與證據 hm'
  obtain ⟨kn, hn'⟩ := hn
  exact ⟨km + kn, by rw [hm', hn']; omega⟩
```

`obtain` 是「使用存在命題」的戰術：把見證與證據拆進假設。

## 4. 量詞的交換方向

兩個敘述看起來很像，強度天差地遠：

| 敘述 | 意思 | 強度 |
|---|---|---|
| $\forall n, \exists m,\ m = n+1$ | 每個 n 都「有」後繼 | 弱：見證可逐個給 |
| $\exists f, \forall n,\ f(n) = n+1$ | 有個**統一函數**給出所有見證 | 強：要一次給出選擇函數 |

```lean
theorem forallExists : ∀ (n : Nat), ∃ (m : Nat), m = n + 1 :=
  fun n => ⟨n + 1, rfl⟩

def witnessFn : Nat → Nat := fun n => n + 1

theorem existsForallStronger : (∃ f : Nat → Nat, ∀ n, f n = n + 1) →
    ∀ n, ∃ m, m = n + 1 := by
  intro ⟨f, hf⟩ n
  exact ⟨f n, hf n⟩
```

第二個蘊含第一個（取出 f 逐點使用），反之不然——
**量詞順序 = 型別中相依的位置**，這是相依型別的核心語意。

## 5. 內建 Exists

```lean
#check @Exists
#check @Exists.intro
#check @Exists.elim

example : ∃ n : Nat, n ^ 2 = 4 := ⟨2, rfl⟩
```

## 練習

1. 證明 `threeIsEven : Even 6`（用 ⟨3, rfl⟩）
2. 證明 `evenMul : Even m → Even (2 * m)`（提示：`⟨m, by omega⟩`）
3. 證明 `∃ f : Nat → Nat, ∀ n, f (f n) = n`（提示：`f n = n`）

**下一章**：[04-equality.md](04-equality.md)——相等型別與替換原理。
