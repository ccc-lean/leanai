# SystemF.lean — explicit System F 與型別安全（進展性）

> 對應程式：[`Ct/SystemF.lean`](SystemF.lean)
> （在 `Ct.Stlc.lean` 的 `unit` / `arr` 之上，加入型別抽象與型別套用）

## 1. 為什麼要 System F

`Ct.Stlc` / `Ct.StlcData` 只有單型（monomorphic）λ 演算：`λx:A. x`
只能作用在單一型別上。**System F**（Girard / Reynolds 的顯式多型 λ 演算）
加入型別量化，讓同一個項能作用在多個型別上：

$$
\Lambda\alpha.\ \lambda x{:}\alpha.\ x \;:\; \forall\alpha.\ \alpha \to \alpha
$$

| 語法 | 意義 |
|---|---|
| `tlam t`（`Λα. t`） | 型別抽象；**是值** |
| `tapp t B`（`t [B]`） | 把型別 `B` 套用到多型項 `t` |
| `all A`（`∀α. A`） | 型別量化 |

## 2. de Bruijn 表示

型別變數 `Ty.var n` 用 de Bruijn 索引。型別判斷帶一個型別深度 `Δ`
（作用中的型別變數個數）：

```lean
inductive HasTy : Nat → Ctx → Tm → Ty → Prop
  | var  : Γ[i]? = some A → HasTy Δ Γ (.var i) A
  | lam  : HasTy Δ (A :: Γ) t B → HasTy Δ Γ (.lam A t) (.arr A B)
  | app  : HasTy Δ Γ t (.arr A B) → HasTy Δ Γ u A → HasTy Δ Γ (.app t u) B
  | tlam : HasTy (Δ+1) (Γ.map (shiftTy 0)) t A → HasTy Δ Γ (.tlam t) (.all A)
  | tapp : HasTy Δ Γ t (.all A) → HasTy Δ Γ (.tapp t B) (substTy 0 B A)
```

關鍵在 `tlam`：進入型別抽象時

* 型別深度 `Δ` 加一（新增一個作用中的型別變數）
* 環境中的型別全部 `shiftTy 0`（自由型別變數讓位給新的索引 0）

`tapp` 的結果型別是把 `all A` 的 `A` 用 `substTy 0 B` 代入 `∀` 所綁的變數。

## 3. 語意：call-by-value 小步歸約

```lean
inductive Value : Tm → Prop
  | unit
  | lam (A : Ty) (t : Tm)
  | tlam (t : Tm)            -- 型別抽象是值

inductive Step : Tm → Tm → Prop
  | beta (A t v) : Value v → Step (.app (.lam A t) v) (subst 0 v t)
  | appL ; appR
  | tappBeta (t B) : Step (.tapp (.tlam t) B) (substTyTm 0 B t)
  | tappCong (B) : Step t t' → Step (.tapp t B) (.tapp t' B)
```

型別套用只有在遇到 `tlam`（值）時才化簡，否則用 `tappCong` 化簡被套用的項。
`substTyTm 0 B t` 把 `t` 中所有型別註解裡的變數 0 換成 `B`。

## 4. 典型形式與進展性（本版重點）

進展性 **不需要** 型別替換引理：

$$
\Delta = 0 \;\wedge\; \Gamma = [] \;\wedge\; \Gamma \vdash t : A
\;\Longrightarrow\; \mathrm{Value}(t) \;\vee\; \exists t'.\ t \to t'
$$

原因是 `tapp` 的化簡只在被套用項是值時觸發，而值得由典型形式直接判別：

| 型別 | 值必為何 | 引理 |
|---|---|---|
| `arr A B` | `lam A body` | `canonical_arr` |
| `all A` | `tlam body` | `canonical_all` |

`progress_gen` 對型別判斷歸納：

```mermaid
flowchart TD
    T["tapp t B"] --> IH["對 t 用歸納假設"]
    IH -->|"t 會走一步"| C["tappCong"]
    IH -->|"t 是值"| CF["canonical_all：t = tlam body"]
    CF --> BETA["tappBeta：→ substTyTm 0 B body"]
```

因為 `tlam` **是值**，`canonical_all` 幾乎是定義展開，`tappBeta` 立即適用。

## 5. 為何保持性留到第 2 版

保持性（preservation）在 `tappBeta` 情形需要**型別替換引理**：

$$
\Gamma \vdash t : A \;\Longrightarrow\;
\Gamma \vdash \mathrm{substTyTm}(0, B, t) : \mathrm{substTy}(0, B, A).
$$

證明它需要

* 型別層的 renaming / substitution lemma（`shiftTy` 與 `substTy` 的交互）
* 項層 `substTyTm` 與 `shiftTy` 交換的 composition 引理（處理 `tlam` / `lam` 進入時 `Δ+1`）

這些留待第 2 版；本版先確立語法、型別系統與進展性。

## 6. 示範：多型恆等函式

```lean
def idPoly : Tm := .tlam (.lam (.var 0) (.var 0))
-- idPoly : ∀α. α → α
-- tapp idPoly unit : unit → unit
-- Step：→ λx:unit. x
```

`idPoly_typed`、`idAtUnit_typed`、`idAtUnit_step` 在檔中皆以 `#check`／定理驗證。

## 7. 限制與延伸

- 本版只證明 **progress**；preservation 待第 2 版（需型別替換引理）
- 沒有 `fix`、遞迴型別、`nat`
- 沒有型別推演；`lam` 仍需型別標註
- 未做：parametricity（參數性定理）、強正規化

## 練習

1. 證明型別層的 `shiftTy`／`substTy` 交換引理
2. 完成 `substTyTm 0 B t` 的保持性，補上第 2 版的 `preservation`
3. 加入 `pack` / `unpack`（existential type，`∃α. A`）
4. 探討 `tapp` 的值形式：若採用 call-by-name，`Value` 與 `Step` 如何改變？
