import Tensor
import Ct

/-!
# 第十二章：終章——生態與實戰

- 前一章：[11-proofs.lean](11-proofs.lean)
- 執行：`lake env lean doc/book/code/12-next.lean`
  （本章匯入 leanai 的 Tensor、Ct，展示「學完語言之後去哪」）

到第十一章為止，Lean 語言的核心已經齊備。這一章回答三個問題：
程式怎麼組織成專案？標準函式庫還有什麼？接下來往哪裡走？
-/

/-! ## 1. 專案組織：lake 與模組

一個 Lean 專案 = 一個 `lakefile.lean` + 一堆模組檔案。
leanai 本身的組織方式（節錄自 lakefile.lean）：

```lean
package leanai where
  version := v!"1.9.0"

lean_lib Tensor where srcDir := "sci/tensor"  -- 一個子領域一個 lib
lean_lib Ct where srcDir := "sci/ct"
lean_exe leanrepl where
  root := `examples.LeanRepl                  -- 執行檔
  srcDir := "util/cli"
```

慣例：

- `lean_lib X`：函式庫，根模組是 `X.lean`，子模組放 `X/` 資料夾
- `lean_exe x`：執行檔，`root` 指向含 `def main` 的模組
- `lake build X` 建單一目標、`lake build` 全部建
- 檔案開頭 `import X.Y` 取用其他模組——你已經在本書各章用過
  `import Std.Data.HashMap`；本章開頭則 import 了專案內的模組

## 2. 標準函式庫速覽

這本書用到的都來自 Lean 內建（Init）與 Std：

| 模組 | 內容 |
|---|---|
| `Init`（自動匯入） | 基本型別、List/Array/Option、do、class、IO、戰術 |
| `Std.Data.HashMap` | 雜湊表 |
| `Lean.*` | Lean 自己的前端 API（leanrepl 就是用它寫的） |

更外圈則是社群生態：**Mathlib**（數千條數學定理與重型戰術）、
各種應用框架。leanai 就是在這個生態上構建的領域套件集。
-/

/-! ## 3. 實戰：用本書學的語言讀 leanai

第十一章的證明與第八章的型別類別，在 leanai 裡隨處可見。
先用 Tensor 做點矩陣計算——語法全部是本書教過的： -/

#eval (Tensor.NDArray.ofList2D [[1, 2], [3, 4]]).toOption.get!
#eval (Tensor.NDArray.eye 3).shape
#eval Tensor.NDArray.linspace 0.0 1.0 5

/-! `ofList2D` 回傳 `Option`——所以用 `.toOption.get!` 拆開；
`shape` 是 `Array Nat`。第 2、5、9 章的知識全部派上用場。

再看 Ct 的 NP-完全框架（第八章型別類別風格的 API 設計）： -/

#check Ct.SAT
#check Ct.NPProblem
#check Ct.PolyRed

def satEx : Ct.CNF := [[(0, false), (1, false)], [(0, true), (2, false)]]

#eval Ct.SAT.isYes satEx -- 這個公式可滿足嗎？
#eval match Ct.SAT.solve satEx with
  | some w => s!"找到見證：{w}"
  | none => "不可滿足"

/-! `NPProblem` 是 structure、`isYes`/`solve` 是它的方法、
見證是 `Array Bool`——全部都是你熟悉的概念。

## 4. 學習路線圖

```
本書（語言基礎）
   │
   ├─ 《Theorem Proving in Lean 4》  官方證明教程（免費）
   ├─ 《Functional Programming in Lean》 官方函式教程（免費）
   ├─ Mathlib                         數學函式庫（含數學文檔）
   │
   └─ leanai 各模組實戰（doc/tutorial/ 系列）
        ├─ 01-tensor    張量與線性代數
        ├─ 02-dataframe 資料表處理
        ├─ 03-rstat     統計與繪圖
        ├─ 04-ml        機器學習
        ├─ 05-nn        神經網路
        ├─ 08-web-html  網頁
        └─ 09-db        資料庫
```

## 5. 本書知識地圖（總複習）

| 章 | 主題 | 關鍵字 |
|---|---|---|
| 01 | REPL 入門 | leanrepl、#eval、#check |
| 02 | 型別系統 | Nat/Int/Float、Option、Type/Prop |
| 03 | 函數 | currying、泛型、map/filter/foldl、管線 |
| 04 | 遞迴 | 模式匹配、mutual、fuel |
| 05 | 資料結構 | List/Array/Except/String/HashMap |
| 06 | do 記法 | let mut、for/while、break/continue |
| 07 | 自訂型別 | structure/inductive、deriving、namespace |
| 08 | 型別類別 | class/instance、運算子重載、Functor |
| 09 | Monad | pure/bind、Option/Except/StateT、do 本質 |
| 10 | IO | 檔案、try/catch、main |
| 11 | 證明 | rfl、simp、omega、induction |

## 6. 最後的練習

試著不查資料，寫出這個函數（答案就在下面的 #eval）：

1. `myReverse : List α → List α`（不准用內建 reverse）
2. `myZip : List α → List β → List (α × β)`（截到短的為止）
3. 用 do 風格重寫 `myReverse`
-/

def myReverse {α : Type} : List α → List α
  | [] => []
  | x :: xs => myReverse xs ++ [x]

def myZip {α β : Type} : List α → List β → List (α × β)
  | [], _ => []
  | _, [] => []
  | x :: xs, y :: ys => (x, y) :: myZip xs ys

def myReverseDo {α : Type} (xs : List α) : List α := Id.run do
  let mut acc : List α := []
  for x in xs do
    acc := x :: acc
  return acc

#eval myReverse [1, 2, 3]
#eval myZip [1, 2, 3] ["一", "二"]
#eval myReverseDo [1, 2, 3] == myReverse [1, 2, 3]

/-! 全書完。歡迎來到 Lean 的世界——
從這裡開始，每一行你寫下的程式碼，編譯器都替你證明過了。 -/
