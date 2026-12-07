/-- 複數 `a + bi`。 -/
structure Complex where
  re : Float
  im : Float

namespace Complex

instance : Inhabited Complex := ⟨⟨0.0, 0.0⟩⟩

/-- 虛數單位 i。 -/
def i : Complex := ⟨0.0, 1.0⟩

/-- 由實數建立複數（虛部為 0）。 -/
def ofReal (x : Float) : Complex := ⟨x, 0.0⟩

instance : Add Complex := ⟨fun a b => ⟨a.re + b.re, a.im + b.im⟩⟩
instance : Sub Complex := ⟨fun a b => ⟨a.re - b.re, a.im - b.im⟩⟩
instance : Neg Complex := ⟨fun a => ⟨-a.re, -a.im⟩⟩
instance : Mul Complex :=
  ⟨fun a b => ⟨a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re⟩⟩
instance : OfNat Complex 0 := ⟨⟨0.0, 0.0⟩⟩
instance : OfNat Complex 1 := ⟨⟨1.0, 0.0⟩⟩

/-- 複數乘實數純量。 -/
def scale (a : Complex) (s : Float) : Complex := ⟨a.re * s, a.im * s⟩

/-- 共軛，類似 `conj(z)`。 -/
def conj (a : Complex) : Complex := ⟨a.re, -a.im⟩

/-- 模長平方。 -/
def absSq (a : Complex) : Float := a.re * a.re + a.im * a.im

/-- 模長，類似 `abs(z)`。 -/
def abs (a : Complex) : Float := Float.sqrt a.absSq

/-- 主幅角（-π, π]，類似 `arg(z)`。 -/
def arg (a : Complex) : Float := Float.atan2 a.im a.re

/-- 複數除法：`(a/b) = a·conj(b) / |b|²`。 -/
def div (a b : Complex) : Complex :=
  let d := b.absSq
  ⟨(a.re * b.re + a.im * b.im) / d, (a.im * b.re - a.re * b.im) / d⟩

instance : Div Complex := ⟨div⟩

/-- 複數倒數。 -/
def inv (a : Complex) : Complex := div ⟨1.0, 0.0⟩ a

/-- 複數指數（尤拉公式）：`e^{x+iy} = e^x (cos y + i sin y)`，類似 `exp(z)`。 -/
def exp (a : Complex) : Complex :=
  ⟨Float.exp a.re * Float.cos a.im, Float.exp a.re * Float.sin a.im⟩

/-- 主平方根（輻角取 (-π, π] 的一半），類似 `sqrt(z)`。 -/
def sqrt (a : Complex) : Complex :=
  let r := abs a
  if r == 0 then ⟨0.0, 0.0⟩
  else if a.re >= 0 then
    let x := Float.sqrt ((r + a.re) / 2)
    ⟨x, a.im / (2 * x)⟩
  else
    let x := Float.sqrt ((r - a.re) / 2)
    ⟨Float.abs a.im / (2 * x), if a.im >= 0 then x else -x⟩

/-- 由極座標建立複數：`r e^{iθ}`，類似 `r * exp(i*θ)`。 -/
def ofPolar (r θ : Float) : Complex :=
  ⟨r * Float.cos θ, r * Float.sin θ⟩

instance : ToString Complex := ⟨fun a =>
  if a.im >= 0 then s!"{a.re}+{a.im}i" else s!"{a.re}{a.im}i"⟩

instance : Repr Complex := ⟨fun a _ => toString a⟩

end Complex
