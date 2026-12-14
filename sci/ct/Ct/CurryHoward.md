# CurryHoward.lean — 科里–霍華對應的形式化

> 對應程式：[`Ct/CurryHoward.lean`](Ct/CurryHoward.lean)
> （合併自 `curryhoward` 專案的 Core / Eval / Demo / SR / SRDemo 五檔）

## 1. 理論背景：命題即型別，證明即程式

科里–霍華對應（Curry–Howard correspondence）是數學與計算的深層同構，
源自 Curry（1934）觀察到的組合子對應，與 Howard（1969）的
自然演繹版本：

| 邏輯 | 程式 |
|---|---|
| 命題 $A$ | 型別 |
| $A$ 的證明 | 型別為 $A$ 的項（程式） |
| $A \to B$ | 函數型別 |
| modus ponens | 函數應用 |
| $A \land B$ | 積型別（pair） |
| $A \lor B$ | 和型別（sum） |
| $\top$ / $\bot$ | 單位型 / 空型 |
| 蘊含引入 $\frac{[A] \dots B}{A \to B}$ | $\lambda$ 抽象 |
| 蘊含消除 $\frac{A \to B \quad A}{B}$ | 函數應用 |

**直覺主義**的部分：證明必須「建構」出來——排中律沒有建構式，
所以不是定理。Lean 內建的 `Classical.em` 是後來加的公理
（`propext` + `choice`），本檔刻意不用。

## 2. 形式化的設計：三個歸納型別

### 2.1 命題 `Fm`

```lean
inductive Fm where
  | var (n : Nat) | tt | ff | conj (A B) | disj (A B) | imp (A B)
```

命題是語法樹：命題變數（de Bruijn 式的編號）、
$\top$ 、 $\bot$ 、 $\land$ 、 $\lor$ 、 $\to$ 。
上下文 `Ctx = List Fm`——假設的串列。

### 2.2 證明 `Prv Γ A`——證明是資料

```lean
inductive Prv : Ctx → Fm → Type where
  | ax (i) (h : Γ[i]? = some A) : Prv Γ A     -- 假設的使用
  | ttI : Prv Γ .tt
  | ffE : Prv Γ .ff → Prv Γ A                 -- 爆炸原理
  | conjI / conjE1 / conjE2                   -- ∧ 的 intro/elim
  | disjI1 / disjI2 / disjE                   -- ∨ 的 intro/elim
  | impI / impE                               -- → 的 intro/elim
```

**每條推論規則就是一個建構子**。`Prv` 的型別索引是
（上下文, 命題）——「在 Γ 下證明 A」的證明物件是普通的資料。
第三條規則 `disjE` 的兩個前提在**延伸的**上下文
`A :: Γ`、`B :: Γ` 中——消去 ∨ 時臨時假設左/右成立。

### 2.3 程式 `Tm` 與型別判斷 `HasType`

```lean
inductive Tm where
  | var | unit | abort | pair | fst | snd | inl | inr | caseOf | lam | app
```

λ 項用 **de Bruijn 索引**（變數以「離開幾層 λ」計數，
避免變數名捕獲問題）。`HasType Γ t A` 是型別判斷的歸納定義——
每個程式構造對應一條邏輯規則：

| 邏輯規則 | 程式構造 | 型別規則 |
|---|---|---|
| $\land$ I | `.pair s t` | 兩個型別判斷給一個積 |
| $\lor$ E | `.caseOf s l r` | 分情況消去 |
| $\to$ I | `.lam t` | 上下文延伸 |
| $\to$ E | `.app f a` | 函數應用 |

## 3. 對應的兩個方向：extract 與 erase

```mermaid
flowchart LR
    P["Prv Γ A<br/>（證明）"] -->|"extract"| T["Tm<br/>（程式）"]
    T -->|"erase"| P
    T -->|"HasType"| TT["型別正確性<br/>（HasType Γ t A）"]
```

**`extract`（證明抽取）**：把自然演繹證明機械地轉成 λ 項——
每條 intro 變 λ/pair/inl，每條 elim 變 app/proj/case。

**`erase`（型別抹除）**：反向——型別正確的程式就是一個證明。

兩個定理：

```lean
theorem extract_typed : (p : Prv Γ A) → HasType Γ (extract p) A
    -- 抽取出來的程式型別正確（證明 ⇒ 有效程式）

theorem extract_erase : (d : HasType Γ t A) → extract (erase d) = t
    -- 抹除後再抽取，得回原程式（roundtrip = 恆等）

theorem curry_howard (Γ : Ctx) (A : Fm) :
    Nonempty (Prv Γ A) ↔ ∃ t : Tm, Nonempty (HasType Γ t A)
    -- 可證 ⇔ 有型別正確的居住者
```

`curry_howard` 是整個對應的**命題層級總結**：可證性與
「存在型別正確的程式」等價。

## 4. 執行：證明抽出來的程式真的會跑

大步語意求值器 `eval`（燃料限制、環境用 de Bruijn 索引）：

```lean
def swapProof : Prv [] (.imp (.conj A B) (.conj B A)) :=
  .impI (.conjI (.conjE2 (.ax 0 rfl)) (.conjE1 (.ax 0 rfl)))

#eval eval 100 [] (.app (extract swapProof) (.pair .unit (.inl .unit)))
-- some (pair (inl unit) unit)  ← 數對被交換了！
```

