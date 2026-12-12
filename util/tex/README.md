# Tex：把 Lean 4 的數學陳述轉成 LaTeX

只依賴 Lean 核心（`import Lean`），不需要 Mathlib。

## 使用

```lean
import Tex

theorem p (a b : Nat) : a + b = b + a := Nat.add_comm a b
#tex p
-- p
-- $$\forall a : \mathbb{N}, \forall b : \mathbb{N}, a + b = b + a$$
```

## 支援的數學結構

| 類別 | Lean | LaTeX |
|---|---|---|
| 全稱 / 存在量詞 | `∀ x : T, P`、`∃ x : T, P` | `\forall x : T, P`、`\exists x : T, P` |
| 蘊涵 / 等價 | `→`（命題）、`↔` | `\Rightarrow`、`\leftrightarrow` |
| 邏輯 | `∧ ∨ ¬` | `\land \lor \neg` |
| 比較 | `= ≠ < ≤ > ≥` | `= \neq < \le > \ge` |
| 整除 / 取模 | `∣`、`%` | `\mid`、`\bmod` |
| 算術 | `+ - * / ^ -x` | `+ - \cdot \frac{}{} ^{} -` |
| 後繼 | `Nat.succ n` | `n + 1` |
| 列表 | `[a, b]`、`++` | `[a, b]`、`\mathbin{+\!\!+}` |
| 數對 | `(a, b)` | `(a, b)` |
| 條件 | `if c then a else b` | `\begin{cases}…\end{cases}` |
| λ 抽象 | `fun x => e` | `\lambda x . e` |
| 字串 | `"s"` | `\text{"s"}` |
| 名稱 | `x_1`、`x'`、`α` | `x_{1}`、`x^{\prime}`、`\alpha` |
| 常數與一般函數 | `Nat.add_comm`、`f a b` | `\operatorname{Nat.add\_comm}`、`f(a, b)` |

## 括號

依運算子優先順序決定括號，例如 `a * (b + c)` 會保留括號，`a + b + c` 不會多加括號。

## 測試

- `tests/Test.lean`、`tests/Test2.lean`：各種結構的基本測試
- `tests/Test3.lean`：16 條數學陳述，每條以 `#guard_msgs` 固定預期輸出。輸出改變就編譯失敗。

```bash
lake build Tex
lake env lean util/tex/tests/Test3.lean   # 無輸出即全部通過
```

## 限制

- 只支援 Lean 核心的結構；Mathlib 的 `ℕ`、`ℝ`、集合、求和 `∑` 等記號尚未支援。
- 只轉換陳述，不轉換證明（tactic）。
- 無法辨識的表達式以 `\texttt{…}` 保留 Lean 的原始顯示。
