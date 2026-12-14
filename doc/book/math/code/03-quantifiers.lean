/-
  第三章：量詞——相依型別就是邏輯

  執行：lake env lean doc/book/math/code/03-quantifiers.lean

  $\forall x, P(x)$ 是「相依函數型別」：參數的型別影響回傳型別。
  $\exists x, P(x)$ 是「相依對」：一個值配上它的性質證明。
  泛型函數（如 `id : α → α`）本來就是全稱量詞的證明！
-/

set_option linter.defProp false

/-! ## 1. 全稱量詞 $\forall$：相依函數

`∀ x : Nat, x ≥ 0` 的型別寫成 `(x : Nat) → x ≥ 0`。
給定任何 x，都要能生出證明——這正是泛型函數的形狀。 -/

example : ∀ n : Nat, n + 0 = n := fun n => rfl

/-- 泛型恆等函數：證明了 $\forall \alpha,\ \forall x:\alpha,\ x = x$ -/
def myId {α : Type} (x : α) : α := x

/-- 極座標寫法：顯式寫出 ∀（相依函數型別） -/
def constFun : ∀ (α : Type), α → α := fun _ x => x

/-! ## 2. 存在量詞 $\exists$：一對「見證 + 性質證明」

`∃ x, P x` 的證明 = 給一個具體的 x 和一份 `P x` 的證明。
Lean 內建 `Exists`；這裡自製一份看清結構。 -/

inductive MyExists {α : Type} (p : α → Prop) : Prop where
  | intro (w : α) (h : p w) : MyExists p

/-- 消除：只知道「存在」，不能取出那個值（它是被包住的）——
    只能在分情況討論中使用它。 -/
def MyExists.elim {α : Type} {p : α → Prop} {C : Prop}
    (h : MyExists p) (next : ∀ (w : α), p w → C) : C :=
  match h with
  | .intro w hw => next w hw

/-! ## 3. 例：偶數

$\text{Even}(n) \equiv \exists k,\ n = 2k$ -/

def Even (n : Nat) : Prop := ∃ k, n = 2 * k

def fourIsEven : Even 4 := ⟨2, rfl⟩

theorem evenAdd {m n : Nat} (hm : Even m) (hn : Even n) : Even (m + n) := by
  obtain ⟨km, hm'⟩ := hm
  obtain ⟨kn, hn'⟩ := hn
  exact ⟨km + kn, by rw [hm', hn']; omega⟩

/-! ## 4. 量詞的交換方向

$\forall x, \exists y,\ y = x$ 成立（取 $y = x$）；
但「 $\exists f, \forall x, f(x) = x$ 」給出的是一個**統一**的見證——
不同的敘述，證明結構不同。這正是相依型別的位置資訊。 -/

theorem forallExists : ∀ (n : Nat), ∃ (m : Nat), m = n + 1 :=
  fun n => ⟨n + 1, rfl⟩

/-- 這就是「選擇函數」的存在：給每個 n 配一個見證 -/
def witnessFn : Nat → Nat := fun n => n + 1

theorem existsForallStronger : (∃ f : Nat → Nat, ∀ n, f n = n + 1) →
    ∀ n, ∃ m, m = n + 1 := by
  intro ⟨f, hf⟩ n
  exact ⟨f n, hf n⟩

/-! ## 5. 內建的 Exists 與它的運作 -/

#check @Exists
#check @Exists.intro
#check @Exists.elim

example : ∃ n : Nat, n ^ 2 = 4 := ⟨2, rfl⟩

/-! 小結：

| 邏輯 | 型別 | 證明 = |
|---|---|---|
| $\forall x, P(x)$ | `(x : α) → P x` | 函數：吃 x 給證明 |
| $\exists x, P(x)$ | `Exists`（相依對） | 見證 x + 證明 `P x` |
| 泛型 `id {α} (x : α) : α` | $\forall \alpha, \alpha \to \alpha$ | 恆等函數本身就是證明 |
-/
