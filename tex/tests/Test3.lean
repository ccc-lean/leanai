import Tex

axiom p1 (a b : Nat) : a + b = b + a

/--
info: p1
$$\forall a : \mathbb{N}, \forall b : \mathbb{N}, a + b = b + a$$
-/
#guard_msgs in #tex p1

axiom p2 (a b c : Nat) : a * (b + c) = a * b + a * c

/--
info: p2
$$\forall a : \mathbb{N}, \forall b : \mathbb{N}, \forall c : \mathbb{N}, a \cdot (b + c) = a \cdot b + a \cdot c$$
-/
#guard_msgs in #tex p2

axiom p3 (a b : Nat) : a ^ 2 + b ^ 2 ≥ 2 * a * b

/--
info: p3
$$\forall a : \mathbb{N}, \forall b : \mathbb{N}, a^{2} + b^{2} \ge 2 \cdot a \cdot b$$
-/
#guard_msgs in #tex p3

axiom p4 (p q : Prop) : (p → q) ↔ (¬q → ¬p)

/--
info: p4
$$\forall p : \mathrm{Prop}, \forall q : \mathrm{Prop}, p \Rightarrow q \leftrightarrow \neg q \Rightarrow \neg p$$
-/
#guard_msgs in #tex p4

axiom p5 (x : Nat) (h : x > 0) : ∃ y : Nat, y * 2 = x ∨ y * 2 + 1 = x

/--
info: p5
$$\forall x : \mathbb{N}, x > 0 \Rightarrow (\exists y : \mathbb{N}, y \cdot 2 = x \lor y \cdot 2 + 1 = x)$$
-/
#guard_msgs in #tex p5

axiom p6 (a b : Nat) : a % b < b ∨ b = 0

/--
info: p6
$$\forall a : \mathbb{N}, \forall b : \mathbb{N}, a \bmod b < b \lor b = 0$$
-/
#guard_msgs in #tex p6

axiom p7 (a b : Nat) (h : a ∣ b) : a ∣ b * 3

/--
info: p7
$$\forall a : \mathbb{N}, \forall b : \mathbb{N}, a \mid b \Rightarrow a \mid b \cdot 3$$
-/
#guard_msgs in #tex p7

axiom p8 : ∀ n : Nat, Nat.succ n ≠ 0

/--
info: p8
$$\forall n : \mathbb{N}, n + 1 \neq 0$$
-/
#guard_msgs in #tex p8

axiom p9 (n : Nat) : (if n = 0 then 1 else 2) = 1 ∨ n ≠ 0

/--
info: p9
$$\forall n : \mathbb{N}, \begin{cases} 1 & \text{if } n = 0 \\ 2 & \text{otherwise} \end{cases} = 1 \lor n \neq 0$$
-/
#guard_msgs in #tex p9

axiom p10 : [1, 2, 3] ++ [4] = [1, 2, 3, 4]

/--
info: p10
$$[1, 2, 3] \mathbin{+\!\!+} [4] = [1, 2, 3, 4]$$
-/
#guard_msgs in #tex p10

axiom p11 : ((3 : Nat), "x") = (3, "x")

/--
info: p11
$$(3, \text{"x"}) = (3, \text{"x"})$$
-/
#guard_msgs in #tex p11

axiom p12 : (fun x : Nat => x + 1) 2 = 3

/--
info: p12
$$(\lambda x . x + 1)(2) = 3$$
-/
#guard_msgs in #tex p12

axiom p13 (a b : Int) : a - b = -(b - a) → a - b + (b - a) = 0

/--
info: p13
$$\forall a : \mathbb{Z}, \forall b : \mathbb{Z}, a - b = -(b - a) \Rightarrow a - b + (b - a) = 0$$
-/
#guard_msgs in #tex p13

axiom p14 (x_1 x' : Nat) : x_1 + x' = x_1 + x'

/--
info: p14
$$\forall x_{1} : \mathbb{N}, \forall x^{\prime} : \mathbb{N}, x_{1} + x^{\prime} = x_{1} + x^{\prime}$$
-/
#guard_msgs in #tex p14

axiom p15 (n : Nat) : n / 2 * 2 ≤ n

/--
info: p15
$$\forall n : \mathbb{N}, \frac{n}{2} \cdot 2 \le n$$
-/
#guard_msgs in #tex p15

axiom p16 : ∀ (f : Nat → Nat) (n : Nat), f n = f n

/--
info: p16
$$\forall f : \mathbb{N} \to \mathbb{N}, \forall n : \mathbb{N}, f(n) = f(n)$$
-/
#guard_msgs in #tex p16