從 $A \land B \to B \land A$ 的證明抽出的程式執行後，
數對的兩個分量確實交換——**證明不只在邏輯上正確，
還有可觀察的計算行為**。這就是「證明即程式」的字面意義。

`Demo.lean` 另外展示了 Prop 與 Type 的關鍵差異：

- Prop 層級的證明（`Or`）不可計算（無法抽出見證）
- Type 層級的對應（`Sum`、`Σ`）可以執行
- `#print axioms` 顯示：直覺主義證明零公理依賴、
  古典證明依賴 `Classical.choice`

## 5. Subject reduction：化簡保持型別

程式可以化簡（β 規約： $(\lambda x.\ e)\ a \rightsquigarrow e[a/x]$ ）。
**subject reduction** 定理說：化簡不會改變型別——
程式的行為變了（變快），但介面不變。

```mermaid
flowchart TD
    A["(λp. (snd p, fst p)) (unit, inl unit)<br/>型別 X → Y"] 
    -->|β| B["(snd arg, fst arg)<br/>仍是 Y"]
    -->|snd β| C["(inl unit, fst arg)<br/>仍是 Y"]
    -->|fst β| D["(inl unit, unit)<br/>仍是 Y"]
```

實作的三個部分：

- `liftT`/`substT`：de Bruijn 項的弱化與替換（含 caseOf/lam 的
  邊界 +1 處理）
- 弱化引理 `weak`：插入新假設後判斷仍成立；
  替換引理 `subst_gen`：代入後判斷仍成立——
  這兩個是 de Bruijn 表示法的經典簿記難點
- `Step` 化簡關係（β 與同餘規則）+ `subject_reduction` 定理：
  對 Step 的歸納，每條規則對應一次引理的應用

**公理依賴**：`subject_reduction` 依賴 `propext`、`Classical.choice`、
`Quot.sound`——命題與證明結構是構造性的，但替換引理的
`simp` 自動化引入了經典公理。完全消除需要把 `simp` 逐步
改寫為明確引理（README 註明的未竟事項）。

## 6. 尚未完成：量詞

$\forall \leftrightarrow \Pi$ 、 $\exists \leftrightarrow \Sigma$ 的
一階量詞擴充需要：

- 個體項的語法與替換（與命題層級的 de Bruijn 平行）
- `all`/`ex` 公式與 ∀I/∀E/∃I/∃E 規則（∃E 有 side condition：
  見證變數不能洩漏到結論）
- 程式：相依函數（Π 的 intro/elim）與相依對（Σ 的 intro/elim）
- 對應的 extract/erase 與 subject reduction

工作量與 subject reduction 相當——
量詞是**相依型別**（dependent types）的入口：
Lean 本身的 `Prop`/`Type` 階層就是往上走這一步的結果。

## 7. 與其他模組的關聯

```mermaid
flowchart TD
    L["Lambda.lean<br/>Lean 當 λ 宿主（Church encoding）"] <-->|"自製語法樹版"| CH["CurryHoward.lean<br/>Fm / Prv / Tm / HasType"]
    CH -->|"證明即程式的形式化"| T["Turing.lean<br/>可計算性"]
    CH -->|"Prop/Type 階層"| PE["07-peano.md / 09-groups.md<br/>（math 書的定理自製系列）"]
```

- **與 `Lambda.lean`**：本檔是 λ 演算的**語法樹形式化**
  （自製 Tm + 型別判斷 + 化簡關係 + 定理），
  Lambda.lean 是**宿主版**（直接用 Lean 的函數）
- **與 math 書**：`07-peano.md` 的 `MyNat`、`09-groups.md` 的
  `MyGroup` 是「用型別寫數學」的練習；
  本檔是「用型別寫**邏輯本身**」
- **與 `Turing.lean`**：可計算性的兩端——
  證明（λ 演算）與機器（圖靈機）由科里–霍華與
  Church–Turing 兩條對應連接

## 8. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| 自然演繹的規則 | `Prv` 的建構子 |
| 證明抽取 | `extract`（Prv → Tm） |
| 抽取正確性 | `extract_typed`（無 sorry） |
| roundtrip | `extract_erase`（抹除再抽取 = 恆等） |
| 可證 ⇔ 居住 | `curry_howard` |
| β 化簡 | `Step.beta` |
| subject reduction | `subject_reduction`（依賴三公理） |

## 9. 練習

1. 證明直覺主義的分配律： $(A \land (B \lor C)) \to ((A \land B) \lor (A \land C))$
   並用 `extract` 抽出程式、用 `eval` 執行
2. 為 `Step` 加上**完整化簡**函數（反覆套用直到正規形），
   並驗證 swap 範例的正規形是 `.pair (.inl .unit) .unit`
3. 證明 `erase` 與 `extract` 的另一個方向：
   `HasType Γ (extract (erase d)) A`（即 `extract_typed` 的對偶）
4. 嘗試消除 `subject_reduction` 的公理依賴（把 `subst_gen` 的
   `simp` 改為明確的 `getElem?` 引理）
