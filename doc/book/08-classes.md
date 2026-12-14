# 第八章：型別類別

> **執行本章完整程式**：`lake env lean doc/book/code/08-classes.lean`

- **前一章**：[07-custom-types.md](07-custom-types.md)
- **本章程式**：[code/08-classes.lean](code/08-classes.lean)

型別類別（type class）回答一個問題：**泛型函數要怎麼知道它能用？**

`[Add α]` 這種方括號參數的意思是：「呼叫者必須證明 α 有加法實例」。
這是 Haskell 傳統的 type class，也是 Lean 泛型生態的運作核心。

## 1. 定義自己的型別類別

`class` 定義一組能力。`Printable α` 的意思是「α 會被印成字串」；
`instance` 給特定型別安裝能力：

```lean
class Printable (α : Type) where
  render : α → String

instance : Printable Nat where
  render n := "N" ++ toString n

#eval Printable.render 5    -- "N5"
```

呼叫時 Lean 從 `5` 的型別 `Nat` 自動找到這個實例——這叫
**依型別分派**。

## 2. 泛型 + 型別類別約束

方括號 `[Printable α]` 是**前置條件**：只對「有實例的型別」開放。
下面這個條件實例說：「只要 α 會印，List α 就會印」——

```lean
instance [Printable α] : Printable (List α) where
  render xs := "[" ++ String.intercalate ", " (xs.map Printable.render) ++ "]"

#eval Printable.render [1, 2, 3]        -- "[N1, N2, N3]"
#eval Printable.render [[1, 2], [3]]    -- "[[N1, N2], [N3]]"——鏈出來的！
```

實例組合（instance chaining）：能力沿著型別結構自動推廣。

## 3. 常用內建型別類別

Lean 生態的「慣例介面」都是型別類別。

### ToString：`toString` 與字串插值 `s!"..."` 的背後

```lean
structure Temp where
  celsius : Float

instance : ToString Temp where
  toString t := s!"{t.celsius}°C"

#eval toString ({ celsius := 36.5 } : Temp)      -- "36.500000°C"
#eval s!"現在 {({ celsius := 36.5 } : Temp)}"    -- 插值自動用 ToString
```

### BEq 與 Hashable：比較與雜湊

```lean
structure User where
  id : Nat
  name : String
  deriving BEq, Hashable, Repr

#eval ({ id := 1, name := "Amy" } : User) == ({ id := 1, name := "Amy" } : User)
-- true
```

有了 `BEq` + `Hashable` 就能當 HashMap 的鍵——第 7 章 wordCount
能吃 String 鍵，就是因為 String 有這兩個實例。

### 運算子重載：Add、Mul、Sub...

`1 + 2` 中的 `+` 會去找 `Add α` 實例。給自訂型別裝上運算子：

```lean
structure Vec2 where
  x : Float
  y : Float
  deriving Repr

instance : Add Vec2 where
  add a b := { x := a.x + b.x, y := a.y + b.y }

#eval ({ x := 1.0, y := 2.0 } : Vec2) + ({ x := 10.0, y := 20.0 } : Vec2)
-- { x := 11.000000, y := 22.000000 }
```

泛型數值程式的基礎——寫一個 `pairwiseAdd [Add α]`，
Nat、Float、Vec2 通通能用：

```lean
def pairwiseAdd [Add α] (a b : List α) : List α :=
  (a.zip b).map (fun (x, y) => x + y)

#eval pairwiseAdd [1, 2, 3] [10, 20, 30]    -- [11, 22, 33]
#eval pairwiseAdd [v1, v2] [v2, v1]         -- Vec2 也能用
```

## 4. 從型別類別到 Functor/Monad

`map` 之所以能用在 List、Option 上，是因為它們都是 `Functor`：

```lean
#check @Functor.map
#check @Monad

#eval [1, 2, 3].map (· + 1)             -- [2, 3, 4]
#eval (some 5).map (· + 1)              -- some 6
#eval Functor.map (· + 1) (some 5)      -- some 6（通用寫法）
```

`Functor.map` 對 List 是 map、對 Option 也是 map——同一個名字，
型別類別負責分派。這種能力讓 Lean 把 do-notation 做成通用機制——
第九章的主題。

## 重點回顧

1. `class` 定義能力介面；`instance` 為型別安裝能力
2. `[Constraint α]` 方括號參數 = 泛型函數的前置條件
3. 實例可以鏈式組合，能力沿型別結構自動推廣
4. `ToString`/`BEq`/`Hashable`/`Add`/`Functor`…都是型別類別
5. 運算子重載 = 給自訂型別裝 `Add` 等實例

**下一章**：[09-monads.md](09-monads.md)——Monad，do 記法背後的通用機制。
