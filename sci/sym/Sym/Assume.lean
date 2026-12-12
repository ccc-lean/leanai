import Sym.Simplify

/-!
# 假設系統（類似 sympy 的 positive=True）

`pos` 是已宣告為正數的符號名稱列表（`pi` 永遠視為正數）。
需要正數假設才成立的化簡規則只在該符號宣告為正時套用：

- sqrt(x^k) = x^{k/2}（k 為偶數，x > 0）
- log(x^k) = k·log x（x > 0）
- exp(log x) = x（x > 0）

沒有假設時這些規則不會套用，因為對負數的結果不同。
-/

namespace Sym

/-- 預設為正數的常數。 -/
def defaultPositive : List String := ["pi"]

def sqrtRule (pos : List String) (a : Expr) : Expr :=
  match a with
  | .pow (.var x) k =>
    if pos.contains x && Int.emod k 2 == 0 then Expr.pow (.var x) (k / 2) else Expr.sqrt a
  | _ => Expr.sqrt a

def logRule (pos : List String) (a : Expr) : Expr :=
  match a with
  | .pow (.var x) k =>
    if pos.contains x then Expr.mul (Expr.num (k : Rat)) (Expr.log (.var x)) else Expr.log a
  | _ => Expr.log a

def expRule (pos : List String) (a : Expr) : Expr :=
  match a with
  | .log (.var x) => if pos.contains x then .var x else Expr.exp a
  | _ => Expr.exp a

/-- 以假設 pos 重寫表達式（遞迴）。 -/
partial def assumeRewrite (pos : List String) : Expr → Expr
  | .num q => .num q
  | .var x => .var x
  | .add a b => .add (assumeRewrite pos a) (assumeRewrite pos b)
  | .mul a b => .mul (assumeRewrite pos a) (assumeRewrite pos b)
  | .neg a => .neg (assumeRewrite pos a)
  | .inv a => .inv (assumeRewrite pos a)
  | .pow a k => .pow (assumeRewrite pos a) k
  | .sin a => .sin (assumeRewrite pos a)
  | .cos a => .cos (assumeRewrite pos a)
  | .tan a => .tan (assumeRewrite pos a)
  | .atan a => .atan (assumeRewrite pos a)
  | .sqrt a => sqrtRule pos (assumeRewrite pos a)
  | .log a => logRule pos (assumeRewrite pos a)
  | .exp a => expRule pos (assumeRewrite pos a)

/-- 在假設 pos 下化簡（預設 pi 為正數）。 -/
def simplifyAssuming (pos : List String) (e : Expr) : Expr :=
  normalize (assumeRewrite (defaultPositive ++ pos) e)

end Sym
