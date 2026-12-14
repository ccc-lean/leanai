# CTL：分支時間邏輯的有限模型檢查（Lean，已證明正確性）

獨立的 Lean 專案，只依賴 Lean 核心（不需 Mathlib）。

## 內容

| 檔案 | 內容 |
|---|---|
| `CTL/Check.lean` | 有限 Kripke 結構 `FinKS`、CTL 公式 `Formula`、模型檢查器 `sat`、不動點迭代 `egIter`、`euIter`、計數式的穩定性引理 `exists_stable` |
| `CTL/Correct.lean` | 迭代穩定性 `egIter_fix`、`euIter_fix`；`eg_correct`、`eu_correct`；主要定理 `sat_iff` |
| `CTL/Tests.lean` | 小模型上的 `#guard` 測試與公理檢查 |

### 公式與語意

- 原始運算子：原子命題、⊤、⊥、¬、∧、∨、EX、EG、EU。
- 語意 `Holds K f s` 以無限路徑定義：
  - `EX f`：存在後繼 t 使 `f` 在 t 成立。
  - `EG f`：存在從 s 出發的無限路徑，每一步都滿足 `f`。
  - `EU f g`：存在從 s 出發的無限路徑，某一步滿足 `g`，之前每步都滿足 `f`。
- 其餘 CTL 運算子為導出：`EF f = EU tt f`，`AX f = ¬EX¬f`，`AG f = ¬EF¬f`，`AF f = ¬EG¬f`，`AU` 等可類似導出。

### 模型檢查器

- `sat K f : S → Bool` 對公式做遞迴，回傳滿足 `f` 的狀態。
- `EG` 用最大不動點：從 `P` 開始迭代 `P_{k+1}(s) = P(s) ∧ ∃ 後繼 ∈ P_k`。
- `EU` 用最小不動點：從 `∅` 開始迭代 `U_{k+1}(s) = Q(s) ∨ (P(s) ∧ ∃ 後繼 ∈ U_k)`。
- 迭代次數取 `|univ| + 1`。

## 定理

**`sat_iff`**：`sat K f s = true ↔ Holds K f s`，對所有公式與狀態成立。

證明的主要步驟：

1. **穩定性**：迭代序列是單調的，每一步若沒有變化，就會計數嚴格下降。因此在 `|univ|` 步之內必有一步不變，之後全部相同（`exists_stable`、`persist`）。
2. **EG**：不動點滿足 `P(s) ∧ ∃後繼`，據此用「選取後繼」（`Classical.choose`）建構無限路徑；反方向用迭代步數的歸納。
3. **EU**：正方向用迭代步數的歸納，從後繼的路徑前接起點構造路徑（`prepend`）；反方向對路徑長度歸納，再用不動點回推到起點。

## 建置與測試

```bash
lake build CTL
lake env lean CTL/Tests.lean    # 無錯誤即全部通過
```

## 公理依賴

`sat_iff` 依賴 `propext`、`Classical.choice`、`Quot.sound`。`Classical.choice` 來自路徑構造中的選取函式（選出一個後繼），這在數學上是標準做法；論證本身不依賴排中律的其他用途。

## 限制

- 模型必須是有限的，並且每個狀態至少有一個後繼（`total`）；沒有後繼的狀態需要先加上自迴圈。
- 語意採用無限路徑，因此沒有公平性（fairness）約束。
- 狀態列表 `univ` 必須列舉所有狀態（以 `hall` 保證）。
- 原子命題是布林函數，不支援帶參數的命題。
- 只有小模型測試，沒有與其他模型檢查器的比對，也沒有效能優化（迭代的成本是 O(|univ|² · |公式|)）。
- 沒有 LTL 到 CTL 的轉換，也沒有反例（counterexample）的產生。
