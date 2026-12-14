# 第四章：模式匹配與遞迴

> **執行本章完整程式**：`lake env lean doc/book/code/04-recursion.lean`

- **前一章**：[03-functions.md](03-functions.md)
- **本章程式**：[code/04-recursion.lean](code/04-recursion.lean)

Lean 沒有 `for`/`while` 也能寫出一切循環——靠**模式匹配 + 遞迴**。
這是函數語言的正統思維：把「迴圈」寫成「問題變小一號的自己」。
命令式迴圈（`do`/`for`/`while`）在第六章補充。

## 1. 多分支定義：`| 模式 => 結果`

分支由上往下比對，第一個命中的勝出。`0` 是字面值模式，
`n + 1` 是「任何大於 0 的數，並把前驅綁定成 n」：

```lean
def fact : Nat → Nat
  | 0 => 1
  | n + 1 => (n + 1) * fact n

#eval fact 10    -- 3628800
#eval fact 0     -- 1
```

`n + 1` 模式之所以可行，是因為 `Nat` 的內部表示就是
`0, 1, 2, ...` 每個數都是「前一個數的後繼」（皮亞諾編碼）。

## 2. 對結構做匹配：List

串列有兩種形狀：空 `[]` 或「頭 :: 尾」`x :: xs`。
對形狀匹配，就是對資料結構的遞迴：

```lean
def sumList : List Nat → Nat
  | [] => 0
  | x :: xs => x + sumList xs

def lastOf : List Nat → Option Nat
  | [] => none
  | [x] => some x          -- 嵌套模式：恰好一個元素
  | _ :: xs => lastOf xs

#eval sumList [1, 2, 3, 4]   -- 10
#eval lastOf [1, 2, 3, 4]    -- some 4
#eval lastOf []              -- none
```

注意 `lastOf` 的回傳型別是 `Option Nat`：空串列沒有「最後一個」，
用 `none` 表達——**型別系統強迫呼叫者處理這種情況**。

## 3. 對 Pair 與巢狀結構匹配

```lean
def pairSum : Nat × Nat → Nat
  | (a, b) => a + b

def swap {α β : Type} : α × β → β × α
  | (a, b) => (b, a)

#eval pairSum (3, 4)    -- 7
#eval swap (1, "一")     -- ("一", 1)
```

## 4. 多條件：if/else 鏈

模式匹配適合「形狀」，範圍判斷適合 if/else 鏈：

```lean
def classify (n : Int) : String :=
  if n < 0 then "負"
  else if n == 0 then "零"
  else "正"
```

## 5. 相互遞迴：`mutual ... end`

兩個函數互呼叫時，Lean 需要一起看見它們：

```lean
mutual
  def isEven : Nat → Bool
    | 0 => true
    | n + 1 => isOdd n
  def isOdd : Nat → Bool
    | 0 => false
    | n + 1 => isEven n
end

#eval (List.range 6).map isEven   -- [true, false, true, false, true, false]
```

## 6. 對多個參數同時匹配

`zipWith` 把兩個串列逐項合併——同時對兩個參數的形狀匹配：

```lean
def zipWith {α β γ : Type} (f : α → β → γ) : List α → List β → List γ
  | [], _ => []
  | _, [] => []
  | x :: xs, y :: ys => f x y :: zipWith f xs ys

#eval zipWith (· + ·) [1, 2, 3] [10, 20, 30]   -- [11, 22, 33]
```

## 7. 實務技巧：以燃料換取停機

Lean 要求所有 def **證明會停機**。遞迴呼叫 `xs.filter (· < p)` 這種
「新串列不是原串列的字尾」的寫法，Lean 看不出它會變小。
常見解法：加一個 `fuel` 參數，每次遞迴減一——結構上必然停機。

quick sort：取頭為基準，小的放左、大的放右，合起來：

```lean
def qsort : Nat → List Nat → List Nat
  | 0, _ => [] -- 燃料耗盡（理論上不會發生）
  | _ + 1, [] => []
  | fuel + 1, p :: xs =>
    qsort fuel (xs.filter (· < p)) ++ [p] ++ qsort fuel (xs.filter (· >= p))

#eval qsort 10 [5, 2, 8, 1, 9, 3]   -- [1, 2, 3, 5, 8, 9]
```

呼叫時給足燃料（串列長度 + 1）即可。另有 `termination_by` 可以正式
指定「遞減測度」，屬於進階主題，這裡先掌握 fuel 慣用法。

## 8. 內建排序

Lean 內建 `mergeSort`（穩定排序，吃「回傳 Bool 的比較函數」）：

```lean
#eval [5, 2, 8, 1].mergeSort (· < ·)   -- [1, 2, 5, 8]
```

## 重點回顧

1. `| 模式 => 結果` 多分支定義；`0` / `n + 1` 是 Nat 的兩種形狀
2. List 的兩種形狀：`[]` 與 `x :: xs`；嵌套模式可精確匹配長度
3. 沒有值的情況用 `Option` 表達
4. 相互遞迴用 `mutual`
5. 停機性是 Lean 的硬要求；不結構的遞迴用 fuel 參數

**下一章**：[05-data.md](05-data.md)——內建資料結構總覽。
