/-
  第七章：在 Lean 裡重建自然數——皮亞諾公理變成型別

  執行：lake env lean doc/book/math/code/07-peano.lean

  不用內建的 `Nat`，從零定義一個 `MyNat`，把皮亞諾公理逐條「變成型別」，
  再用遞迴定義加法、乘法，並證明基本算術律。
-/

set_option linter.defProp false

/-! ## 1. 皮亞諾公理 → 歸納型別

皮亞諾的五條公理，前三條就是建構子，第五條（歸納公理）Lean 自動生成： -/

inductive MyNat where
  | zero : MyNat                                -- 公理 1：0 是自然數
  | succ (n : MyNat) : MyNat                    -- 公理 2：後繼是自然數
  -- 公理 3：0 不是任何數的後繼 → 兩建構子不會混淆（無碰撞）
  -- 公理 4：succ 是單射 → 建構子參數可反解（注入性）
  -- 公理 5：歸納公理 → MyNat.rec（Lean 自動生成）

open MyNat

/-- 皮亞諾公理 4（後繼單射）的證明——用模式匹配反解建構子 -/
theorem succInjective {a b : MyNat} (h : succ a = succ b) : a = b := by
  cases h
  rfl

/-- 公理 3：零不是後繼 -/
theorem zeroNotSucc (n : MyNat) : zero ≠ succ n := by
  intro h
  exact nomatch h

/-! 數字的顯示：遞迴定義一個 toString，再掛上 `ToString` 實例
    （遞迴 instance 直接寫會有坑，先寫成普通遞迴函數）。 -/

/-- 把 MyNat 顯示成一元表示法 -/
def MyNat.toString : MyNat → String
  | .zero => "0"
  | .succ m => s!"S({MyNat.toString m})"

instance : ToString MyNat := ⟨MyNat.toString⟩

#eval ToString.toString (succ (succ (succ zero)))   -- S(S(S(0)))，即 3

/-! ## 2. 加法：遞迴定義（對第二個參數遞迴）

$$a + 0 = a, \qquad a + \mathrm{succ}(b) = \mathrm{succ}(a + b)$$ -/

def add : MyNat → MyNat → MyNat
  | a, .zero => a
  | a, .succ b => .succ (add a b)

instance : Add MyNat where
  add := add

/-- 乘法同理：

$$a \cdot 0 = 0, \qquad a \cdot \mathrm{succ}(b) = a \cdot b + a$$ -/

def mul : MyNat → MyNat → MyNat
  | _, .zero => .zero
  | a, .succ b => add (mul a b) a

instance : Mul MyNat where
  mul := mul

/-! ## 3. 算術律的證明——和第六章同構，但這次全部是自己的定義 -/

theorem addZero (a : MyNat) : add a .zero = a := rfl

theorem addSucc (a b : MyNat) : add a (.succ b) = .succ (add a b) := rfl

theorem zeroAdd (a : MyNat) : add .zero a = a := by
  induction a with
  | zero => rfl
  | succ k ih => rw [addSucc, ih]

theorem succAdd (a b : MyNat) : add (.succ a) b = .succ (add a b) := by
  induction b with
  | zero => rfl
  | succ k ih => rw [addSucc, addSucc, ih]

theorem addComm (a b : MyNat) : add a b = add b a := by
  induction b with
  | zero => rw [addZero, zeroAdd]
  | succ k ih => rw [addSucc, succAdd, ih]

theorem addAssoc (a b c : MyNat) : add (add a b) c = add a (add b c) := by
  induction c with
  | zero => rfl
  | succ k ih => rw [addSucc, addSucc, addSucc, ih]

/-! ## 4. 皮亞諾算術的一致性：計算檢驗

$2 + 3 = 5$ 直接用定義算出來——證明與計算在此合而為一： -/

#eval ToString.toString (add (succ (succ zero)) (succ (succ (succ zero))))
-- "S(S(S(S(S(0)))))"

example : add (succ (succ zero)) (succ (succ (succ zero)))
    = succ (succ (succ (succ (succ zero)))) := rfl

/-! 小結：皮亞諾公理 vs 型別

| 皮亞諾 | Lean |
|---|---|
| $0 \in \mathbb{N}$ | 建構子 `zero` |
| 後繼封閉 | 建構子 `succ` |
| $0 \neq \mathrm{succ}(n)$ | 建構子不碰撞（`nomatch` 可證） |
| 後繼單射 | 建構子參數可反解（`cases h`） |
| 歸納公理 | `MyNat.rec`（自動生成） |
-/
