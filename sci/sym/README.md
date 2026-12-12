# sym：符號計算（Sym）與應用（DE / GR / NM / QM）

單一 leanai 套件下的多個 lean_lib，皆位於本資料夾，僅使用 Lean 核心（不依賴 Mathlib 或其他套件）。

- **Sym**：符號計算函式庫（表達式、多項式、微積分、方程求解、矩陣、LaTeX 輸出）
- **DE**：微分方程（符號解、RK4/Euler 數值解、打靶法、相平面分類）
- **GR**：微分幾何與廣義相對論（度量、克氏符號、黎曼/Ricci 張量、愛因斯坦方程）
- **NM**：牛頓力學（精確有理數、Euler–Lagrange 符號推導、RK4 數值積分）
- **QM**：量子力學（精確 Gaussian 複數、Pauli 代數、期望值、Rabi 振盪）

DE / GR / NM 以 `import Sym` 使用 Sym 的符號微分、積分與化簡。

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
| `Assume.lean` | 符號假設（變數為正、實數等）與其化簡 |
| `Groebner.lean` | Gröbner 基底（Buchberger）與消去 |
| `Vector.lean` | 符號向量運算 |
| `Examples.lean` | 使用範例 |
| `SelfCheck.lean` | 自我檢驗：積分求導回推、因式分解展開、根的代入、方程組解的代入 |
| `Test*.lean` | 各功能的獨立檢查檔 |

## DE / GR / NM / QM

| lib | 根模組 | 內容 |
|---|---|---|
| `DE` | `DE.lean` | `DE/Symbolic.lean` 符號解（quadrature、一階線性、二階常係數）、`DE/Numeric.lean` RK4/Euler/初值問題/打靶法、`DE/Phase.lean` 相平面分類 |
| `GR` | `GR.lean` | `GR/Core.lean` 度量、克氏符號、Ricci、愛因斯坦方程、Schwarzschild 解、`GR/Heavy.lean` 進階計算 |
| `NM` | `NM.lean` | `NM/Kinematics.lean` 等加速度運動、`NM/Lagrange.lean` Euler–Lagrange 推導、`NM/Numeric.lean` RK4 力場積分 |
| `QM` | `QM.lean` | `QM/Complex.lean` 精確複數與矩陣、`QM/Core.lean` 態向量與算符、`QM/Numeric.lean` RK4 動力學（Rabi 振盪） |

## 建置與執行

```bash
lake build Sym DE GR NM QM
lake env lean sci/sym/Sym/Examples.lean
lake env lean sci/sym/Sym/SelfCheck.lean   # 每行應為 "OK..."
lake env lean sci/sym/DE/Tests.lean        # 每行應為 true
lake env lean sci/sym/GR/Tests.lean        # 每行應為 true
lake env lean sci/sym/NM/Tests.lean        # 每行應為 true
lake env lean sci/sym/QM/Tests.lean        # 每行應為 true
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
