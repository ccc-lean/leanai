# StlcData.lean — 帶資料型別的 STLC 與型別安全

> 對應程式：[`Ct/StlcData.lean`](StlcData.lean)
> （在 `Ct/Stlc.lean` 的 `unit` / `arr` 之上，加入 `bool`、積、和）

## 1. 為什麼要加資料型別

`Ct.Stlc` 只涵蓋函式（`unit` 與 `arr`），足以展示 progress / preservation，
但真實語言還需要資料。本模組把 STLC 擴充成：

| 型別 | 建構子（introduction） | 消除子（elimination） |
|---|---|---|
| `unit` | `unit` | （無） |
| `bool` | `tru` / `fls` | `ite` |
| `arr A B` | `lam A t` | `app` |
| `prod A B` | `pair t u` | `fst` / `snd` |
| `sum A B` | `inl B t` / `inr A t` | `caseE s l r` |

`sum` 的消除子採「分支是函式」的形式：
`caseE s l r` 其中 `l : A → C`、`r : B → C`，化簡時把 payload 套進分支：

$$
\mathrm{case}\ (\mathrm{inl}\,v)\ l\ r \;\to\; l\,v
\qquad
\mathrm{case}\ (\mathrm{inr}\,v)\ l\ r \;\to\; r\,v
$$

這避免了 `case … of inl x => …` 需要額外綁定子的語法，讓 de Bruijn 索引維持單純。

## 2. 語意：call-by-value 小步歸約

```lean
inductive Value : Tm → Prop
  | unit | tru | fls
  | lam (A : Ty) (t : Tm)
  | pair (t u : Tm) : Value t → Value u → Value (.pair t u)
  | inl (B : Ty) (t : Tm) : Value t → Value (.inl B t)
  | inr (A : Ty) (t : Tm) : Value t → Value (.inr A t)
```

`Step` 除了 β 與同餘規則外，還有各資料型別的化簡：
`ite` 依條件選分支、`fst`/`snd` 投影 `pair`、`caseE` 依 `inl`/`inr` 分派。
所有子項都先求值到值（call-by-value），例如 `pair` 只有在兩分量都是值時才是值，
否則用 `pairL` / `pairR` 先化簡分量。

## 3. 型別安全

### 進展性（progress）

$$
\Gamma = [] \;\wedge\; \Gamma \vdash t : A
\;\Longrightarrow\; \mathrm{Value}(t) \;\vee\; \exists t'.\ t \to t'
$$

對型別判斷歸納。關鍵是各型別的**典型形式**：

| 型別 | 值必為何 | 引理 |
|---|---|---|
| `arr A B` | `lam A body` | `canonical_arr` |
| `bool` | `tru` 或 `fls` | `canonical_bool` |
| `prod A B` | `pair t u` | `canonical_prod` |
| `sum A B` | `inl _ t` 或 `inr _ t` | `canonical_sum` |

有了典型形式，`app` 遇到函式值就能 β、`ite` 遇到布林值就能選分支、
`fst`/`snd` 遇到 pair 就能投影、`caseE` 遇到 `inl`/`inr` 就能分派。

### 保持性（preservation / subject reduction）

$$
t \to t' \;\wedge\; \Gamma \vdash t : A \;\Longrightarrow\; \Gamma \vdash t' : A
$$

對 `Step` 歸納。β 情形用替換引理 `subst_typed`（搭配弱化 `shift_typed`）；
資料型別的情形都是「反推型別判斷、把歸納假設套到子項」。

## 4. 替換與弱化

de Bruijn 的移位 / 替換 `shift` / `subst` 對型別沒有影響，
所以 `shift_typed` / `subst_typed` 與 `Ct.Stlc` 的證明結構完全相同，
只是多了 `ite` / `pair` / `fst` / `snd` / `inl` / `inr` / `caseE` 的分支。

```mermaid
flowchart TD
    S["Step t t'"] -->|"對 Step 歸納"| B["β 情形"]
    B --> SUB["subst_typed<br/>（替換引理）"]
    SUB --> SH["shift_typed<br/>（弱化引理）"]
    S -->|"資料型別情形"| C["反推 HasTy<br/>套歸納假設"]
```

## 5. 與 `Ct.CurryHoward` 的關係

`Ct.CurryHoward` 也有積、和（`pair` / `inl` / `caseOf`），
但它是在 **命題邏輯** 下把證明當程式（`Type` 層級），證明的是 subject reduction。
本模組則是在 **資料層級**（`Prop` 的 `HasTy`）把 STLC 當語言，
同時證明 progress **與** preservation——也就是完整的型別安全。

## 6. 限制與延伸

- 只有 `unit` / `bool` / `arr` / `prod` / `sum`，沒有遞迴型別、`nat`、`fix`
- `sum` 的消除子要求分支是函式（`l : A → C`），而非帶綁定子的 `case`
- 沒有型別推演（`infer`）；`lam` 仍需型別標註
- System F 已另開 [`SystemF.md`](SystemF.md)（目前做到 progress）
- 未完成：System F 的 preservation、強正規化、參數性定理

## 練習

1. 加上 `nat`（`zero` / `succ` / `rec`）並重新證明 progress / preservation
2. 把 `caseE` 改成帶綁定子的形式，處理 de Bruijn 的上下文延伸
3. 為本模組補上 `infer` 的健全性與完備性
4. 加上 `let` 與 `letrec`，觀察型別安全是否需要額外條件
