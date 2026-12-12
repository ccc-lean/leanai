# expert：Lean 專家系統（Datalog 風格）與 DSLExpert

## 結構

| 檔案 | 內容 |
|---|---|
| `model/expert/Expert/Core.lean` | 推理核心：項、文字、合一、後向鏈結、回溯、推理追蹤、詢問使用者 |
| `model/expert/Expert/DSL.lean` | DSLExpert 語法定義與 `macro_rules` 翻譯 |
| `model/expert/Expert/Examples.lean` | 以核心函式庫手寫的範例 |
| `model/expert/Expert/DSLExamples.lean` | 以 DSLExpert 撰寫的範例 |

## DSLExpert 語法

```
expert 名稱 where
  fact    述詞(參數, ...)
  rule    頭部 if 條件1, 條件2, ...
  ask     述詞1, 述詞2, ...
  answer  述詞(參數, ...) yes|no
end

#query 名稱 文字
```

- 大寫開頭的識別字是變數（`X`、`Who`），小寫開頭是常數（`alice`、`sam`）。
- `expert` 會展開成型別為 `Expert.KB` 的 `def`，因此可以在一般的 Lean 程式中使用。
- `#query` 會執行後向鏈結並顯示所有解與推理追蹤。
- 語法錯誤（例如 `answer` 的值不是 yes/no）會在編譯期回報。

## 建置與執行

```bash
lake build Expert
lake env lean model/expert/Expert/DSLExamples.lean
```

## 限制

- 關鍵字 `fact`、`rule`、`ask`、`answer`、`if`、`where`、`end` 不能作為述詞或常數名稱。
- 只支援 Datalog 風格：沒有 cut、否定、列表與算術。
- 詢問只針對地面文字；變數查詢不會詢問使用者。
- 同一結論可能因多條推導路徑而重複出現。
