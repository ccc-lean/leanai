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

## 5. LTL 與互斥協定驗證（Temporal.lean）

**LTL**（Linear Temporal Logic）沿**單一路徑**量化時間
（CTL 在分支時間上量化，見 `CTL.md`）：

| 運算子 | 語意 |
|---|---|
| $\mathrm{X}\ f$ | 下一步滿足 f |
| $f\ \mathrm{U}\ g$ | f 成立直到 g 成立 |

導出： $\mathrm{F} = \top\ \mathrm{U}\ \cdot$ （最終）、
$\mathrm{G} = \neg\mathrm{F}\neg$ （全域）。

### 歸納不變式與安全性

**安全性**（safety）：「壞事永不發生」= $G\ \mathrm{inv}$ 。
證明的關鍵是**歸納不變式**：一個比安全性更強的條件，
滿足 (1) 初始成立、(2) 歸納封閉（若成立則走一步後仍成立）。
由歸納法，它在所有可達狀態上成立。

### 互斥協定的形式化驗證

```lean
theorem mutex_safe : ∀ tr, IsPath mutex tr →
    ¬ (tr 0 = Critical ∧ tr 1 = Critical)  -- 簡化形式
```

兩個行程共用一個資源；每個行程有 idle / trying / critical 三態；
互斥性質「不會同時進入臨界區」由歸納不變式保證——
這是**模型檢查**在實務上驗證的目標性質（對照 `CTL.md` 的自動版）。

## 6. 與其他模組的關聯

```mermaid
flowchart TD
    STLC["PL/STLC.lean<br/>型別安全（手動證明）"] <-->|"Lean 本身的型別系統<br/>就是 STLC + 更多"| Lean["Lean 4"]
    STLC -->|"de Bruijn / HasType / subst"| CH["Ct/CurryHoward.lean<br/>命題邏輯版"]
    TL["PL/Temporal.lean<br/>LTL + 歸納不變式"] <-->|"CTL vs LTL"| CTL["ctl/CTL/Check.lean<br/>CTL 模型檢查"]
    TL -->|"狀態轉移系統"| F["Ct/Fsm.lean<br/>有限狀態機"]
```

- **與 `Ct/CurryHoward.lean`**：兩個都做 subject reduction——
  CurryHoward 在命題邏輯（Prop 層級），STLC 在資料層級（Type）
  ——兩者由科里–霍華對應連接
- **與 `ctl/CTL/Check.lean`**：CTL 是分支時間的**自動**模型檢查；
  LTL 的歸納不變式是**手動**的不變式驗證——兩種形式化驗證的方法論
- **與 `Ct/Fsm.lean`**：Kripke 結構 = 標記轉移系統——
  Fsm 的「接受字串」擴展為 LTL 的「接受無限路徑」

## 7. 公理依賴

| 定理 | 依賴 |
|---|---|
| `progress`、`infer_complete` | `propext` |
| `infer_sound` | `propext`、`Quot.sound` |
| `preservation`、`safety_of_invariant`、`mutex_safe` | `propext`、`Classical.choice`、`Quot.sound` |

`Classical.choice` 來自 `simp`/`omega` 自動化步驟——
論證本身沒有用到排中律。

## 8. 限制與延伸

- STLC 只有 unit 與 arr，沒有積、和、遞迴
- 型別推演要求 λ 有型別標註（無 HM 型別推論）
- LTL 語意在無限路徑上，無 Büchi 自動機
- 未完成：System F、強正規化、參數性定理（free theorems）

## 練習

1. 加上 `Bool` 型別與 `if` 項，重新證明 progress/preservation
2. 證明強進展：歸約序列必然在有限步內到達值（STLC 強正規化）
3. 寫一個 3 行程的互斥協定並驗證安全性
4. 把 `infer` 擴展為 Hindley–Milner 型別推論（需要合一演算法）
