# ProbExpert：機率式專家系統（貝氏網路 + 變數消去，Lean DSL）

## 結構

| 檔案 | 內容 |
|---|---|
| `model/pexpert/PExpert/ProbCore.lean` | 節點與 CPT、noisy-OR 展開、模型驗證、因子與變數消去、列舉（參考）、交叉驗證 |
| `model/pexpert/PExpert/ProbDSL.lean` | DSL 語法與 `macro_rules` 翻譯，含機率範圍的編譯期檢查 |
| `model/pexpert/PExpert/ProbDSLExamples.lean` | 範例：noisy-OR 醫療模型、經典警報網路 |
| `model/pexpert/PExpert/ProbLarge.lean` | 30 節點馬可夫鏈（僅變數消去）與 12 節點交叉驗證 |

## DSL 語法

```
probexpert 名稱 where
  prior     變數 機率                              -- 根變數的先驗
  causes    原因 -> 結果 機率                      -- noisy-OR 因果
  leak      變數 機率                              -- noisy-OR 的無因機率
  cpt       變數 : 機率                            -- 無父節點的 CPT 列
  cpt       變數 given 父 值, 父 值, ... : 機率    -- 任意 CPT 列
  evidence  變數 yes|no                            -- 證據
end

#prob   名稱 變數     -- 單一變數的後驗 P(變數 | 證據)
#post   名稱          -- 所有非證據變數的後驗
#verify 名稱          -- 變數消去與列舉的交叉驗證
```

- 同一變數的 `cpt` 列會合併成該節點的 CPT；父節點由 `given` 決定。
- 同時有 `cpt` 與 `causes` 的變數，以 `cpt` 為準。
- 機率寫成 `a/b`，例如 `99/100`，編譯期檢查範圍。

## 模型驗證

建模後會檢查：CPT 機率範圍、每個父節點取值組合恰好有一列、父節點已定義、證據變數已定義、網路為無循環的有向圖。錯誤會以訊息回報，不會給出錯誤的機率。

## 推理

- **變數消去**：每個節點的 CPT 視為因子，依「消去後產生的因子範圍最小」的規則選擇隱藏變數，逐一做因子乘積與求和消去。
- **列舉**：枚舉所有世界，作為參考實作，僅用於 `#verify`。

所有計算使用有理數，結果是精確值，附上小數近似。

## 建置與執行

```bash
lake build PExpert
lake env lean model/pexpert/PExpert/ProbDSLExamples.lean
lake env lean model/pexpert/PExpert/ProbLarge.lean
```

## 驗證

- 醫療模型與先前版本的精確結果一致（`112771/267466`）。
- 警報網路：`P(burglary | john, mary) = 592242590/2084100239 ≈ 0.2842`，與 Python 的獨立分數計算一致。
- 30 節點鏈的 `P(x30)`、`P(x30 | x0)`、`P(x0 | x30)` 與 Python 的精確計算一致。
- 12 節點網路的變數消去與列舉結果完全相等。

## 限制

- 變數皆為布林值，不支援多值變數。
- 消去順序採貪婪啟發式，最壞情況下的因子大小仍是指數的。
- 只支援單一查詢變數的邊際後驗，不支援 MAP（最可能解釋）與決策。
- 機率只能寫成分數，不支援小數字面值如 `0.8`。
- 沒有連續變數與參數學習。
