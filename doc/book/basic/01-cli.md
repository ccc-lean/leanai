# 用 leanrepl 學 Lean 基礎語法

- **前置**：已建置 leanai（見 [00-getting-started](../../tutorial/00-getting-started.md)）
- **學完能做什麼**：在交談式環境中即時定義函數、寫迴圈與遞迴、自訂型別、
  呼叫與組合函數——所有片段都可直接貼進 REPL 執行

## 為什麼用 REPL 學 Lean？

Lean 是編譯語言，傳統上要「改檔案 → `lake build` → 執行」才能看到結果，
回饋慢。leanai 內建的交談式環境 `leanrepl` 把流程縮短成一行一回饋：

```bash
lake build leanrepl
.lake/build/bin/leanrepl
```

```
Lean 交談式環境（同一狀態逐行求值）
  :{ … :} 多行輸入、:import <模組> 匯入、:reset 重置、:q 離開
lean>
```

REPL 內建指令一覽：

| 指令 | 作用 |
|---|---|
| `:q`（`:quit`） | 離開 |
| `:{` … `:}` | 多行輸入區塊（跨行定義必用） |
| `:reset` | 重置環境（清掉所有定義） |
| `:import <模組>` | 重載環境並匯入模組（如 `:import Tensor`） |
| `:load <檔案>` | 讀入 `.lean` 檔案內容並執行 |
| `:history` | 顯示輸入歷史 |
| `:help` | 顯示說明 |

**重要規則**：單行指令直接輸入；凡是**跨行**的定義或敘述，
都要用 `:{` 開頭、`:}` 結尾包起來，整塊送出後一次求值。
啟動時也可預載模組：`.lake/build/bin/leanrepl --module Ct --module Tensor`。

## 1. 算式與型別：`#eval` 與 `#check`

`#eval` 求值並印出結果，`#check` 只看型別。Lean 的整數字面值會依上下文
決定型別，要指定時寫 `(1 : Nat)`：

```
lean> #eval 1 + 2 * 3
7
lean> #check (1 : Nat)
1 : Nat
lean> #check ("hi", 3)
("hi", 3) : String × Nat
```

常用型別：`Nat`（非負整數）、`Int`（整數）、`Float`（浮點數）、
`Bool`（true/false）、`String`。Pair 用 `(a, b)`，取分量用 `.1`、`.2`：

```
lean> #eval ("abc", 7).1
"abc"
lean> #eval if 3 > 2 then "大" else "小"
"大"
```

`if ... then ... else` 是「運算式」，有值、可回傳——這和 Python 的
敘述式 if 不同。

## 2. 定義函數：`def`

單行定義直接輸入。慣例寫明參數與回傳型別：

```
lean> def square (n : Nat) : Nat := n * n
lean> #eval square 7
49
```

冒號前是「參數與型別」，`:=` 右邊是本體。型別可以省略（Lean 會推導），
但寫出來的好處是：型別錯了會立刻在該行報錯，而不是蔓延到別處。

泛型函數用 `{α : Type}` 宣告型別參數（花括號 = 隱式參數，呼叫時不用給）：

```
lean> :{
...> def applyTwice {α : Type} (f : α → α) (x : α) : α := f (f x)
...> :}
lean> #eval applyTwice (· * 3) 5
45
```

`(· * 3)` 是匿名函數 `fun x => x * 3` 的縮寫（`·` 佔位每個底線位置）。

## 3. 模式匹配與遞迴

Lean 沒有 `while` 之外的顯式迴圈時，遞迴就是主要的循環手段。
多行定義用 `:{ ... :}`：

```
lean> :{
...> def fact : Nat → Nat
...>   | 0 => 1
...>   | n + 1 => (n + 1) * fact n
...> :}
lean> #eval fact 10
3628800
```

`| 模式 => 結果` 逐行分支，由上往下比對。`n + 1` 模式表示「任何大於 0 的
數，綁定前驅 n」——這是 Lean 處理自然數遞迴的慣用寫法（`Nat` 是皮亞諾
編碼，0 與後繼，不是機器字）。

經典的 Fibonacci：

```
lean> :{
...> def fib : Nat → Nat
...>   | 0 => 0
...>   | 1 => 1
...>   | n + 2 => fib (n + 1) + fib n
...> :}
lean> #eval (List.range 10).map fib
[0, 1, 1, 2, 3, 5, 8, 13, 21, 34]
```

兩個函數**互相呼叫**要用 `mutual ... end` 包起來：

```
lean> :{
...> mutual
...>   def isEven : Nat → Bool
...>     | 0 => true
...>     | n + 1 => isOdd n
...>   def isOdd : Nat → Bool
...>     | 0 => false
...>     | n + 1 => isEven n
...> end
...> :}
lean> #eval (List.range 6).map isEven
[true, false, true, false, true, false]
```

## 4. 迴圈：`do`、`for`、`while`

Lean 也有真正的命令式迴圈：在 `do` 區塊中用 `let mut`（可變變數）、
`for`、`while`。因為要跨行，記得包 `:{ ... :}`：

```
lean> :{
...> def sumTo (n : Nat) : Nat := Id.run do
...>   let mut s := 0
...>   for i in [1:n+1] do
...>     s := s + i
...>   return s
...> :}
lean> #eval sumTo 100
5050
```

- `[1:n+1]` 是範圍 `1, 2, ..., n`（不含右端，同 Python 的 `range(1, n+1)`）
- `Id.run` 把純運算包成 `do` 區塊（`def` 本體裡寫命令式程式碼的固定搭檔）

`while` 迴圈——著名的 Collatz 猜想步數：

