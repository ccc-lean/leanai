/-!
# 停機問題的對角化（抽象版本）

設 `φ e x` 為第 e 個程式在輸入 x 上的結果（`none` 表示不停機）。
假設 `h` 是一個停機判定器：`h e x = true ⇔ φ e x 停機`。
對角函數 d(x) = 若 h x x 則不停機，否則輸出 0。

前提是編號系統「封閉於對角化」：任何由判定器 h 構造出的可計算函數都在編號中。
這是抽象的核心論證；要用真正的圖靈機或遞歸函數實例化時，需要證明這個前提。
-/

namespace Ct

/-- 對角函數：h x x 為真時不停機（none），否則輸出 0。 -/
def diagonal (h : Nat → Nat → Bool) (x : Nat) : Option Nat :=
  if h x x then none else some 0

/-- 停機問題不可判定（抽象版本）。 -/
theorem halting_undecidable (φ : Nat → Nat → Option Nat) (h : Nat → Nat → Bool)
    (hspec : ∀ e x, h e x = true ↔ (φ e x).isSome = true)
    (hclosed : ∃ k, ∀ x, φ k x = diagonal h x) : False := by
  obtain ⟨k, hk⟩ := hclosed
  have hkk := hspec k k
  rw [hk k] at hkk
  unfold diagonal at hkk
  cases hb : h k k <;> simp_all

end Ct
