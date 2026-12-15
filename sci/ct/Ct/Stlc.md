# PL.lean — 程式語言理論：STLC 型別安全與 LTL 驗證

> 對應程式：[`PL/STLC.lean`](PL/STLC.lean)（簡單型別 λ 演算：型別安全）、
> [`PL/Temporal.lean`](PL/Temporal.lean)（狀態轉移系統 + LTL）

## 1. 理論背景：型別安全的形式化

**Subject reduction**（保持性）與 **progress**（進展性）是
型別系統理論的兩個基石定理（Wright–Felleisen, 1994）：

- **進展性**：封閉良型項要不是值，要不能再歸約
  → 良型程式不會「卡住」（ stuck = 既不是值也不能走下一步 ）
- **保持性**：歸約保持型別
  → 良型程式歸約後仍是良型的

兩者合起來 = **型別安全**：良型程式永遠不會出錯。
這正是 Lean 本身的型別系統滿足的性質——
本檔在一個小型 λ 演算（STLC）上手動證明這兩件事。

## 2. STLC（簡單型別 λ 演算）

```lean
inductive Ty where
  | unit                     -- 單位型別
  | arr (A B : Ty)           -- 函式型別 A → B

inductive Tm where
  | var (i : Nat)            -- de Bruijn 索引
  | unit
  | lam (A : Ty) (t : Tm)    -- λ 需標註型別（無型別推論）
  | app (t u : Tm)
```

語意是 **call-by-value 小步歸約**（`Step`）：

$(\lambda x.\ t)\ v \to t[v/x] \qquad \text{（僅當 } v \text{ 是值）}$

## 3. 兩個基石定理

### 進展性（progress）

封閉良型項要不是值，要不能再歸約：

```lean
theorem progress {t : Tm} : HasTy [] t A →
    Value t ∨ (∃ t', Step t t')
```

證明結構：對型別判斷歸納。
`unit` 與 `lam` 是值（左邊）；
`app` 的兩個子項由歸納假設都是值或可走——
`app` 的型別必為 $\mathrm{arr}$ ，所以函數子項必為 lam（不可能為 unit），
因此 β 規約可走（右邊）。

### 保持性（preservation / subject reduction）

```lean
theorem preservation : HasTy Γ t A → Step t t' → HasTy Γ t' A
```

證明結構：對 `Step` 歸納。
β 情形需要**替換引理**（`subst_typed`）：
把一個型別正確的項代入另一個型別正確的項，結果仍型別正確。
替換引理又需要**弱化引理**（`shift_typed`）：
de Bruijn 索引的偏移不會破壞型別。

```mermaid
flowchart TD
    A["HasTy Γ t A<br/>Step t t'"] -->|"對 Step 歸納"| B["β 情形"]
    B --> C["subst_typed<br/>（替換引理）"]
    C --> D["shift_typed<br/>（弱化引理）"]
    A -->|"其他情形"| E["同餘規則<br/>直接套歸納假設"]
```

### 型別安全 = 進展 + 保持

```mermaid
flowchart LR
    P["progress<br/>不卡住"] + PR["preservation<br/>型別不變"] --> S["型別安全<br/>良型程式不會出錯"]
```

## 4. 型別推演演算法

`infer : Ctx → Tm → Option Ty`——從項**自動推導**型別：

```lean
def infer : Ctx → Tm → Option Ty
  | Γ, .var i => Γ[i]?
  | Γ, .unit => some .unit
  | Γ, .lam A t => (infer (A :: Γ) t).map (.arr A)
  | Γ, .app t u =>
      match infer Γ t with
      | some (.arr A B) =>
          match infer Γ u with
          | some a => if a == A then some B else none
          | none => none
      | _ => none
```

兩個定理：

- **健全性** `infer_sound`：推演得到的型別確實可以推導
- **完備性** `infer_complete`：可以推導的型別，推演演算法一定找得到

健全性 + 完備性 = 演算法與邏輯系統**恰好一致**——
不多不少，正是「正確的編譯器」的定義。

## 5. 延伸：資料型別

`Ct.Stlc` 只有 `unit` 與 `arr`。若需要 `bool`、積型別、和型別，
見 [`StlcData.md`](StlcData.md)：

- 型別：`bool`、`prod A B`、`sum A B`
- 項：`tru`/`fls`/`ite`、`pair`/`fst`/`snd`、`inl`/`inr`/`caseE`
- 定理：`progress` 與 `preservation`（型別安全），搭配各型別的典型形式引理
