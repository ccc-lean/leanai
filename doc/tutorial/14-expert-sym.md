# 14 專家系統與符號計算：規則推理、貝氏網路、sympy 式計算

- **對應 Python 套件**：Prolog / CLIPS 精簡版（expert）、pgmpy 精簡版（pexpert）、PyMC 精簡版（mc）、sympy（sym）、hashlib / base64（crypto）
- **學完能做什麼**：用規則做邏輯推理、用貝氏網路算後驗機率、用 MCMC 估計參數、做符號微分/積分/解方程，以及使用一票較小的工具（計算理論、LaTeX 輸出、雜湊、五子棋）

## 直覺：這一章是「推理工具箱」

上一章的 agent 靠 LLM 推理——強大但不保證正確。這一章的工具走另一條路：**規則與數學都是寫死的，答案可重現、可驗證**。

- `ai/expert/`：Datalog 風格專家系統。給事實與規則，問問題，它用後向鏈結（backward chaining）找所有解，還附推理追蹤。
- `ai/pexpert/`：機率版專家系統。貝氏網路 + 變數消去，機率用有理數精確計算。
- `ai/mc/`：PyMC 風格機率程式設計。寫下先驗與觀測，用 MCMC 抽樣估計後驗。
- `sci/sym/`：符號計算（sympy 的位置），外加微分方程（DE）、廣義相對論（GR）、牛頓力學（NM）、量子力學（QM）四個應用庫。
- 小工具：`sci/ct/`（計算理論）、`util/tex/`（Lean 陳述 → LaTeX）、`util/crypto/`（SHA/Base64）、`ai/game/`（五子棋）。

這些全是純 Lean（sym 只用 Lean 核心，不依賴 Mathlib），不需要原生後端。範例大多是 `#eval` / `#query` 形式：把程式碼放進檔案，在儲存庫根目錄 `lake env lean 你的檔案.lean` 就會印出結果。

## 1. expert：事實 + 規則 → 推理

直覺：像 Prolog。你宣告「誰是誰的父母」與「祖先的定義」，然後問「alice 的後代有誰？」——系統自己沿著規則往回推。

```lean
import Expert.DSL

expert Family where
  fact parent(alice, bob)
  fact parent(bob, carol)
  fact parent(carol, dave)
  rule ancestor(X, Y) if parent(X, Y)
  rule ancestor(X, Z) if parent(X, Y), ancestor(Y, Z)
end

#query Family ancestor(alice, Who)
#query Family ancestor(Who, dave)
```

執行結果（每個解附推理追蹤，告訴你用了哪些規則與事實）：

```
[("ancestor(alice, bob)", ["rule2:ancestor", "fact0:parent"]),
  ("ancestor(alice, carol)", ["rule3:ancestor", "fact0:parent", "rule2:ancestor", "fact1:parent"]),
  ...]
```

語法要點：

- 大寫開頭是**變數**（`X`、`Who`），小寫開頭是**常數**（`alice`）。
- `fact 述詞(參數...)` 是事實；`rule 頭部 if 條件1, 條件2` 是規則（逗號 = 而且）。
- `expert 名稱 where ... end` 展開成型別為 `Expert.KB` 的 `def`，可以在一般 Lean 程式中使用；`#query 名稱 文字` 執行後向鏈結並顯示所有解與追蹤。
- 還可以宣告 `ask 述詞...`（需要時詢問使用者）與 `answer 述詞(...) yes|no`（預先給的回答）。`ai/expert/Expert/DSLExamples.lean` 有一個動物分類（獵豹/老虎）的完整範例。

限制：Datalog 風格——沒有 cut、否定、列表與算術；關鍵字 `fact`、`rule`、`ask`、`answer`、`if`、`where`、`end` 不能當述詞或常數名；同一結論可能因多條推導路徑重複出現。

```bash
lake build Expert
lake env lean ai/expert/Expert/DSLExamples.lean
```

## 2. pexpert：貝氏網路與精確後驗

直覺：規則推理處理「是/否」，但現實常是「多半是」。貝氏網路把因果關係與機率寫成圖：每個節點給定父節點時的條件機率表（CPT），給定證據後算其他變數的後驗機率。經典例子：警報響了、兩個鄰居都打電話來——真的有小偷的機率是多少？

