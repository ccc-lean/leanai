/-
  第九章：抽象結構——群論當作「帶證明的程式介面」

  執行：lake env lean doc/book/math/code/09-groups.lean

  structure 就是「介面 + 公理」：定義一個 monoid / group，
  之後任何實例都自動享有已證明的定理。這是代數的抽象化威力。
-/

set_option linter.defProp false

/-! ## 1. 幺半群：結合律 + 單位元

用 `∀`（相依函數）把公理寫成 structure 的欄位——
公理不是註解，是**必須交出的證明項**。 -/

structure MyMonoid (α : Type) where
  op : α → α → α
  e : α
  opAssoc : ∀ a b c, op (op a b) c = op a (op b c)
  idLeft : ∀ a, op e a = a
  idRight : ∀ a, op a e = a

/-! ## 2. 群：加上反元素 -/

structure MyGroup (α : Type) extends MyMonoid α where
  inv : α → α
  invLeft : ∀ a, op (inv a) a = e

/-! ## 3. 群的第一批定理：任何人寫的群實例都自動成立

證明一律用 calc（等式鏈）+ 前面引理。注意：我們**沒有**假設交換律。 -/

/-! 先證 inv(inv(a)) = a：純等式鏈。 -/
theorem groupInvInv {α : Type} (G : MyGroup α) (a : α) : G.inv (G.inv a) = a := by
  calc G.inv (G.inv a)
      = G.op (G.inv (G.inv a)) G.e := (G.idRight _).symm
    _ = G.op (G.inv (G.inv a)) (G.op (G.inv a) a) := by rw [G.invLeft a]
    _ = G.op (G.op (G.inv (G.inv a)) (G.inv a)) a := (G.opAssoc _ _ _).symm
    _ = G.op G.e a := by rw [G.invLeft (G.inv a)]
    _ = a := G.idLeft a

/-- 右反元素：$a \cdot a^{-1} = e$（用 invInv + 左反元素） -/
theorem groupInvRight {α : Type} (G : MyGroup α) (a : α) : G.op a (G.inv a) = G.e := by
  calc G.op a (G.inv a)
      = G.op (G.inv (G.inv a)) (G.inv a) := by rw [groupInvInv]
    _ = G.e := G.invLeft (G.inv a)

/-! ## 4. 左消去律：$c \cdot a = c \cdot b \to a = b$ -/

theorem groupLeftCancel {α : Type} (G : MyGroup α) (c a b : α)
    (h : G.op c a = G.op c b) : a = b := by
  calc a = G.op G.e a := (G.idLeft a).symm
    _ = G.op (G.op (G.inv c) c) a := by rw [G.invLeft c]
    _ = G.op (G.inv c) (G.op c a) := G.opAssoc (G.inv c) c a
    _ = G.op (G.inv c) (G.op c b) := by rw [h]
    _ = G.op (G.op (G.inv c) c) b := (G.opAssoc (G.inv c) c b).symm
    _ = G.op G.e b := by rw [G.invLeft c]
    _ = b := G.idLeft b

/-! ## 5. 實例：$(\mathbb{Z}, +, 0)$ 是群

交出五個證明項（全部交給 simp 的整數規則庫）： -/

def myIntAddGroup : MyGroup Int where
  op := (· + ·)
  e := 0
  opAssoc := by intro a b c; omega
  idLeft := by intro a; omega
  idRight := by intro a; omega
  inv := fun a => -a
  invLeft := by intro a; omega

/-- 定理立刻用在整數上（右消去由 c := 3 的左消去 + 換序得到） -/
example (a b : Int) (h : myIntAddGroup.op a 3 = myIntAddGroup.op b 3) : a = b := by
  have h2 : myIntAddGroup.op 3 a = myIntAddGroup.op 3 b := by
    -- 整數加法可交換，把 3 換到左邊
    have := Int.add_comm a 3
    have h3 : myIntAddGroup.op a 3 = myIntAddGroup.op 3 a := by
      show a + 3 = 3 + a
      rw [Int.add_comm]
    have h4 : myIntAddGroup.op b 3 = myIntAddGroup.op 3 b := by
      show b + 3 = 3 + b
      rw [Int.add_comm]
    rw [← h3, ← h4, h]
  exact groupLeftCancel myIntAddGroup 3 a b h2

/-! ## 6. 冪的定義與指數律（對指標歸納） -/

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

/-! 小結：

- 公理 = structure 欄位（相依函數型別的證明項）
- 定理 = 對「任何實例」都成立的泛型函數
- 實例 = 交出證明（`simp` 代勞大部分）
- 群論的證明結構（消去律等）一旦寫好，整數群、模 n 加法群……全部適用
-/
