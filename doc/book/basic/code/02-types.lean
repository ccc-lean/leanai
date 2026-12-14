/-!
# 第二章：型別系統

- 前一章：[01-cli.md](../01-cli.md)（REPL 交談式入門）
- 本章檔案可直接執行：在 leanai 根目錄下執行
  ```bash
  lake env lean doc/book/code/02-types.lean
  ```
  每個 `#eval`／`#check` 都會把結果印在終端機上，對照閱讀即可。

Lean 是**靜態強型別**語言：每個運算式在編譯期就有確定的型別，
型別錯誤不是「跑到一半才炸」，而是根本編譯不過。這一章建立型別直覺。
-/

/-! ## 1. 基本型別

Lean 的整數字面值會依上下文決定型別。三大數值型別：

- `Nat`：非負整數（任意精度，用皮亞諾編碼）
- `Int`：整數（可正可負）
- `Float`：雙精度浮點數
-/

#eval 42 -- 沒有上下文時，預設是 Nat
#eval (42 : Int) -- 用 `(值 : 型別)` 明確標註
#eval -7 -- 負號把型別推成 Int
#eval (7 : Int) - 10 -- Int 可以變負
#eval 3.14 -- 有小數點 → Float
#eval 2 ^ 10 -- 次方

/-! 除法行為依型別而異——這是靜態型別的好處，規則清楚： -/

#eval 7 / 2 -- Nat：整數除法，捨去小數 → 3
#eval (7 : Int) / 2 -- Int：也是整數除法 → 3
#eval (7.0 : Float) / 2 -- Float：真正的除法 → 3.5
#eval 7 % 3 -- 餘數 → 1

/-! `Bool` 有 `&&`（且）、`||`（或）、`!`（非）： -/

#eval true && false
#eval true || false
#eval !true

/-! 字串用 `++` 串接： -/

#eval "你好，" ++ "Lean"
#eval "abc".length

/-! ## 2. 運算式與比較

`if ... then ... else ...` 是「運算式」：有值、可回傳、可以放在任何
需要值的地方。這和 Python 的敘述式 if 不同，比較像 Python 的
`x if cond else y`。 -/

#eval if 1 < 2 then "yes" else "no"
#eval if 3 > 5 then 1 else 0

/-! ## 3. 複合資料：Pair 與 Option

- Pair `(a, b)`：兩個值裝一起，`.1` 取第一、`.2` 取第二
- `Option α`：`some x`（有值）或 `none`（沒有）——Lean 用它取代 null
-/

#eval (1, "one")
#eval (1, "one").2
#eval (none : Option Int) -- none 需要知道「本來該是什麼型別」
#eval (some 5).getD 0 -- getD：有值取值，沒值用預設
#eval (none : Option Int).getD 0

/-! ## 4. `#check`：看型別不看值

`#check` 只印出型別（或定義的型別簽名），是探索 API 的利器： -/

#check (1 : Nat)
#check "字串"
#check true
#check 3.14
#check Nat -- 型別本身也有型別！
#check Nat → Nat -- 函數型別：吃一個 Nat 吐一個 Nat
#check List Nat -- 「Nat 的串列」也是一個型別
#check (5, "五") -- Pair 的型別寫成 Nat × String
#check Nat → Nat → Nat -- 吃兩個 Nat 吐一個 Nat（currying，下一章詳解）

/-! ## 5. 型別的型別：`Type` 與 `Prop`

Lean 比大多數語言多一層：型別本身也是值，也有型別。

- `Nat : Type`——`Nat` 的型別是 `Type`
- `Type : Type 1`——`Type` 的型別是 `Type 1`（避免「包含自身的悖論」，
  分層的宇宙 `Type 0, Type 1, ...`）
- `Prop`：命題的型別。`2 + 2 = 4` 這種「命題」的型別是 `Prop`——
  這是 Lean 能當證明助理的根基（第十一章見） -/

#check Type
#check Prop
#check (1 + 1 = 2) -- 一個命題，型別是 Prop

/-! ## 6. 通用容器：List 與範圍

`List α` 是「α 的串列」，方括號字面值 `[1, 2, 3]` 的型別是
`List Nat`（元素全部同型）。`++` 串接、`List.range n` 產生 `0..n-1`： -/

#eval [1, 2, 3] ++ [4]
#eval (List.range 5) -- [0, 1, 2, 3, 4]

/-! 重點回顧：

1. 每個運算式都有靜態型別；`(值 : 型別)` 可明確標註
2. `#eval` 看值、`#check` 看型別
3. `Option α` 取代 null；`if` 是運算式
4. 型別也有型別：`Type`、`Prop`、宇宙分層

下一章：函數——Lean 的核心公民。 -/
