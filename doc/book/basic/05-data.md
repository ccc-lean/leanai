# 第五章：內建資料結構

> **執行本章完整程式**：`lake env lean doc/book/code/05-data.lean`

- **前一章**：[04-recursion.md](04-recursion.md)
- **本章程式**：[code/05-data.lean](code/05-data.lean)

這一章把最常用的資料結構操作一次過齊：
List、Array、Tuple、Option、Except、String，最後加上 HashMap。

## 1. List：函式語言的主力

不可變單向串列。建構用 `[...]`，頭尾用 `::`，串接用 `++`：

```lean
def xs := [10, 20, 30, 40, 50]

#eval xs.length          -- 5
#eval xs.head?           -- some 10（`?` 結尾 = 可能沒有 → Option）
#eval xs.getLast?        -- some 50
#eval xs.take 2          -- [10, 20]
#eval xs.drop 2          -- [30, 40, 50]
#eval xs.reverse         -- [50, 40, 30, 20, 10]
#eval xs[0]!             -- 10（越界就 panic）
#eval xs[0]?             -- some 10（越界給 none）
#eval xs.contains 30     -- true
#eval xs.idxOf 30        -- 2
#eval 0 :: [1, 2, 3]     -- [0, 1, 2, 3]（頭插，建構語法）
#eval [1, 2, 3].sum      -- 6
#eval [3, 1, 2].min?     -- some 1
```

注意慣例：`?` 結尾的方法（`head?`、`find?`、`toNat?`…）都回傳
`Option`；`!` 結尾的索引越界會 panic。

## 2. Array：效能導向的陣列

語法 `#[...]`。操作與 List 幾乎對應，但記憶體連續、隨機存取快。
實務上：小資料用 List 好寫，大資料用 Array 快。

```lean
def ys := #[3, 1, 2]

#eval ys.size                  -- 3
#eval ys.push 4                -- #[3, 1, 2, 4]
#eval #[3, 1, 2].qsort (· < ·) -- #[1, 2, 3]
#eval ys.toList                -- [3, 1, 2]
#eval [1, 2, 3].toArray        -- #[1, 2, 3]
```

## 3. Tuple：異質成對

`(a, b)` 型別是 `α × β`。三個以上就巢狀：`(a, b, c)` 其實是
`(a, (b, c))`：

```lean
#eval (1, "一", 3.0).1     -- 1
#eval (1, "一", 3.0).2.1   -- "一"
```

## 4. Option：可能有值

鏈式安全存取靠 `map`/`bind`/`getD`：

```lean
#eval (some 5).map (· + 1)       -- some 6
#eval (none : Option Nat).map (· + 1)  -- none
#eval "42".toNat?                -- some 42（解析失敗給 none，不丟例外）
#eval "4x2".toNat?               -- none
#eval [1, 2, 3].find? (· > 1)    -- some 2
```

## 5. Except：可能失敗，但帶著錯誤訊息

`Except ε α`：`.ok x` 或 `.error e`。和 Option 的差別是
「失敗時多一個為什麼」：

```lean
def safeDiv (a b : Int) : Except String Int :=
  if b == 0 then .error "除以零" else .ok (a / b)

#eval safeDiv 10 2    -- Except.ok 5
#eval safeDiv 10 0    -- Except.error "除以零"
```

## 6. String：字串就是字元串列

```lean
#eval "你好，" ++ "Lean"                      -- 串接
#eval "Lean".length                            -- 4
#eval "Lean".toUpper                           -- "LEAN"
#eval "Hello".take 3                           -- "Hel"
#eval "a,b,c".splitOn ","                      -- ["a", "b", "c"]
#eval String.intercalate "-" ["x", "y", "z"]   -- "x-y-z"
#eval "42".toNat?                              -- some 42
#eval String.join ["Li", "st"]                 -- "List"
```

## 7. HashMap：雜湊表

需要 `import Std.Data.HashMap`（code 檔案第一行；**import 必須放在
檔案最開頭**）。鍵需要 `BEq` 與 `Hashable` 實例——String、Nat 都內建了：

```lean
def ages := Std.HashMap.ofList [("Alice", 30), ("Bob", 25), ("Cindy", 35)]

#eval ages.getD "Bob" 0        -- 25（沒有就用預設）
#eval ages["Bob"]?             -- some 25
#eval ages["Dave"]?            -- none
#eval ages.contains "Alice"    -- true
#eval ages.insert "Dave" 40 |>.size  -- 4（插入，回傳新表）
#eval ages.toList              -- 轉回串列（順序不保證）
```

## 重點回顧

1. List 好寫、Array 快；`xs[i]!` 越界 panic、`xs[i]?` 給 Option
2. `?` 結尾 = 回傳 Option
3. Option 是「可能沒有」，Except 是「可能失敗並帶原因」
4. HashMap 需 import；`getD`/`["k"]?` 安全取值

**下一章**：[06-do.md](06-do.md)——do 記法，Lean 的命令式面孔。
