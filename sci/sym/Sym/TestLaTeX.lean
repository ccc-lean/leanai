import Sym
open Sym

def x : Expr := sym "x"

#guard toLaTeX (x ^ 3 + 2 * x + 1) == "x^{3} + 2x + 1"
#guard toLaTeX (x - 1) == "x - 1"
#guard toLaTeX (1 - x) == "1 - x"
#guard toLaTeX ((x + 1) ^ 2) == "\\left(x + 1\\right)^{2}"
#guard toLaTeX (x / 3 + x / 6) == "\\frac{x}{3} + \\frac{x}{6}"
#guard toLaTeX (1 / (2 * x)) == "\\frac{1}{2x}"
#guard toLaTeX (x ^ (-2 : Int)) == "\\frac{1}{x^{2}}"
#guard toLaTeX (Expr.sin (2 * x) * Expr.exp x) == "\\sin\\left(2x\\right) \\cdot e^{x}"
#guard toLaTeX (Expr.sqrt (x + 1)) == "\\sqrt{x + 1}"
#guard toLaTeX (sym "pi" / 6) == "\\frac{\\pi}{6}"
#guard toLaTeX (sym "x_1" * sym "alpha") == "x_{1} \\cdot \\alpha"
#guard toLaTeX (Expr.log (x ^ 2 + 1)) == "\\ln\\left(x^{2} + 1\\right)"
#guard toLaTeX (-(x * x)) == "-\\left(x \\cdot x\\right)"
#guard toLaTeX (Expr.exp (x ^ 2)) == "e^{x^{2}}"
#guard toLaTeX (1 / (x ^ 2 + 1)) == "\\frac{1}{x^{2} + 1}"
#guard vecToLaTeX [x, Expr.sin x, 0] == "\\left(x,\\; \\sin\\left(x\\right),\\; 0\\right)"
