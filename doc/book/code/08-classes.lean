/-!
# 第八章：型別類別

- 前一章：[07-custom-types.lean](07-custom-types.lean)
- 執行：`lake env lean doc/book/code/08-classes.lean`

型別類別（type class）回答一個問題：**泛型函數要怎麼知道它能用？**

`[Add α]` 這種方括號參數的意思是：「呼叫者必須證明 α 有加法實例」。
這是 Haskell 傳統的 type class，也是 Lean 泛型生態的運作核心。
-/

/-! ## 1. 定義自己的型別類別

`class` 定義一組能力。`Printable α` 的意思是「α 會被印成字串」： -/

class Printable (α : Type) where
  render : α → String

instance : Printable Nat where
  render n := "N" ++ toString n

#eval Printable.render 5

/-! `instance` 給特定型別安裝能力。呼叫時寫 `Printable.render 5`，
Lean 從 `5` 的型別 `Nat` 自動找到這個實例。 -/

/-! ## 2. 泛型 + 型別類別約束

方括號 `[Printable α]` 是**前置條件**：只對「有實例的型別」開放。
下面這個條件實例說：「只要 α 會印，List α 就會印」—— -/

instance [Printable α] : Printable (List α) where
  render xs := "[" ++ String.intercalate ", " (xs.map Printable.render) ++ "]"

#eval Printable.render [1, 2, 3] -- 需要 Printable Nat ✓
#eval Printable.render [[1, 2], [3]] -- 需要 Printable (List Nat)——鏈出來的！

/-! 同一個泛型函數 `Printable.render`，對 Nat、List Nat、List (List Nat)
都能用——實例組合（instance chaining）自動推廣。 -/

/-! ## 3. 常用內建型別類別

Lean 生態的「慣例介面」都是型別類別。最常用的幾個： -/

/-! ### ToString：`toString` 函數與字串插值 `s!"..."` 的背後 -/

structure Temp where
  celsius : Float
  deriving Repr

instance : ToString Temp where
  toString t := s!"{t.celsius}°C"

#eval toString ({ celsius := 36.5 } : Temp)
#eval s!"現在 {({ celsius := 36.5 } : Temp)}" -- 插值自動用 ToString

/-! ### BEq 與 Hashable：比較與雜湊 -/

structure User where
  id : Nat
  name : String
  deriving BEq, Hashable, Repr

#eval ({ id := 1, name := "Amy" } : User) == ({ id := 1, name := "Amy" } : User)

/-! 有了 `BEq` + `Hashable` 就能進 HashMap——第 7 章的 wordCount
之所以能吃 String 鍵，就是因為 String 有這兩個實例。 -/

/-! ### Ord 與排序 -/

#eval [3, 1, 2].mergeSort (· < ·) -- 直接吃比較函數
#eval #[3, 1, 2].qsort (· < ·)

/-! ### 運算子重載：Add、Mul、Sub...

`1 + 2` 中的 `+` 會去找 `Add α` 實例的 `hAdd`。給自訂型別裝上
運算子，就能寫出和內建型別一樣自然的程式碼： -/

structure Vec2 where
  x : Float
  y : Float
  deriving Repr

instance : Add Vec2 where
  add a b := { x := a.x + b.x, y := a.y + b.y }

instance : Sub Vec2 where
  sub a b := { x := a.x - b.x, y := a.y - b.y }

instance : Mul Vec2 where
  mul a b := { x := a.x * b.x, y := a.y * b.y } -- 逐項乘（教學用）

#eval ({ x := 1.0, y := 2.0 } : Vec2) + ({ x := 10.0, y := 20.0 } : Vec2)
#eval ({ x := 3.0, y := 4.0 } : Vec2) - ({ x := 1.0, y := 1.0 } : Vec2)
#eval ({ x := 2.0, y := 5.0 } : Vec2) * ({ x := 2.0, y := 2.0 } : Vec2)

/-! 這就是泛型數值程式的基礎——寫一個 `pairwiseAdd [Add α]`，
Nat、Float、Vec2 通通能用： -/

def pairwiseAdd [Add α] (a b : List α) : List α :=
  (a.zip b).map (fun (x, y) => x + y)

def v1 : Vec2 := { x := 1.0, y := 0.0 }
def v2 : Vec2 := { x := 2.0, y := 2.0 }

#eval pairwiseAdd [1, 2, 3] [10, 20, 30]
#eval pairwiseAdd [v1, v2] [v2, v1] -- 同一個函數，Vec2 也能用

/-! ## 4. instance 的鏈式推導

定義「List α 有 Printable，只要 α 有」這種**條件實例**，
能力就會自動沿著型別結構生長。再看一例：Option -/

instance [Printable α] : Printable (Option α) where
  render | some x => "some " ++ Printable.render x
          | none => "none"

#eval Printable.render (some 5)
#eval Printable.render (none : Option Nat) -- none 要標註型別才找得到實例
#eval Printable.render (some [1, 2]) -- some + list，鏈了兩層

/-! ## 5. 從型別類別到 Functor/Monad

`map` 之所以能用在 List、Option、很多型別上，是因為它們都是
`Functor`。看看這個抽象長什麼樣： -/

#check @Functor.map
#check @Functor
#check @Pure
#check @Bind
#check @Monad

#eval [1, 2, 3].map (· + 1)
#eval (some 5).map (· + 1)
#eval Functor.map (· + 1) (some 5) -- 通用寫法：不挑型別，只看實例

/-! `Functor.map` 對 List 是 map、對 Option 是 map——同一個名字，
型別類別負責分派。這種「依型別分派行為」的能力，讓 Lean 可以把
do-notation 做成通用機制——第九章的主題。 -/

/-! 重點回顧：

1. `class` 定義能力介面；`instance` 為型別安裝能力
2. `[Constraint α]` 方括號參數 = 泛型函數的前置條件
3. 實例可以鏈式組合，能力沿型別結構自動推廣
4. `ToString`/`BEq`/`Hashable`/`Add`/`Functor`…都是型別類別
5. 運算子重載 = 給自訂型別裝 `Add` 等實例

下一章：Monad——do 記法背後的通用機制。 -/
