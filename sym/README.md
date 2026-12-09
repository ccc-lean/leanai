# symlean

Lean 4 符號計算函式庫，僅使用 Lean 核心（不依賴 Mathlib 或其他套件）。

## 功能

- **表達式**：有理係數、加減乘除、整數冪、`sin`、`cos`、`tan`、`atan`、`exp`、`log`、`sqrt`
- **化簡**：`simplify`（展開、合併同類項、約分、`sin²+cos²=1`、`sqrt` 化簡）、`equiv`
- **三角展開**：`expand`（和角與倍角公式，例如 `sin(2x) → 2 sin x cos x`）
- **微分**：`diff`（鏈鎖律，涵蓋所有基本函數）、代換 `subst`
- **不定積分**：`integrate`（不含常數）、`indefinite`（加上 `C`）
  - 多項式、冪函數、`1/x`
  - 有理函數：部分分式分解（一次因式的冪、不可約二次因式），結果可含 `log` 與 `atan`
  - `sin`、`cos`、`exp`、`tan` 的線性內層；多項式乘三角、指數（表格法分部積分）
  - `log(ax+b)`、`atan(ax+b)` 乘多項式（分部積分）
  - `sqrt(ax+b)` 與多項式的乘積（代換 u = sqrt(ax+b)）
- **定積分**：`defIntegral`；**Taylor 展開**：`taylor`
- **極限**：`limitEx`（有限點，含左、右、雙側；±∞）、`limitInfEx`、`limit`
  - 有理函數：精確的約去公因式、極點的正負號、無窮遠的次數比較
  - 超越函數：代入與羅必達法則（僅雙側有限點）
- **因式分解**：`factorPoly`，有理係數、任意次數（有理根定理與 Kronecker 方法），二次因式可含根號
- **方程求解**
  - `solvePoly`：單變數多項式的根（有理根與二次因式的無理根）
  - `solveLinear`：線性方程組（Gauss-Jordan）
  - `solveSystem`：多項式方程組（代入消去，雙變數以結式求解）
- **矩陣**：加、乘、轉置、行列式、逆矩陣、跡、雅可比、梯度、黑塞矩陣
- **數值**：`eval`（Float）、`evalRat`（精確有理數）
- **輸出**：字串（`toString`）與 LaTeX（`toLaTeX`）

## 模組

| 檔案 | 內容 |
|---|---|
| `Expr.lean` | 表達式型別、`freeVars`、美化輸出 |
| `Poly.lean` | 標準多項式、三角與根號化簡、`normalize` |
| `Univ.lean` | 一元多項式運算、因式分解（Kronecker）、高斯消去、行列式 |
| `RatInt.lean` | 有理函數的部分分式積分、有理函數抽取 |
| `Calculus.lean` | 微分、代換、積分、定積分、極限、Taylor |
| `Factor.lean` | 因式分解的表達式輸出 |
| `Solve.lean` | 單變數求根、線性方程組、多項式方程組（含結式） |
| `Trig.lean` | 三角展開 |
| `Matrix.lean` | 符號矩陣 |
| `Simplify.lean`、`Eval.lean`、`LaTeX.lean` | 化簡介面、數值求值、LaTeX 輸出 |
| `Examples.lean` | 使用範例 |
| `SelfCheck.lean` | 自我檢驗：積分求導回推、因式分解展開、根的代入、方程組解的代入 |

## 建置與執行

```bash
lake build
lake env lean Sym/Examples.lean
lake env lean Sym/SelfCheck.lean    # 每行應為 "OK..."
```

## 已知限制

- 積分的對數與反正切結果中，`log(x - a)` 與 `log(cos x)` 沒有取絕對值，因此只在對應的正區間內嚴格成立。
- 非初等積分（如 `sin(x²)`）會回傳 `none`；`sqrt` 內層非線性（如 `sqrt(x²+1)`）的積分不支援。
- 極限的無窮遠情形只支援有理函數；超越函數的極限與單側極限不支援。
- 因式分解只在 Q 上進行；次數大於 8 的因式以 Kronecker 方法可能無法找到，會保留未分解。
- 三元以上的非線性方程組，以及需要求解超越方程的系統，不支援。
- 求根時，次數 ≥ 3 且沒有有理根的不可約因式無法以根式表示，回傳 `unsupported`。
- 整數因子分解以試除法實作，常數超過 10⁵ 時無法找出有理根候選。
- 自動化簡是規則式的，`sin(x)^3` 等項不會自動改寫；需要時請使用 `expand`。
- `equiv` 只做標準形式比較，無法判斷需要部分分式或恆等式推導的等價性（例如 `1/(x²−1)` 與其部分分式）。
- 方程組的解以 `Expr` 表示，`#eval` 會以 `Repr` 顯示。