```lean
import PExpert.ProbDSL

probexpert Alarm where
  prior burglary 1/1000
  prior earthquake 1/500
  cpt alarm given burglary yes, earthquake yes : 95/100
  cpt alarm given burglary yes, earthquake no : 94/100
  cpt alarm given burglary no, earthquake yes : 29/100
  cpt alarm given burglary no, earthquake no : 1/1000
  cpt john given alarm yes : 90/100
  cpt john given alarm no : 5/100
  cpt mary given alarm yes : 70/100
  cpt mary given alarm no : 1/100
  evidence john yes
  evidence mary yes
end

#prob Alarm burglary
-- "P(burglary | 證據) = 0.2842（精確值 592242590/2084100239）"
```

語法要點：

- `prior 變數 機率`：根變數先驗。機率寫成分數 `a/b`（編譯期檢查範圍），不支援小數字面值。
- `cpt 變數 given 父 值, ... : 機率`：任意 CPT 列；同一變數的列會合併，父節點由 `given` 決定。
- `causes 原因 -> 結果 機率` + `leak 變數 機率`：noisy-OR 因果的簡寫，自動展開成 CPT（醫療診斷範例在 `ProbDSLExamples.lean`）。
- `evidence 變數 yes|no`：證據。
- 查詢：`#prob 名稱 變數`（單一後驗）、`#post 名稱`（所有非證據變數）、`#verify 名稱`（變數消去 vs 列舉交叉驗證）。

推理用變數消去（因子乘積 + 求和消去），全部有理數精確運算，結果附小數近似。建模後會驗證 CPT 完整性、父節點已定義、無循環等，錯誤以訊息回報而不是給錯機率。限制：變數皆為布林值；只支援單一查詢變數的邊際後驗（無 MAP/決策）；無連續變數與參數學習。

```bash
lake build PExpert
lake env lean ai/pexpert/PExpert/ProbDSLExamples.lean
lake env lean ai/pexpert/PExpert/ProbLarge.lean   # 30 節點鏈 + 交叉驗證
```

## 3. mc：PyMC 風格的機率建模與 MCMC

直覺：pexpert 適合離散、精確的網路；參數是連續值（例如「平均值 μ 是多少」）時，改用抽樣：寫下先驗分佈與觀測資料，用 Metropolis-within-Gibbs 從後驗分佈抽樣，再看抽樣的平均與區間。

```lean
import Mc
open Mc

def main : IO Unit := do
  let m := Mc.model do
    let zero ← constant "zero" 0.0
    let ten ← constant "ten" 10.0
    let one ← constant "one" 1.0
    let mu ← normal "mu" zero ten                 -- 先驗 μ ~ N(0, 10²)
    let _ ← observedNormal "y" mu one #[1.2, 0.8, 1.5, 1.1]  -- 觀測 y ~ N(μ, 1)
  let tr := sample m { draws := 2000, tune := 1000, chains := 2 }
  IO.println tr.report
```

輸出是 ArviZ 風格的摘要表（`name / mean / sd / q05 / q50 / q95 / ess / r_hat`）。對應關係：`pm.Model()` → `Mc.model`、`pm.Normal("mu", …)` → `Mc.normal "mu" …`、`observed=` → `Mc.observedNormal`、`pm.sample` → `Mc.sample`、`az.summary` → `Trace.report`、`pm.sample_posterior_predictive` → `Mc.posteriorPredictive`。

其他分佈：`halfNormal`、`uniform`、`exponential`，觀測還有 `observedBernoulli`。`sample` 的設定 `{ draws, tune, chains, seed }` 都有預設值（1000/1000/2/42）。`tr.summary "mu"` 取單一變數的 `Stats`（mean/sd/分位數/ESS/R-hat）。限制：純量節點（無向量參數）；抽樣器是單變數隨機漫步 Metropolis，沒有 NUTS/HMC。

```bash
lake env lean --run ai/mc/tests/Check.lean   # 18 項離線測試
```

## 4. sym：符號計算（sympy 的位置）

直覺：數值計算回答「x=2 時值多少」，符號計算保留 x 本身：化簡、微分、積分、解方程，答案還是公式。表達式用運算子直接寫，`sym "x"` 是符號：

