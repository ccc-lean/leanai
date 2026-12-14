/-!
# 第三章：函數

- 前一章：[02-types.lean](02-types.lean)
- 執行：`lake env lean doc/book/code/03-functions.lean`

函數是 Lean 的核心公民。這一章把函數的各種寫法一次講齊：
定義、currying、部分應用、匿名函數、泛型、高階函數與管線。
-/

def add (a : Nat) (b : Nat) : Nat := a + b

/-! ## 1. 多參數 = 連續吃一個參數（currying）

`Nat.add : Nat → Nat → Nat` 這個型別要讀成
`Nat → (Nat → Nat)`：「吃一個 Nat，回傳一個『吃一個 Nat 的函數』」。
所以兩參數函數其實是**每次吃一個參數**： -/

#eval add 2 3 -- 全部給滿 → 5
#eval Nat.add 2 3 -- 等號左邊的名字本來就是函數
#check (add 2) -- 只給一個 → 得到「還差一個參數的函數」
#eval (add 2) 3 -- 補上第二個參數
#eval [add 1, add 2] |>.map (· 10) -- [11, 12]：部分應用可以放進串列

/-! 這叫 **currying**。好處：把函數「餵到一半」就得到新函數，
不需要 Python 的 `functools.partial`。 -/

/-! ## 2. 匿名函數

`fun 參數 => 本體` 定義沒有名字的函數，隨寫隨用： -/

#eval (fun x => x * 2) 21
#eval (fun x y => x ++ y) "資料" "結構"

/-- 點點 `·` 是匿名函數的極簡寫法，每個 `·` 是一個參數。 -/
def double : Nat → Nat := fun n => n * 2
def inc : Nat → Nat := (· + 1) -- 吃一個參數的函數，點點寫法最短

#eval double 8
#eval inc 5

/-! ## 3. 泛型函數

型別參數寫在花括號裡（隱式參數，呼叫時自動推導）。
`applyN n f x` 把 `f` 連套 n 次： -/

def applyN {α : Type} : Nat → (α → α) → α → α
  | 0, _, x => x
  | k + 1, f, x => applyN k f (f x)

#eval applyN 3 (· + 1) 0 -- ((0+1)+1)+1 = 3
#eval applyN 5 (· * 2) 1 -- 2^5 = 32
#eval applyN 2 (fun s => s ++ "!") "GO"

/-! 泛型的意思：`applyN` 對**任何**型別 `α` 都能用——Nat、String 都行，
因為它根本不在乎 `α` 裡面是什麼，只是反覆套用 `f`。 -/

/-! ## 4. 高階函數：把函數當參數

`map`（逐項轉換）、`filter`（篩選）、`foldl`（累積折疊）是三大件： -/

#eval [1, 2, 3].map double
#eval [1, 2, 3].map (· * 10)
#eval [1, 2, 3, 4].filter (· % 2 == 0)
#eval [1, 2, 3, 4].foldl (· + ·) 0 -- 從左累積：((((0+1)+2)+3)+4) = 10
#eval [1, 2, 3, 4].foldr (· + ·) 0 -- 從右累積（加法結果相同）
#eval [1, 2, 3].all (· > 0) -- 全部成立？
#eval [1, 2, 3].any (· > 2) -- 有一個成立？

/-! `foldl (· + ·) 0` 對應 Python 的 `functools.reduce(add, xs, 0)`。
摺疊是「把串列壓成一個值」的萬用模式——求和、求積、找最大都行。 -/

/-! ## 5. 管線：`|>` 讓資料從左流到右

`x |> f` 就是 `f x`，但從左讀到右，和思考順序一致： -/

#eval 5 |> (· * 2) |> (· + 1)
#eval [1, 2, 3] |>.map (· * 10) |>.reverse
#eval [1, 2, 3, 4] |>.filter (· % 2 == 0) |>.map (· * 10) |>.foldl (· + ·) 0

/-! 自己也可以寫組合： -/

def compose {α β γ : Type} (f : α → β) (g : β → γ) (x : α) : γ := g (f x)

#eval compose (· + 1) (· * 10) 4 -- (4+1)*10 = 50

/-! ## 6. 函數型別再看一眼 -/

#check double -- Nat → Nat
#check double 3 -- 應用之後：Nat
#check (· + 1) -- 這個也是 Nat → Nat

/-! 重點回顧：

1. 多參數 = currying：可以只餵一半，得到新函數
2. `fun x => ...` 匿名函數；`(· ... )` 極簡寫
3. 泛型：`{α : Type}` 讓函數對任何型別通用
4. `map` / `filter` / `foldl` 是資料處理三大件
5. `|>` 管線讓程式從左讀到右

下一章：模式匹配與遞迴——Lean 表達「循環」的正統方式。 -/
