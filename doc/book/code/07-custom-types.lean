import Std.Data.HashMap

/-!
# 第七章：自訂型別——structure 與 inductive

- 前一章：[06-do.lean](06-do.lean)
- 執行：`lake env lean doc/book/code/07-custom-types.lean`

Lean 的型別定義只有兩種，卻足夠表達一切資料結構：

- `structure`：**乘積型別**——「同時有 A 和 B」（欄位）
- `inductive`：**總和型別**——「是 A 或 B 或 C」（建構子）

兩者組合起來，就是所謂的「代數資料型別」（ADT）。
（最後一節會用到 HashMap，所以本檔案第一行匯入它。）
-/

/-! ## 1. structure：把相關資料綁在一起 -/

structure Book where
  title : String
  price : Int

#eval ({ title := "Lean 入門", price := 500 } : Book).price
#eval ({ title := "Lean 入門", price := 500 } : Book).title

/-! 定義建構函數風格的輔助函數，並用模式匹配解構： -/

def discount (b : Book) (pct : Nat) : Book :=
  { b with price := b.price * (100 - pct) / 100 } -- `with`：只改部分欄位

#eval (discount { title := "Lean 入門", price := 500 } 20).price

def isCheap : Book → Bool
  | ⟨_, price⟩ => price < 300 -- 角括號模式 ⟨欄位…⟩ 解構 structure

#eval isCheap { title := "小冊", price := 200 }
#eval isCheap { title := "大書", price := 800 }

/-! ## 2. inductive：多個「可能是」

`Shape` 有兩種形狀：圓（帶半徑）與矩形（帶寬高）。
每個建構子可以帶參數： -/

inductive Shape where
  | circle (r : Float)
  | rect (w h : Float)

def area : Shape → Float
  | .circle r => 3.14159 * r * r
  | .rect w h => w * h

#eval area (.circle 2.0)
#eval area (.rect 3.0 4.0)

/-! `.circle` 的前置點：在 `Shape` 命名空間裡找建構子，不用寫全名。 -/

/-! ## 3. 遞迴型別：鏈結串列與二元樹

型別可以引用自己——這就是資料結構的定義方式。
`List` 在標準函式庫裡其實就是這樣定義的： -/

inductive Tree where
  | leaf -- 空樹
  | node (l : Tree) (v : Nat) (r : Tree) -- 左子樹、值、右子樹

def sumT : Tree → Nat
  | .leaf => 0
  | .node l v r => sumT l + v + sumT r

def sizeT : Tree → Nat
  | .leaf => 0
  | .node l _ r => 1 + sizeT l + sizeT r

def heightT : Tree → Nat
  | .leaf => 0
  | .node l _ r => 1 + max (heightT l) (heightT r)

def exTree : Tree := .node (.node .leaf 2 .leaf) 5 (.node .leaf 3 .leaf)

#eval sumT exTree
#eval sizeT exTree
#eval heightT exTree

/-! 對樹遞迴就是對「左、右兩棵更小的樹」遞迴——
資料結構的形狀直接決定了演算法的形狀。 -/

/-! ## 4. 泛型型別：`Tree α` 裝任何東西 -/

inductive GTree (α : Type) where
  | leaf
  | node (l : GTree α) (v : α) (r : GTree α)

def gsum (t : GTree Nat) : Nat :=
  match t with
  | .leaf => 0
  | .node l v r => gsum l + v + gsum r

def gsize {α : Type} (t : GTree α) : Nat :=
  match t with
  | .leaf => 0
  | .node l _ r => 1 + gsize l + gsize r

#eval gsum (.node (.leaf) 1 (.node (.leaf) 2 (.leaf) : GTree Nat))
#eval gsize (.node (.leaf) "a" (.leaf) : GTree String)

/-! ## 5. 二元搜尋樹：資料結構 + 不變式

把「左小右大」的規則寫進插入函數——型別管形狀，函數管規則： -/

def tinsert : Tree → Nat → Tree
  | .leaf, v => .node .leaf v .leaf
  | .node l x r, v =>
    if v < x then .node (tinsert l v) x r
    else if v > x then .node l x (tinsert r v)
    else .node l x r -- 已存在，不重複

def fromList (vs : List Nat) : Tree := vs.foldl tinsert .leaf

def inOrder : Tree → List Nat -- 中序走訪 = 升冪輸出
  | .leaf => []
  | .node l v r => inOrder l ++ [v] ++ inOrder r

#eval fromList [5, 3, 8, 1, 4, 9, 2] |> inOrder
#eval inOrder (fromList [5, 3, 8]) == [3, 5, 8]

/-! ## 6. deriving：自動生成實例

`deriving` 讓編譯器自動實作常用型別類別：
`Repr`（印值）、`BEq`（== 比較）、`Hashable`（雜湊）、`Inhabited`（預設值）。 -/

structure Point where
  x : Float
  y : Float
  deriving Repr, BEq

#eval ({ x := 1.0, y := 2.0 } : Point) == ({ x := 1.0, y := 2.0 } : Point)
#eval ({ x := 1.0, y := 2.0 } : Point) == ({ x := 1.0, y := 9.0 } : Point)

inductive Color where
  | red | green | blue
  deriving Repr, BEq, Inhabited

#eval Color.red
#eval Color.green == Color.blue
#eval (default : Color) -- Inhabited：有預設值

/-! ## 7. namespace 與 section：整理程式碼

- `namespace X ... end X`：把名字收進 `X.` 底下，可用點語法呼叫
- `section ... end`：只劃分作用域（例如讓變數在範圍內可見），不改變命名 -/

namespace Geometry

structure Rect where
  w : Float
  h : Float

def area (r : Rect) : Float := r.w * r.h

end Geometry

#eval Geometry.area { w := 2.0, h := 3.0 }
#eval ({ w := 2.0, h := 3.0 } : Geometry.Rect) |> Geometry.area

open Geometry -- open 之後可省略前綴

#eval area { w := 4.0, h := 5.0 }

/-! ## 8. 計算圖：把第 5 章的 HashMap 跟自訂型別組合

一個小統計：字串出現次數。 -/

def wordCount (words : List String) : Std.HashMap String Nat :=
  words.foldl (fun m w =>
    let c := m.getD w 0
    m.insert w (c + 1)) {}

#eval (wordCount ["a", "b", "a", "a", "b"]).getD "a" 0
#eval (wordCount ["a", "b", "a"]).toList

/-! 重點回顧：

1. `structure` 乘積、`inductive` 總和——兩者組成 ADT
2. `{ b with 欄位 := 新值 }` 部分更新；`⟨...⟩` 模式解構
3. 遞迴型別定義資料結構；樹的演算法跟著樹的形狀走
4. `deriving Repr, BEq, ...` 自動生成實例
5. `namespace` 收名稱、`open` 省前綴、`section` 劃作用域

下一章：型別類別——讓泛型函數「對能用的型別才開放」。 -/