```
lean> :{
...> def collatzSteps (start : Nat) : Nat := Id.run do
...>   let mut n := start
...>   let mut k := 0
...>   while n != 1 do
...>     n := if n % 2 == 0 then n / 2 else 3 * n + 1
...>     k := k + 1
...>   return k
...> :}
lean> #eval collatzSteps 27
111
```

`do` 區塊也可直接跟在 `#eval` 後面當一次性腳本：

```
lean> :{
...> #eval do
...>   let xs := [1, 2, 3, 4, 5]
...>   return (xs.filter (fun x => x % 2 == 1)).map (· * 10)
...> :}
[10, 30, 50]
```

## 5. 呼叫與組合：管線、高階函數

函數就是值，可以當參數傳。串接運算子 `|>` 讓資料流向從左到右讀，
寫資料處理管線最自然：

```
lean> :{
...> def divides (d n : Nat) : Bool := n % d == 0
...> def isPrime (n : Nat) : Bool :=
...>   n >= 2 && (List.range (n - 2)).all (fun i => !divides (i + 2) n)
...> :}
lean> #eval (List.range 20).filter isPrime
[2, 3, 5, 7, 11, 13, 17, 19]
lean> #eval [1,2,3,4].filter isEven |>.map square |>.foldl (· + ·) 0
20
```

常用的集合操作：`map`（逐項轉換）、`filter`（篩選）、`foldl`
（累積折疊，同 Python 的 `functools.reduce`）、`all`/`any`。

## 6. 資料結構：List、Array、Option

- `List a`：單向鏈結串列（`[1, 2, 3]`），函式語言的主力
- `Array a`：可變長陣列（`#[1, 2, 3]`），效能導向
- `Option a`：`some x` 或 `none`——「可能有值」，取代 null

```
lean> #eval (some 42).getD 0
42
lean> #eval none.getD (0 : Int)
0
lean> #eval [1, 2, 3].length
3
lean> #eval #[10, 20, 30][1]
20
```

`getD` 是「取值，沒有就用預設」——強迫你正面處理沒值的情況，
這就是 Lean 沒有空指標例外的原因。

## 7. 自訂型別：`structure` 與 `inductive`

`structure` 是產品型別（多個欄位），類似 Python 的 `dataclass`：

```
lean> :{
...> structure Book where
...>   title : String
...>   price : Int
...> :}
lean> #eval ({ title := "Lean", price := 500 } : Book).price
500
```

`inductive` 是總和型別（多個建構子），配模式匹配使用：

```
lean> :{
...> inductive Shape where
...>   | circle (r : Float)
...>   | rect (w h : Float)
...> :}
lean> :{
...> def area : Shape → Float
...>   | .circle r => 3.14159 * r * r
...>   | .rect w h => w * h
...> :}
lean> #eval area (.circle 2.0)
12.566360
lean> #eval area (.rect 3.0 4.0)
12.000000
```

`.circle` 的前置點表示「在 `Shape` 命名空間裡找建構子」，不用寫全名
`Shape.circle`。要自訂顯示格式就實作 `ToString` 實例：

```
lean> :{
...> structure Point where
...>   x : Float
...>   y : Float
...> :}
lean> :{
...> instance : ToString Point where
...>   toString p := s!"({p.x}, {p.y})"
...> :}
lean> #eval ({ x := 1.0, y := 2.0 } : Point)
(1.000000, 2.000000)
```

`s!"..."` 是字串插值，`{}` 內可放任意運算式（同 Python f-string）。

## 8. 證明初體驗：Lean 為何特別

Lean 同時是程式語言與證明助理。在 REPL 裡就能體驗——宣告一個事實，
讓 `simp` 自動證明：

```
lean> example : 1 + 1 = 2 := by simp
```

沒有輸出就是證明成功（報錯才是失敗）。這行宣告了「1 + 1 = 2」這個
定理並当场驗證，編譯器保證無誤。往下走就是 Lean 的證明世界，
本篇只先開一扇窗。

## 9. 匯入專案套件：把 REPL 當計算器玩整個 leanai

```
lean> :import Tensor
已匯入 Tensor（環境重載，先前定義已清空）
lean> #eval (Tensor.NDArray.eye 2).shape
#[2, 2]
```

```
lean> :import Ct
lean> #check Ct.SAT
Ct.SAT : Ct.NPProblem Ct.CNF (Array Bool)
```

`#check` 能查任何已匯入模組的型別與定義；配合 `:reset` 隨時歸零重來。

## 10. 常見錯誤速查

| 錯誤訊息 | 原因 | 解法 |
|---|---|---|
| `unexpected end of input` | 跨行定義沒包 `:{ ... :}` | 區塊用 `:{` 開頭、`:}` 結尾 |
| `Unknown identifier 'x'` | `:reset`／`:import` 清掉了先前的定義 | 重新定義；import 會重載環境 |
| `type class instance expected` | 字面值型別無法決定 | 加標註：`(1 : Int)` |
| `missing cases`／非窮盡匹配 | `match` 少了分支 | 補上萬用分支 `| _ => ...` |
| `expected command` | 多行區塊中混入了 `:}` 之外的誤送 | 檢查每行開頭縮排與指令 |

## 下一步

- 繼續本書：[02-types.md](02-types.md)——型別系統（第 2 章起改用
  `lake env lean` 執行完整程式檔，見 [code/](code/)）
- 系列教學：[00 入門](../../tutorial/00-getting-started.md) →
  [01 Tensor](../../tutorial/01-tensor.md) → [02 DataFrame](../../tutorial/02-dataframe.md)
- 在 REPL 中 `:import` 任何 `lake build` 過的模組，用 `#check` 探索 API
- Cli 框架本身（選項解析、REPL）的原始碼在 `util/cli/`，
  REPL 實作見 `util/cli/Cli/Repl.lean` 與 `util/cli/Cli/LeanRepl.lean`
