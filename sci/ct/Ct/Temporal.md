# Temporal.lean — 狀態轉移系統與 LTL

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
