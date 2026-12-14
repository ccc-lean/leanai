# 第二章：型別系統

> **執行本章完整程式**：`lake env lean doc/book/code/02-types.lean`
> （第 1 章用 REPL、第 2 章起改用可執行的 `.lean` 檔——每個 `#eval`/`#check`
> 都會把結果印在終端機上，對照閱讀即可）

- **前一章**：[01-cli.md](01-cli.md)
- **本章程式**：[code/02-types.lean](code/02-types.lean)

Lean 是**靜態強型別**語言：每個運算式在編譯期就有確定的型別，
型別錯誤不是「跑到一半才炸」，而是根本編譯不過。這一章建立型別直覺。

## 1. 基本型別

Lean 的整數字面值會依上下文決定型別。三大數值型別：

| 型別 | 意義 | 例 |
|---|---|---|
| `Nat` | 非負整數（任意精度） | `42` |
| `Int` | 整數（可正可負） | `-7` |
| `Float` | 雙精度浮點數 | `3.14` |
| `Bool` | 真／假 | `true` |
| `String` | 字串 | `"你好"` |

用 `(值 : 型別)` 明確標註型別：

```lean
#eval 42            -- 沒有上下文時，預設是 Nat
#eval (42 : Int)    -- 明確標註
#eval -7            -- 負號把型別推成 Int
#eval 2 ^ 10        -- 次方 → 1024
```

除法行為依型別而異——這是靜態型別的好處，規則清楚：

```lean
#eval 7 / 2             -- Nat：整數除法 → 3
#eval (7 : Int) / 2     -- Int：也是整數除法 → 3
#eval (7.0 : Float) / 2 -- Float：真正的除法 → 3.5
#eval 7 % 3             -- 餘數 → 1
```

`Bool` 有 `&&`（且）、`||`（或）、`!`（非）；字串用 `++` 串接：

```lean
#eval true && false      -- false
#eval "你好，" ++ "Lean" -- "你好，Lean"
```

## 2. 運算式與比較

`if ... then ... else ...` 是「運算式」：有值、可回傳、可以放在任何
需要值的地方（對應 Python 的 `x if cond else y`，而不是敘述式 if）：

```lean
#eval if 1 < 2 then "yes" else "no"  -- "yes"
#eval if 3 > 5 then 1 else 0         -- 0
```

## 3. 複合資料：Pair 與 Option

- **Pair** `(a, b)`：兩個值裝一起，`.1` 取第一、`.2` 取第二
- **`Option α`**：`some x`（有值）或 `none`（沒有）——Lean 用它取代 null

```lean
#eval (1, "one")            -- (1, "one")
#eval (1, "one").2          -- "one"
#eval (some 5).getD 0       -- 5
#eval (none : Option Int).getD 0  -- 0
```

`getD` 是「有值取值，沒值用預設」——強迫你正面處理沒值的情況，
這就是 Lean 沒有空指標例外的原因。

## 4. `#check`：看型別不看值

`#check` 只印出型別（或定義的型別簽名），是探索 API 的利器：

```lean
#check (1 : Nat)          -- 1 : Nat
#check Nat                -- Nat : Type（型別本身也有型別！）
#check Nat → Nat          -- 函數型別：吃一個 Nat 吐一個 Nat
#check List Nat           -- 「Nat 的串列」也是一個型別
#check (5, "五")          -- Pair 的型別寫成 Nat × String
#check Nat → Nat → Nat    -- 吃兩個 Nat（currying，下一章詳解）
```

## 5. 型別的型別：`Type` 與 `Prop`

Lean 比大多數語言多一層——型別本身也是值，也有型別：

- `Nat : Type`——`Nat` 的型別是 `Type`
- `Type : Type 1`——`Type` 的型別是 `Type 1`
  （分層宇宙 `Type 0, Type 1, ...`，避免「包含自身的悖論」）
- `Prop`：**命題**的型別。`2 + 2 = 4` 的型別是 `Prop`——
  這是 Lean 能當證明助理的根基（第十一章見）

```lean
#check Type          -- Type : Type 1
#check Prop          -- Prop : Type
#check (1 + 1 = 2)   -- 1 + 1 = 2 : Prop
```

## 6. 通用容器：List

`List α` 是「α 的串列」，`[1, 2, 3]` 的型別是 `List Nat`
（元素全部同型）。`++` 串接、`List.range n` 產生 `0..n-1`：

```lean
#eval [1, 2, 3] ++ [4]  -- [1, 2, 3, 4]
#eval List.range 5      -- [0, 1, 2, 3, 4]
```

## 重點回顧

1. 每個運算式都有靜態型別；`(值 : 型別)` 可明確標註
2. `#eval` 看值、`#check` 看型別
3. `Option α` 取代 null；`if` 是運算式
4. 型別也有型別：`Type`、`Prop`、宇宙分層

**下一章**：[03-functions.md](03-functions.md)——函數，Lean 的核心公民。
