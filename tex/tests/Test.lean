import Tex

theorem add_comm' (a b : Nat) : a + b = b + a := Nat.add_comm a b
#tex add_comm'

theorem le_example (n : Nat) (h : 0 < n) : 1 ≤ n := h
#tex le_example

theorem ex_example : ∃ n : Nat, n + 1 = 2 := ⟨1, rfl⟩
#tex ex_example
