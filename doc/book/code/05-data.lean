import Std.Data.HashMap

/-!
# 第五章：內建資料結構

- 前一章：[04-recursion.lean](04-recursion.lean)
- 執行：`lake env lean doc/book/code/05-data.lean`

這一章把最常用的資料結構操作一次過齊：
List、Array、Tuple、Option、Except、String，最後加上 HashMap
（需要 `import Std.Data.HashMap`，就是本檔案第一行；import 必須
放在檔案最開頭，連模組說明都要排在它後面）。
-/

/-! ## 1. List：函式語言的主力

不可變單向串列。建構用 `[...]`，頭尾用 `::`，串接用 `++`。 -/

def xs := [10, 20, 30, 40, 50]

#eval xs.length
#eval xs.head? -- 頭；`?` 結尾表示「可能沒有」→ Option
#eval xs.getLast? -- 尾
#eval xs.take 2 -- 前 2 個
#eval xs.drop 2 -- 去掉前 2 個
#eval xs.reverse
#eval xs[0]! -- 取第 i 項；`!` 表示「越界就 panic」
#eval xs[0]? -- 取第 i 項；`?` 表示「越界給 none」
#eval xs.contains 30
#eval xs.idxOf 30 -- 第一次出現的位置
#eval [1, 2] ++ [3, 4] -- 串接
#eval 0 :: [1, 2, 3] -- 頭插（建構語法）
#eval [1, 2, 3].sum
#eval [3, 1, 2].min? -- 最小值（空串列時 none）
#eval [3, 1, 2].max? -- 最大值
#eval List.range 5 -- [0, 1, 2, 3, 4]

/-! ## 2. Array：效能導向的陣列

語法 `#[...]`。操作與 List 幾乎對應，但記憶體布局連續、隨機存取快。
實務上：小資料用 List 好寫，大資料用 Array 快。 -/

def ys := #[3, 1, 2]

#eval ys.size
#eval ys[0]!
#eval ys.push 4 -- 尾加
#eval ys.reverse
#eval #[3, 1, 2].qsort (· < ·) -- 原地排序語意，回傳新陣列
#eval ys.toList -- Array ↔ List 互轉
#eval [1, 2, 3].toArray
#eval ys.map (· * 10)

/-! ## 3. Tuple：異質成對

`(a, b)` 型別是 `α × β`。兩個以上就巢狀：`(a, b, c)` 其實是
`(a, (b, c))`。 -/

#eval (1, "一", 3.0).1
#eval (1, "一", 3.0).2.1
#eval [("Alice", 90), ("Bob", 85)].foldl (fun acc p => acc + p.2) 0

/-! ## 4. Option：可能有值

`some x` / `none`。鏈式安全存取靠 `map`/`bind`/`getD`： -/

#eval (some 5).map (· + 1)
#eval (none : Option Nat).map (· + 1)
#eval "42".toNat? -- 解析失敗給 none，不丟例外
#eval "4x2".toNat?
#eval [1, 2, 3].find? (· > 1) -- 找第一個符合的
#eval [1, 2, 3].find? (· > 9)

/-! ## 5. Except：可能失敗，但帶著錯誤訊息

`Except ε α`：`.ok x` 或 `.error e`。和 Option 的差別是
「失敗時多一個為什麼」。 -/

#eval (Except.ok 5 : Except String Nat)
#eval (Except.error "除以零" : Except String Nat)

def safeDiv (a b : Int) : Except String Int :=
  if b == 0 then .error "除以零" else .ok (a / b)

#eval safeDiv 10 2
#eval safeDiv 10 0

/-! ## 6. String：字串就是字元串列

不可變。常用操作： -/

#eval "你好，" ++ "Lean" -- 串接
#eval "Lean".length -- 長度（以字元計）
#eval "Lean".toUpper
#eval "Hello".take 3
#eval "Hello".drop 3
#eval "a,b,c".splitOn "," -- 切分 → List String
#eval String.intercalate "-" ["x", "y", "z"] -- 用分隔符串接
#eval "42".toNat? -- 轉數字（Option）
#eval "abc".toList -- 拆字元
#eval String.join ["Li", "st"] -- 直接黏起來
#eval "abc".toList.reverse |> String.ofList -- 反轉：先拆字元再黏回

/-! ## 7. HashMap：雜湊表

需要匯入 `Std.Data.HashMap`（本檔案第一行）。鍵需要 `BEq` 與
`Hashable` 實例——String、Nat 都內建了。 -/

def ages := Std.HashMap.ofList [("Alice", 30), ("Bob", 25), ("Cindy", 35)]

#eval ages.getD "Bob" 0 -- 取值；沒有就用預設
#eval ages["Bob"]? -- 取值；`?` 形式給 Option
#eval ages["Dave"]?
#eval ages.contains "Alice"
#eval ages.insert "Dave" 40 |>.size -- 插入（回傳新表）
#eval ages.erase "Bob" |>.size -- 刪除
#eval ages.size
#eval ages.toList -- 轉回串列（順序不保證）

/-! 重點回顧：

1. List 好寫、Array 快；`xs[i]!` 越界 panic、`xs[i]?` 給 Option
2. `.head?`、`.find?`、`.toNat?`……`?` 結尾 = 回傳 Option
3. Option 是「可能沒有」，Except 是「可能失敗並帶原因」
4. HashMap 需 `import Std.Data.HashMap`；`getD`/`["k"]?` 安全取值

下一章：do 記法——Lean 的命令式面孔。 -/
