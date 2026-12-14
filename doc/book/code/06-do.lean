/-!
# 第六章：do 記法——命令式風格

- 前一章：[05-data.lean](05-data.lean)
- 執行：`lake env lean doc/book/code/06-do.lean`

Lean 本質是函式語言，但也提供完整的命令式語法：`do` 區塊、
可變變數 `let mut`、`for`、`while`、`if`。寫演算法時這種風格
往往最直觀。純運算用 `Id.run do` 包起來。
-/

/-! ## 1. 第一個 do 區塊

`Id.run do` 的意思是：把一串依序執行的步驟包成一個純運算。
`let mut` 宣告「可以重新指定」的變數，賦值用 `:=`： -/

def sumTo (n : Nat) : Nat := Id.run do
  let mut s := 0
  for i in [1:n+1] do
    s := s + i
  return s

#eval sumTo 100
#eval sumTo 0

/-! 對照第四章的遞迴版 `sumList`——兩種風格是同一件事的兩種寫法。
命令式版本通常更好懂，函式版本更容易證明正確。 -/

/-! ## 2. for 迴圈的各種形狀 -/

def countEvens (xs : List Nat) : Nat := Id.run do
  let mut c := 0
  for x in xs do -- 對串列逐項
    if x % 2 == 0 then
      c := c + 1
  return c

#eval countEvens [1, 2, 3, 4, 5, 6]

def sumPairs (ps : List (Nat × Nat)) : Nat := Id.run do
  let mut s := 0
  for (a, b) in ps do -- 對 Pair 解構
    s := s + a + b
  return s

#eval sumPairs [(1, 2), (3, 4)]

def sumArray (xs : Array Nat) : Nat := Id.run do
  let mut s := 0
  for i in [0:xs.size] do -- 對索引迴圈
    s := s + xs[i]!
  return s

#eval sumArray #[10, 20, 30]

/-! ## 3. while 迴圈

條件成立就一直跑。經典例子：輾轉相除法求最大公因數。 -/

def gcd (a b : Nat) : Nat := Id.run do
  let mut a := a
  let mut b := b
  while b != 0 do
    let r := a % b
    a := b
    b := r
  return a

#eval gcd 48 36
#eval gcd 17 5

/-! 注意 `let mut a := a`：用參數 a 的值蓋掉一個新的可變 a——
常見的「把輸入變成工作變數」起手式。

另一個經典：Collatz 步數（第一章見過，這裡正式登場）。 -/

def collatzSteps (start : Nat) : Nat := Id.run do
  let mut n := start
  let mut k := 0
  while n != 1 do
    n := if n % 2 == 0 then n / 2 else 3 * n + 1
    k := k + 1
  return k

#eval collatzSteps 27

/-! ## 4. break 與 continue -/

def firstPrimeAfter (n : Nat) : Nat := Id.run do
  let mut m := n + 1
  while true do
    let mut isPrime := true
    for d in [2:m] do
      if m % d == 0 then
        isPrime := false
        break -- 跳出 for
    if isPrime then
      break -- 跳出 while
    m := m + 1
  return m

#eval firstPrimeAfter 10
#eval firstPrimeAfter 13

def sumOdd (xs : List Nat) : Nat := Id.run do
  let mut s := 0
  for x in xs do
    if x % 2 == 0 then
      continue -- 跳過這一項
    s := s + x
  return s

#eval sumOdd [1, 2, 3, 4, 5]

/-! ## 5. do 裡的 match 與多層邏輯 -/

def fizzbuzzOne (n : Nat) : String := Id.run do
  if n % 15 == 0 then return "FizzBuzz"
  if n % 3 == 0 then return "Fizz"
  if n % 5 == 0 then return "Buzz"
  return toString n

def fizzbuzz (n : Nat) : List String :=
  (List.range n).map (fun i => fizzbuzzOne (i + 1))

#eval fizzbuzz 15

/-! ## 6. do 區塊的值

`do` 本身也是運算式——最後一行就是整個區塊的值： -/

#eval Id.run do
  let a := 10
  let b := 32
  a + b -- 42

/-! 也可以用 `#eval do` 直接寫一次性腳本（不用 Id.run，
因為 `#eval` 本身就允許 do）： -/

#eval do
  let names := ["Alice", "Bob", "Cindy"]
  let scores := [90, 85, 77]
  let pairs := names.zip scores
  return pairs.filter (fun (p : String × Nat) => p.2 >= 85)

/-! ## 7. 何時用 do、何時用遞迴？

| 情境 | 建議 |
|---|---|
| 對資料結構逐項轉換/篩選 | map/filter/foldl（函式風） |
| 有明確狀態要逐步更新的演算法 | do + let mut |
| 數學歸納式定義（fib、樹） | 遞迴 |
| 過早最佳化 | 都不用，先寫對 |

Lean 兩種風格並存——**會互相翻譯**：`for` 迴圈本來就是 fold 的語法糖。
挑當下最好懂的那個。

重點回顧：

1. `Id.run do` 包純命令式運算；`let mut` 可變變數
2. `for x in xs`、`for (a, b) in ps`、`for i in [0:n]` 三種形狀
3. `while`、`break`、`continue` 齊全
4. do 區塊是運算式，最後一行是值

下一章：自訂型別——structure 與 inductive 的完整能力。 -/
