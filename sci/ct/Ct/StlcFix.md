# StlcFix.lean — STLC 加 `let` 與一般遞迴 `fix`

> 對應程式：[`Ct/StlcFix.lean`](StlcFix.lean)
> （在 `Ct.Stlc.lean` 的 `unit` / `arr` 之上，加入 `let` 與 `fix`）

## 1. 動機

`Ct.Stlc` / `Ct.StlcData` 的語言都是**正規化**的：每個良型項都會停。
真實語言需要一般遞迴（迴圈、遞迴函式），本模組加入：

| 建構子 | 語法 | 化簡 |
|---|---|---|
| `letE A t u` | `let x:A = t in u` | `let x:A = v in u → u[x:=v]`（先求值 `t`） |
| `fix t` | `fix t` | `fix v → v (fix v)` |

`fix` 讓語言**不再**正規化，但型別安全依然成立。這個模組的價值在於
把「型別安全」與「終止」清楚地分開：**有型 ≠ 會停**。

## 2. 語意：call-by-value

```lean
inductive Value : Tm → Prop
  | unit
  | lam (A : Ty) (t : Tm)        -- let 的綁定項要化簡到值

inductive Step : Tm → Tm → Prop
  | beta (A t v) : Value v → Step (.app (.lam A t) v) (subst 0 v t)
  | appL ; appR
  | letVal (A t u) : Value t → Step (.letE A t u) (subst 0 t u)
  | letCong (A u) : Step t t' → Step (.letE A t u) (.letE A t' u)
  | fixStep (v) : Value v → Step (.fix v) (.app v (.fix v))
  | fixCong : Step t t' → Step (.fix t) (.fix t')
```

`fix v` **不是值**：它一定會展開。因此 `Value` 只有 `unit` 與 `lam`。

## 3. 型別判斷

```lean
inductive HasTy : Ctx → Tm → Ty → Prop
  | var ; unit ; lam ; app
  | letE : HasTy Γ t A → HasTy (A :: Γ) u B → HasTy Γ (.letE A t u) B
  | fix  : HasTy Γ t (.arr A A) → HasTy Γ (.fix t) A
```

`fix` 的規則是「不動點」形式：只要 `t : A → A`，則 `fix t : A`。
這與 `let` 一樣只用到既有的 `arr`，不需要新的型別。

## 4. 型別安全

### 進展性（progress）

$$
\Gamma = [] \;\wedge\; \Gamma \vdash t : A
\;\Longrightarrow\; \mathrm{Value}(t) \;\vee\; \exists t'.\ t \to t'
$$

新增的關鍵情形：

* `letE A t u`：若 `t` 是值就 `letVal`，否則 `letCong`
* `fix t`：若 `t` 是值，典型形式 `canonical_arr` 說 `t = lam A' b`，
  於是 `fixStep` 展開成 `(lam A' b) (fix t)`；否則 `fixCong`

注意 `fix t` 永遠不是值，所以它總能走一步（除非內部的 `t` 也卡住，
但那由歸納假設處理）。

### 保持性（preservation / subject reduction）

$$
t \to t' \;\wedge\; \Gamma \vdash t : A \;\Longrightarrow\; \Gamma \vdash t' : A
$$

* `letVal`：用替換引理 `subst0`
* `fixStep`：`fix v : A` 來自 `v : A → A`；化簡成 `v (fix v)` 時，
  `v : A → A` 加上**同一個** `fix v : A`，用 `HasTy.app` 組合即可。
  這裡不需歸納假設——因為 `fix` 的型別規則是自足的不動點規則。
* `fixCong` / `letCong`：把歸納假設套到子項。

## 5. 良型但發散：`fix (λx.x)`

```mermaid
flowchart LR
    L["loop = fix (λx.x)"] -->|"fixStep"| A["(λx.x) loop"]
    A -->|"appR（先化簡參數）"| B["(λx.x) ((λx.x) loop)"]
    B -->|"appR"| C["⋯ 越來越長"]
```

`loop : unit` 是良型的，但它**不會停**。因為語意是 call-by-value，
`(λx.x) loop` 必須先求值參數 `loop`，於是又不斷展開。這正是
「型別安全」保不了的事：型別只保證**不會卡住**（progress），
不保證**會停**（termination / normalization）。

在 Lean 中：

```lean
def loop : Tm := .fix (.lam .unit (.var 0))
theorem loop_typed : HasTy [] loop .unit        -- 良型
theorem loop_step1 : Step loop (.app (.lam .unit (.var 0)) loop)
theorem loop_step2 : Step (.app (.lam .unit (.var 0)) loop) (⋯ 更大 ⋯)
```

## 6. 與其他模組的關係

- **`Ct.Stlc` / `Ct.StlcData`**：那些語言是正規化的；本模組示範放寬
  終止性後，型別安全仍可保留。
- **`Ct.SystemF`**：同樣是型別系統擴充，但方向是多型；本模組是遞迴。
- **強正規化**：`fix` 的存在使強正規化**不可能**成立——`loop` 就是反例。
  因此若要研究正規化，必須移除 `fix`（見 `Ct.Stlc`）。

```mermaid
flowchart TD
    STLC["Stlc.lean<br/>正規化（無 fix）"] -->|"加資料型別"| D["StlcData.lean"]
    STLC -->|"加 let / fix"| F["StlcFix.lean<br/>型別安全但不正規化"]
    STLC -->|"加多型"| SF["SystemF.lean<br/>progress（第 1 版）"]
```

## 7. 限制與延伸

- `fix` 只有一種（term-level）；沒有 mutual recursion
- `letrec`、`let` 的多重綁定未實作
- 沒有型別推演（`infer`）；`lam`、`letE` 仍需型別標註
- 未做：操作語意（big-step）對應、程式邏輯（Hoare logic）

## 練習

1. 把 `let` 改成對 `t` 不做求值（call-by-name），`Step` 與證明如何改變？
2. 加入 `letrec`（遞迴的 `let`）並證明型別安全
3. 證明 `fix (λx. x)` 與 `fix (λx. x x)` 的型別差異
4. 定義 big-step 語意並證明它與小步語意的一致性（對會停的項）
