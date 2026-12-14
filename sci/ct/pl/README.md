# PL：程式語言理論與形式化驗證（Lean）

獨立的 Lean 專案，只依賴 Lean 核心（不需 Mathlib）。

## 內容

### 1. 簡單型別 λ 演算（`PL/STLC.lean`）

- 語法：de Bruijn 索引，型別為單位與函式型別。
- 操作語意：call-by-value 小步歸約 `Step`。
- 型別判斷 `HasTy`，弱化與替換引理 `shift_typed`、`subst_typed`。
- **進展性** `progress`：封閉良型項要不是值，要不能再歸約。
- **保持性** `preservation`（Subject reduction）：歸約保持型別。
- **型別推演演算法** `infer`（標註型 λ）：
  - **健全性** `infer_sound`：推演得到的型別確實可以推導。
  - **完備性** `infer_complete`：可以推導的型別，推演演算法一定找得到。

### 2. 狀態轉移系統與 LTL（`PL/Temporal.lean`）

- `Kripke S`：初始狀態與轉移關係；`Reach`：可達狀態；`IsPath`：執行路徑。
- LTL 公式 `LTL S` 與語意 `Sat`（原子、布林運算、X、U），導出 F、G。
- `sat_always`：G f 成立 ⇔ 之後每一步 f 都成立。
- **不變式安全性** `invariant_holds`、`safety_of_invariant`：歸納不變式在所有路徑上成立，因此 G inv 成立。
- **例子** `mutex`：兩個行程的互斥協定，`mutex_safe` 證明兩者不會同時進入臨界區。

### 3. 測試（`PL/Tests.lean`）

- 型別推演在具體項上的結果。
- 一步歸約後的保持性示範。
- 主要定理的公理依賴檢查。

## 建置與測試

```bash
lake build PL
lake env lean PL/Tests.lean    # 無錯誤即全部通過，並列出公理依賴
```

## 公理依賴

| 定理 | 依賴 |
|---|---|
| `progress`、`infer_complete` | `propext` |
| `infer_sound` | `propext`、`Quot.sound` |
| `preservation`、`safety_of_invariant`、`mutex_safe` | `propext`、`Classical.choice`、`Quot.sound` |

`Classical.choice` 來自證明中使用的 `simp` 與 `omega` 之類的自動化步驟，論證本身沒有用到排中律。要完全構造化，需要把這些步驟改寫為明確的引理。

## 未完成的部分

以下主題在計畫中提到，但這次沒有完成，因為它們的工作量遠超過「容易實作」的範圍：

- **System F**：型別抽象與型別應用的語法與型別安全。型別安全需要型別層級的替換引理，這是一個獨立的大工程。
- **強正規化**：需要邏輯關係（Candidates of Reducibility）的證明。
- **參數性定理（Free theorems）**：需要二元邏輯關係。
- **CTL**：分支時間邏輯的語意與在有限狀態系統上的模型檢查。這個在技術上可行，但這次沒有實作。
- **Curry–Howard 的量詞版本**：見 `curryhoward` 專案的說明。

## 限制

- STLC 只有單位型別與函式型別，沒有積、和、遞迴。
- 型別推演要求 λ 有型別標註，沒有型別推論（HM）。
- LTL 的語意是在無限路徑上定義的，沒有有限路徑或 Büchi 自動機。
- 互斥協定的例子是手寫的，沒有自動的模型檢查器。
