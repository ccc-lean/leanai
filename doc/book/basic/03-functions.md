# 第三章：函數

> **執行本章完整程式**：`lake env lean doc/book/code/03-functions.lean`

- **前一章**：[02-types.md](02-types.md)
- **本章程式**：[code/03-functions.lean](code/03-functions.lean)

函數是 Lean 的核心公民。這一章把函數的各種寫法一次講齊：
定義、currying、部分應用、匿名函數、泛型、高階函數與管線。

## 1. 定義函數：`def`

冒號前是「參數與型別」，`:=` 右邊是本體。慣例寫明型別——
型別錯了會立刻在該行報錯，而不是蔓延到別處：

```lean
def add (a : Nat) (b : Nat) : Nat := a + b

#eval add 2 3        -- 5
```

## 2. 多參數 = 連續吃一個參數（currying）

`Nat.add : Nat → Nat → Nat` 要讀成 `Nat → (Nat → Nat)`：
「吃一個 Nat，回傳一個『吃一個 Nat 的函數』」。
所以兩參數函數其實是**每次吃一個參數**：

```lean
#eval add 2 3        -- 5：全部給滿
#check (add 2)       -- add 2 : Nat → Nat：只給一個 → 得到新函數
#eval (add 2) 3      -- 5：補上第二個
#eval [add 1, add 2] |>.map (· 10)  -- [11, 12]
```

這叫 **currying**。好處：把函數「餵到一半」就得到新函數，
不需要 Python 的 `functools.partial`。

## 3. 匿名函數

`fun 參數 => 本體` 定義沒有名字的函數，隨寫隨用；
點點 `·` 是極簡寫法，每個 `·` 是一個參數：

```lean
#eval (fun x => x * 2) 21            -- 42
#eval (fun x y => x ++ y) "資料" "結構"  -- "資料結構"

def double : Nat → Nat := fun n => n * 2
def inc : Nat → Nat := (· + 1)

#eval [1, 2, 3].map double           -- [2, 4, 6]
```

## 4. 泛型函數

型別參數寫在花括號裡（隱式參數，呼叫時自動推導）。
`applyN n f x` 把 `f` 連套 n 次：

```lean
def applyN {α : Type} : Nat → (α → α) → α → α
  | 0, _, x => x
  | k + 1, f, x => applyN k f (f x)

#eval applyN 3 (· + 1) 0             -- 3
#eval applyN 5 (· * 2) 1             -- 32
#eval applyN 2 (fun s => s ++ "!") "GO"  -- "GO!!"
```

泛型的意思：`applyN` 對**任何**型別 `α` 都能用——Nat、String 都行，
因為它根本不在乎 `α` 裡面是什麼，只是反覆套用 `f`。

## 5. 高階函數：把函數當參數

`map`（逐項轉換）、`filter`（篩選）、`foldl`（累積折疊）是三大件：

```lean
#eval [1, 2, 3, 4].filter (· % 2 == 0)   -- [2, 4]
#eval [1, 2, 3, 4].foldl (· + ·) 0       -- 10
#eval [1, 2, 3].all (· > 0)              -- true
#eval [1, 2, 3].any (· > 2)              -- true
```

`foldl (· + ·) 0` 對應 Python 的 `functools.reduce(add, xs, 0)`。
摺疊是「把串列壓成一個值」的萬用模式——求和、求積、找最大都行。

## 6. 管線：`|>` 讓資料從左流到右

`x |> f` 就是 `f x`，但從左讀到右，和思考順序一致：

```lean
#eval 5 |> (· * 2) |> (· + 1)                      -- 11
#eval [1, 2, 3, 4]
  |>.filter (· % 2 == 0)
  |>.map (· * 10)
  |>.foldl (· + ·) 0                               -- 60
```

自己也可以寫組合：

```lean
def compose {α β γ : Type} (f : α → β) (g : β → γ) (x : α) : γ := g (f x)

#eval compose (· + 1) (· * 10) 4    -- 50
```

## 重點回顧

1. 多參數 = currying：可以只餵一半，得到新函數
2. `fun x => ...` 匿名函數；`(· ...)` 極簡寫
3. 泛型：`{α : Type}` 讓函數對任何型別通用
4. `map` / `filter` / `foldl` 是資料處理三大件
5. `|>` 管線讓程式從左讀到右

**下一章**：[04-recursion.md](04-recursion.md)——模式匹配與遞迴。