```lean
import Sym
open Sym

def x : Expr := sym "x"
def y : Expr := sym "y"

#eval toString (simplify ((x + 1) ^ 2))                 -- "x^2 + 2*x + 1"
#eval toString (simplify (Expr.sin x ^ 2 + Expr.cos x ^ 2))  -- "1"
#eval toString (expand (Expr.sin (2 * x)))              -- "2*cos(x)*sin(x)"
#eval (integrate "x" (x * Expr.exp x)).map toString     -- some "exp(x)*x - exp(x)"
#eval (indefinite "x" (2 * x)).map toString             -- some "x^2 + C"
#eval (defIntegral "x" 0 2 (3 * x ^ 2 + 1)).map toString  -- some "10"
#eval solveLinear ["x", "y"] [x + y - 3, x - y - 1]     -- unique [2, 1]
#eval toString (Matrix.det (Matrix.ofRows [[x, 1], [2, y]]))  -- "x*y - 2"
#eval toLaTeX (diff "x" (x ^ 3))                        -- "3 \\cdot x^{2} \\cdot 1"
```

主要功能：`simplify` / `expand` / `equiv`、`diff`（微分）、`integrate` / `indefinite` / `defIntegral`（積分，含部分分式與分部積分）、`limit` / `limitEx` / `limitInfEx`（極限）、`taylor`、`factorPoly`（因式分解）、`solvePoly` / `solveLinear` / `solveSystem`（解方程）、符號矩陣（行列式、逆矩陣、雅可比、黑塞）、`eval`（代入數值）/ `evalRat`（精確有理數）、`toString` / `toLaTeX` 輸出。積分等可能無解的操作回傳 `Option`（`none` = 做不到，例如非初等積分 `sin(x²)`），不會給錯答案。

四個應用庫（各自一個 `lean_lib`，都建在 Sym 之上）：

| lib | 內容 | 入口範例 |
|---|---|---|
| `DE` | 微分方程：符號解（`solveQuadrature`、`solveLinear1`、`solveHomog2`）、RK4/Euler 數值解（`solveIVP`）、打靶法、相平面分類（`classify2D`） | `sci/sym/DE/Tests.lean` |
| `GR` | 微分幾何/廣義相對論：度量 `Metric`、克氏符號 `christoffel`、Ricci 張量 `ricci`、愛因斯坦張量 `einstein`、Schwarzschild 解 | `sci/sym/GR/Examples.lean`、`sci/sym/GR/Tests.lean` |
| `NM` | 牛頓力學：精確有理數運動學（`uniformPos`、`elastic1D`）、Euler–Lagrange 符號推導、RK4 積分 | `sci/sym/NM/Tests.lean` |
| `QM` | 量子力學：精確 Gaussian 複數、Pauli 代數、期望值、Rabi 振盪 | `sci/sym/QM/Tests.lean` |

例如 QM 的 Pauli 代數可以用 `#guard` 精確驗證（不符就編譯失敗）：

```lean
import QM
open QM QM.C
#guard mmul pauliX pauliY == mscale i pauliZ        -- σxσy = iσz
#guard expectation (basisKet 2 0) pauliZ == 1
```

```bash
lake build Sym DE GR NM QM
lake env lean sci/sym/Sym/Examples.lean
lake env lean sci/sym/Sym/SelfCheck.lean   # 每行應為 "OK..."
lake env lean sci/sym/DE/Tests.lean        # 每行應為 true（GR/NM/QM 同理）
```

已知限制節錄：積分的 `log` 結果不取絕對值（只在正區間嚴格成立）；因式分解只在有理數上進行；`equiv` 只做標準形式比較。完整清單見 `sci/sym/README.md`。

## 5. 小工具巡禮：ct、tex、crypto、gomoku

### ct：計算理論

有限狀態機、生成文法、圖靈機、Lambda calculus 的經典模型。可能不停機的計算用 `fuel` 限制步數，超過回傳 `none` 表示「未能判定」；隨機推導由 `seed` 決定、可重現。

```lean
import Ct
open Ct

#eval even0.accept "010".toList          -- true（接受偶數個 0 的 DFA）
#eval (anbn.gen (seed := 42)).map Grammar.show
#eval tmAnbncn.run "aabbcc"              -- some true（圖靈機判定 aⁿbⁿcⁿ）
```

`lake build Ct` 建置（`#eval` 範例會在建置時輸出）。`Ct.Lambda` 用 Lean 原生 `fun` 寫 Church encoding，以 `rfl` 驗證規約結果。

### tex：Lean 陳述 → LaTeX

把定理的**陳述**（不含證明）轉成 LaTeX，只依賴 Lean 核心、不需 Mathlib：

```lean
import Tex

theorem p (a b : Nat) : a + b = b + a := Nat.add_comm a b
#tex p
-- p
-- $$\forall a : \mathbb{N}, \forall b : \mathbb{N}, a + b = b + a$$
```

