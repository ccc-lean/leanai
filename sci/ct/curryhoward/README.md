# CH：Curry–Howard 對應（Lean 形式化）

Curry–Howard 對應說：**命題 ↔ 型別，證明 ↔ 程式**。本專案分成四個部分。

## 1. 形式化的對應（`CH/Core.lean`，無 `sorry`，只依賴 `propext`）

| 定義 | 內容 |
|---|---|
| `Fm` | 命題：變數、⊤、⊥、∧、∨、→ |
| `Prv Γ A : Type` | 直覺主義自然演繹；證明是資料 |
| `Tm` | 程式：de Bruijn 變數、單位、空類型消去、數對、和、λ、應用 |
| `HasType Γ t A : Type` | 型別判斷 |
| `extract`、`erase` | 證明 ↦ 程式、程式 ↦ 證明 |
| `extract_typed`、`extract_erase`、`curry_howard` | 抽取的程式型別正確；兩個方向互逆；可證 ⇔ 有居住者 |

## 2. 執行與示範（`CH/Eval.lean`、`CH/Demo.lean`）

- 求值器 `eval`（大步語意，燃料限制）。
- 從 A ∧ B → B ∧ A 的證明抽取程式，執行後數對被交換。
- Lean 原生示範：`Prop` 與 `Type` 的差異、`Σ` 與 `∃`、古典與直覺主義證明的公理依賴。

## 3. Subject reduction（`CH/SR.lean`、`CH/SRDemo.lean`）

- 項的弱化 `liftT`、替換 `substT`。
- 型別判斷的弱化 `weak` 與替換引理 `subst_gen`、`subst0`。
- 化簡關係 `Step`（β 規則與同餘規則，定義在 `Type` 中）。
- 定理 `subject_reduction`：`t ⟶ t'` 且 `Γ ⊢ t : A`，則 `Γ ⊢ t' : A`。
- 具體示範：`(λp. (snd p, fst p)) (unit, inl unit)` 逐步化簡到 `(inl unit, unit)`，每一步型別都是 `Y`。

**公理說明**：`subject_reduction` 依賴 `propext`、`Classical.choice`、`Quot.sound`。命題與證明結構是構造性的，但替換引理的部分證明使用了 `simp`，這些自動化步驟引入了經典公理。要完全消除，需要把 `subst_gen` 中的 `simp` 步驟逐一改寫為明確的引理。

## 4. 尚未完成：量詞

**一階量詞（∀ ↔ Π、∃ ↔ Σ）沒有完成。** 需要：

- 語法：個體項（de Bruijn 個體變數）、量詞公式 `all`/`ex`、個體層級的替換與弱化。
- 推理規則：∀I、∀E、∃I、∃E（∃E 需要對結論型別的side condition）。
- 程式：個體抽象與應用（Π 的 intro/elim），序對與投影（Σ 的 intro/elim）。
- 對應的 extract/erase、型別保持，以及個體層級的 subject reduction。

這個工作量與目前已完成的 subject reduction 相當，需要另外的檔案與多輪的證明迭代。

## 建置

```bash
lake build CH
lake env lean sci/ct/curryhoward/CH/Eval.lean     # 程式輸出與 #guard
lake env lean sci/ct/curryhoward/CH/Demo.lean     # 示範
lake env lean sci/ct/curryhoward/CH/SRDemo.lean   # subject reduction 示範
```

## 限制

- 只有命題邏輯與簡單型別；量詞未完成。
- subject reduction 只涵蓋命題層級的 λ 演算（β 與同餘規則），沒有證明強正規化或 Church–Rosser。
- 求值器以燃料限制，只示範兩個範例。
