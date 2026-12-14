# 第七章：自訂型別——structure 與 inductive

> **執行本章完整程式**：`lake env lean doc/book/code/07-custom-types.lean`

- **前一章**：[06-do.md](06-do.md)
- **本章程式**：[code/07-custom-types.lean](code/07-custom-types.lean)

Lean 的型別定義只有兩種，卻足夠表達一切資料結構：

- `structure`：**乘積型別**——「同時有 A 和 B」（欄位）
- `inductive`：**總和型別**——「是 A 或 B 或 C」（建構子）

兩者組合起來，就是所謂的「代數資料型別」（ADT）。

## 1. structure：把相關資料綁在一起

```lean
structure Book where
  title : String
  price : Int

#eval ({ title := "Lean 入門", price := 500 } : Book).price   -- 500
```

`{ b with 欄位 := 新值 }` 只改部分欄位；角括號 `⟨...⟩` 在模式中解構：

```lean
def discount (b : Book) (pct : Nat) : Book :=
  { b with price := b.price * (100 - pct) / 100 }

def isCheap : Book → Bool
  | ⟨_, price⟩ => price < 300

#eval (discount { title := "Lean 入門", price := 500 } 20).price   -- 400
```

## 2. inductive：多個「可能是」

`Shape` 有兩種形狀：圓（帶半徑）與矩形（帶寬高）。
每個建構子可以帶參數：

```lean
inductive Shape where
  | circle (r : Float)
  | rect (w h : Float)

def area : Shape → Float
  | .circle r => 3.14159 * r * r
  | .rect w h => w * h

#eval area (.circle 2.0)    -- 12.566360
#eval area (.rect 3.0 4.0)  -- 12.000000
```

`.circle` 的前置點：在 `Shape` 命名空間裡找建構子，不用寫全名。

## 3. 遞迴型別：二元樹

型別可以引用自己——資料結構就是這樣定義的。
標準函式庫的 `List` 其實就是一個遞迴 inductive：

```lean
inductive Tree where
  | leaf                            -- 空樹
  | node (l : Tree) (v : Nat) (r : Tree)  -- 左子樹、值、右子樹

def sumT : Tree → Nat
  | .leaf => 0
  | .node l v r => sumT l + v + sumT r

def heightT : Tree → Nat
  | .leaf => 0
  | .node l _ r => 1 + max (heightT l) (heightT r)

def exTree : Tree := .node (.node .leaf 2 .leaf) 5 (.node .leaf 3 .leaf)

#eval sumT exTree       -- 10
#eval heightT exTree    -- 2
```

對樹遞迴就是對「左、右兩棵更小的樹」遞迴——
**資料結構的形狀直接決定了演算法的形狀**。

## 4. 泛型型別：`GTree α` 裝任何東西

```lean
inductive GTree (α : Type) where
  | leaf
  | node (l : GTree α) (v : α) (r : GTree α)

def gsize {α : Type} (t : GTree α) : Nat :=
  match t with
  | .leaf => 0
  | .node l _ r => 1 + gsize l + gsize r

#eval gsize (.node (.leaf) "a" (.leaf) : GTree String)   -- 1
```

## 5. 二元搜尋樹：資料結構 + 不變式

把「左小右大」的規則寫進插入函數——型別管形狀，函數管規則：

```lean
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
-- [1, 2, 3, 4, 5, 8, 9]
```

## 6. deriving：自動生成實例

`deriving` 讓編譯器自動實作常用型別類別：
`Repr`（印值）、`BEq`（== 比較）、`Hashable`（雜湊）、`Inhabited`（預設值）：

```lean
structure Point where
  x : Float
  y : Float
  deriving Repr, BEq

#eval ({ x := 1.0, y := 2.0 } : Point) == ({ x := 1.0, y := 2.0 } : Point)  -- true

inductive Color where
  | red | green | blue
  deriving Repr, BEq, Inhabited

#eval Color.green == Color.blue   -- false
#eval (default : Color)           -- Color.red
```

## 7. namespace 與 section

- `namespace X ... end X`：把名字收進 `X.` 底下，可用點語法呼叫
- `section ... end`：只劃分作用域，不改變命名
- `open X`：之後省略 `X.` 前綴

```lean
namespace Geometry

structure Rect where
  w : Float
  h : Float

def area (r : Rect) : Float := r.w * r.h

end Geometry

#eval Geometry.area { w := 2.0, h := 3.0 }   -- 6.000000

open Geometry
#eval area { w := 4.0, h := 5.0 }            -- 20.000000
```

## 8. 組合應用：字數統計

自訂型別 + HashMap + foldl 的綜合練習：

```lean
def wordCount (words : List String) : Std.HashMap String Nat :=
  words.foldl (fun m w =>
    let c := m.getD w 0
    m.insert w (c + 1)) {}

#eval (wordCount ["a", "b", "a", "a", "b"]).getD "a" 0   -- 3
```

## 重點回顧

1. `structure` 乘積、`inductive` 總和——兩者組成 ADT
2. `{ b with 欄位 := 新值 }` 部分更新；`⟨...⟩` 模式解構
3. 遞迴型別定義資料結構；樹的演算法跟著樹的形狀走
4. `deriving Repr, BEq, ...` 自動生成實例
5. `namespace` 收名稱、`open` 省前綴、`section` 劃作用域

**下一章**：[08-classes.md](08-classes.md)——型別類別。