支援量詞、邏輯、比較、算術、列表、數對、條件式、λ 抽象等；無法辨識的表達式以 `\texttt{…}` 保留原始顯示。Mathlib 記號（`ℕ`、`ℝ`、`∑`）尚未支援。

```bash
lake build Tex
lake env lean util/tex/tests/Test3.lean   # 無輸出即全部通過（16 條陳述以 #guard_msgs 固定）
```

### crypto：雜湊與編碼

純 Lean 的 SHA-1、SHA-256/HMAC、Base64（web 套件用於 WebSocket 握手與 session 簽章）：

```lean
import Crypto

#eval Crypto.base64Encode "hello".toUTF8        -- "aGVsbG8="
#eval Crypto.base64UrlDecode "aGVsbG8"          -- some [104, 101, 108, 108, 111]
#eval (Crypto.sha256 "abc".toUTF8).size         -- 32
#eval (Crypto.sha1 "abc".toUTF8).size           -- 20
#eval (Crypto.hmacSha256 "key".toUTF8 "msg".toUTF8).size  -- 32
```

函式都在 `Crypto` 命名空間：`sha1`、`sha256`、`hmacSha256`、`base64Encode`、`base64UrlEncode`、`base64UrlDecode`，輸入輸出都是 `ByteArray`（解碼失敗回 `none`）。

### gomoku：五子棋

`ai/game/gomoku/` 是一個可玩的五子棋執行檔（16×16 棋盤，評估函數 + 深度 2 搜尋的電腦玩家）：

```bash
lake exe gomoku p c    # 人（黑 X）對電腦（白 O）
lake exe gomoku c c    # 電腦對電腦
lake exe gomoku p p    # 人對人
# 落子輸入 row col，座標 0-9 後接 A-F，例如：7 7 或 8 F
```

## 常用 API / 指令表

| 需求 | 寫法 |
|---|---|
| 規則推理 | `expert 名稱 where fact… rule… end` + `#query 名稱 文字` |
| 貝氏網路後驗 | `probexpert 名稱 where prior/causes/cpt/evidence… end` + `#prob` / `#post` / `#verify` |
| MCMC 抽樣 | `Mc.model do …` + `sample m { draws, tune, chains, seed }` + `tr.report` |
| 符號化簡/微積分 | `simplify`、`expand`、`diff "x" e`、`integrate "x" e`、`defIntegral`、`limit` |
| 解方程 | `solvePoly`、`solveLinear`、`solveSystem`、`factorPoly` |
| 微分方程 | `DE.solveHomog2`、`DE.solveIVP`、`DE.classify2D` |
| 相對論/力學/量子 | `GR.ricci`、`GR.einstein`、`NM.elastic1D`、`QM.mmul`、`QM.expectation` |
| 計算理論 | `Ct.even0.accept`、`Grammar.gen`、`TM.run` |
| LaTeX 輸出 | `#tex 定理名`、`Sym.toLaTeX` |
| 雜湊/編碼 | `Crypto.sha256`、`Crypto.hmacSha256`、`Crypto.base64Encode` |
| 五子棋 | `lake exe gomoku <p\|c> <p\|c>` |

## 練習

1. **家族推理**：在 Family 範例上加一條 `rule grandparent(X, Z) if parent(X, Y), parent(Y, Z)`，查詢 `grandparent(alice, Who)` 並讀推理追蹤。提示：追蹤裡的 `rule`/`fact` 編號對應宣告順序。
2. **警報網路變體**：把 Alarm 範例的 `evidence mary yes` 改成 `evidence mary no`，比較 `P(burglary | 證據)` 的變化，並用 `#verify Alarm` 確認兩種推理一致。提示：先驗很小（1/1000）是關鍵——證據要夠強才能拉高後驗。
3. **符號微積分**：用 sym 驗證 ∫₀² (3x²+1) dx = 10，並求 `x^4 - 5x^2 + 4` 的所有根。提示：`defIntegral "x" 0 2 (...)` 與 `solvePoly "x" (...)`，答案型別都是 `Option`/結果結構，印出來看。

## 下一步

- 上一章：[13 程式助理](13-agent.md)
- 下一章：[15 IR 後端](15-ir.md)——張量圖如何編譯到 CPU JIT 與 Apple MPS GPU
- 指令忘記時查 [附錄速查](appendix-cheatsheet.md)
