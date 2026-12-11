import Tex

theorem t_and (p q : Prop) (hp : p) (hq : q) : p ∧ q := ⟨hp, hq⟩
#tex t_and

theorem t_or_not (p : Prop) : p ∨ ¬p := Classical.em p
#tex t_or_not

theorem t_iff (p q : Prop) : (p ↔ q) → (q ↔ p) := fun h => h.symm
#tex t_iff

theorem t_mul (a b : Nat) : a * b = b * a := Nat.mul_comm a b
#tex t_mul

theorem t_sub (a : Int) : a - a = 0 := Int.sub_self a
#tex t_sub

theorem t_pow (n : Nat) : n ^ 2 = n * n := Nat.pow_two n
#tex t_pow

theorem t_nested : ∀ x : Nat, ∃ y : Nat, y > x := fun x => ⟨x + 1, Nat.lt_succ_self x⟩
#tex t_nested

theorem t_ne (a : Nat) (h : a ≠ 0) : a ≥ 1 := Nat.one_le_iff_ne_zero.mpr h
#tex t_ne

def f (n : Nat) : Nat := n + 1
theorem t_app (n : Nat) : f n = n + 1 := rfl
#tex t_app
