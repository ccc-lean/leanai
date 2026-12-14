/-!
# 第九章：Monad——do 記法的本質

- 前一章：[08-classes.lean](08-classes.lean)
- 執行：`lake env lean doc/book/code/09-monads.lean`

第六章的 `do` 一直是「命令式語法」。這一章揭開底牌：`do` 是
**Monad 的通用語法糖**。理解 Monad 不需要範疇論——只需要三個問題：

1. 怎麼把一個純值放進效果世界？（`pure`）
2. 怎麼把「效果世界裡的值」接給下一個計算？（`bind`，寫作 `←`）
3. 為什麼這樣就能表達「可能失敗」「依序執行」「讀寫狀態」？
-/

/-! ## 1. `←` 是什麼？

do 區塊裡的 `let x ← e` 把「包裝過的值」拆開使用。
`←` 就是 bind 運算：它接得住什麼，取決於 do 區塊的 Monad。 -/

/-! ### Option：可能失敗的順接

只要其中一步是 `none`，後面全部短路——這就是 Option Monad： -/

def halve (n : Nat) : Option Nat :=
  if n % 2 == 0 then some (n / 2) else none

def quarter (n : Nat) : Option Nat := do
  let h ← halve n
  let q ← halve h
  return q

#eval quarter 20 -- 20 → 10 → 5
#eval quarter 7 -- halve 7 = none → 全鏈變 none
#eval quarter 4 -- 4 → 2 → 1

/-! 用 Python 對照：這是「任一步傳回 None 就整體回 None」的
自動化，不用手寫三層 if。

命令式感覺的程式碼，展開後其實是巢狀 match：

```lean
match halve n with
| none => none
| some h => match halve h with
  | none => none
  | some q => some q
```
-/

/-! ### Except：失敗時帶著原因

和 Option 同構，只是 `none` 換成 `.error 訊息`： -/

def safeDiv (a b : Int) : Except String Int :=
  if b == 0 then .error "除以零" else .ok (a / b)

def calcDemo : Except String Int := do
  let a ← safeDiv 100 4
  let b ← safeDiv a 5
  return b * 10

#eval calcDemo -- .ok 50
#eval safeDiv 1 0
#eval (do let a ← safeDiv 100 0; return a : Except String Int) -- 短路成 error

/-! ## 2. `pure`：把純值放進效果世界 -/

#eval (pure 42 : Option Nat)
#eval (pure 42 : Except String Nat)

/-! `pure x` 說「這一步沒有效果，只是個值」。
在 `return` 之前如果已經有值要回傳，兩者等價
（Lean 的 `return` 本身就是「pure 之後結束」）。 -/

/-! ## 3. `>>=`：bind 運算子的本尊

`do` 只是 `>>=` 的語法糖。下面的兩種寫法完全等價： -/

#eval (quarter 20)
#eval (halve 20) >>= halve >>= halve -- bind 鏈
#check (· >>= ·)

/-! `e₁ >>= e₂`：執行 e₁，成功則把值交給 e₂，失敗則整體失敗。
「依序執行、中途短路」八個字，就是 Monad 的全部語意。 -/

/-! ## 4. 同一個 do，不同效果

關鍵洞察：**do 區塊的寫法不變，換 Monad 就換行為**。

- `Option`：任何一步 none → 整體 none
- `Except ε`：任何一步 error → 整體 error（帶訊息）
- `Id`：就是普通順序執行（第六章的 `Id.run do`）
- `IO`：每一步都有真實世界的副作用（下一章）

再看 StateT：在上述任何效果之上**加一層可變狀態**。 -/

/-! ### StateT：帶狀態的計算

`StateT σ m α`：計算過程中可以讀改一個 σ 型別的狀態。 -/

#eval (StateT.run (do
  modify (· + 1)
  modify (· * 10)
  return "done") 5) -- 起始狀態 5 → 6 → 60；回傳 ("done", 60)

def stackOps : StateT Nat (Except String) Nat := do
  let cur ← get
  if cur == 0 then throw "狀態為 0，不能除"
  modify (· / cur)
  get

#eval (StateT.run stackOps 2) -- 2 / 2 = 1
#eval (StateT.run stackOps 0) -- Except 層攔截錯誤
#eval (StateT.run (do modify (· * 2); stackOps) 3) -- 3→6, 6/6=1

/-! `stackOps` 自己不關心底下墊了什麼：單獨跑時是純狀態機，
包進 `Except` 後自動獲得失敗處理。這種「效果可以堆疊」的設計，
就是 Monad 轉換器（monad transformer）。

### List：分支的可能（用 flatMap 手寫）

List 也有「多重結果」語意，不過 4.36 的核心函式庫沒有給 List 裝
Monad 實例，用 `flatMap` 手寫等價運算： -/

#eval [1, 2, 3].flatMap (fun x => [x, -x]) -- 每個值分裂成正負兩個
#eval [1, 2].flatMap (fun x => ([10, 20]).map (fun y => (x, y))) -- 笛卡爾積

/-! ## 5. 自訂 Monad 實例（進階選讀）

親手為一個簡單容器實作 Functor/Applicative/Monad，看清三層抽象： -/

inductive Pair (α : Type) where
  | mk (info : String) (value : α)

def Pair.map {α β : Type} (f : α → β) : Pair α → Pair β
  | .mk info v => .mk info (f v)

instance : Functor Pair where
  map := Pair.map

instance : Pure Pair where
  pure v := .mk "" v

instance : Bind Pair where
  bind p f :=
    match p with
    | .mk info v => match f v with
      | .mk info' v' => .mk (info ++ info') v'

#eval (show Pair Nat from .mk "初" 5) |>.map (· * 2)
#eval do
  let x ← (Pair.mk "a=" 3 : Pair Nat)
  let y ← (Pair.mk "b=" 4 : Pair Nat)
  return (x, y) -- do 也能用在自訂 Monad 上；info 字串沿途累積

/-! 有了 `Functor`（map）、`Pure`（pure）、`Bind`（bind）三個實例，
`Pair` 就自動成為 Monad，可以直接用 do-notation——
這就是抽象的力量：**介面一旦通用，語法跟著通用**。

## 重點回顧

1. `←` 是 bind；`pure` 把純值放進效果世界
2. Option/Except 的 do = 自動短路
3. 換 Monad 就換行為，do 寫法不變
4. StateT 展示「效果堆疊」：狀態 + 失敗
5. 自訂型別實作 Pure/Bind 後即可使用 do

下一章：IO——Monad 最實用的應用。 -/
