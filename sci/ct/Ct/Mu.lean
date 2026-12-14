import Ct.Turing

/-
  Mu — μ-遞迴函數（Kleene 語法樹）與解釋器

  複製自 /Users/Shared/ccc/project/lean/turing/（Turing/Recursive.lean 與
  Turing/Mu.lean），命名空間改為 `Ct.Mu`，與 leanai 的 `Ct.Turing`
  （單帶圖靈機）分開放置。

  函數以串列為輸入、自然數為輸出（可能失敗）。
  解釋器以燃料（fuel）限制遞迴深度，因此是全函數，可用 `#guard` 檢驗。

  六個原語：zero、succ、proj、comp、prec（原始遞迴）、mu（μ 搜尋）。
  另附 addCode、mulCode 與 μ 搜尋的整數平方根範例。
-/

namespace Ct.Mu

/-- μ-遞迴函數的 Kleene 語法樹。 -/
inductive Code where
  | zero                          -- 常數 0（忽略輸入）
  | succ                          -- 後繼：取第一個輸入 n ↦ n+1
  | proj (i : Nat)                -- 投影 xs ↦ xs[i]
  | comp (f : Code) (gs : List Code)  -- 合成：xs ↦ f [g₁ xs, …, gₖ xs]
  | prec (f g : Code)             -- 原始遞迴（第一個輸入為遞迴變數）
  | mu (f : Code)                 -- μ 搜尋：xs ↦ 最小的 n 使 f (n :: xs) = 0

/-- 以燃料 fuel 解釋執行 c 於輸入 xs。燃料耗盡回傳 none。 -/
def eval : Nat → Code → List Nat → Option Nat
  | 0, _, _ => none
  | _ + 1, .zero, _ => some 0
  | _ + 1, .succ, xs => (xs.head?).map (· + 1)
  | _ + 1, .proj i, xs => xs[i]?
  | fuel + 1, .comp f gs, xs =>
    match gs.mapM (fun g => eval fuel g xs) with
    | some vs => eval fuel f vs
    | none => none
  | fuel + 1, .prec f g, xs =>
    match xs with
    | [] => none
    | 0 :: ys => eval fuel f ys
    | (n + 1) :: ys =>
      match eval fuel (.prec f g) (n :: ys) with
      | some r => eval fuel g (n :: r :: ys)
      | none => none
  | fuel + 1, .mu f, xs =>
    -- 由小到大搜尋：n 為目前嘗試的值，k 為剩餘的搜尋預算
    let rec search (n k : Nat) : Option Nat :=
      match k with
      | 0 => none
      | j + 1 =>
        match eval fuel f (n :: xs) with
        | some 0 => some n
        | _ => search (n + 1) j
    search 0 fuel

/-- 加法 add(x, y) = x + y；輸入 [x, y]。
    prec：R(x, 0) = x；R(x, y+1) = succ(R(x, y))。 -/
def addCode : Code := .prec (.proj 0) (.comp .succ [.proj 1])

/-- 乘法 mul(x, y) = x·y；輸入 [x, y]。
    prec：R(x, 0) = 0；R(x, y+1) = add(R(x, y), x)。 -/
def mulCode : Code := .prec .zero (.comp addCode [.proj 1, .proj 2])

/-- 前驅 pred(n) = n − 1（0 ↦ 0）：prec zero (proj 0)，輸入 [n]。 -/
def predCode : Code := .prec .zero (.proj 0)

/-- 截斷減法 x ∸ y = max(x − y, 0)：prec (proj 0) (comp pred [proj 1])，
    輸入 [y, x]（遞迴變數在第一個參數）。 -/
def monusCode : Code := .prec (.proj 0) (.comp predCode [.proj 1])

/-- 整數平方根 ⌊√x⌋ = μ n. ((x+1) ∸ (n+1)²) = 0，輸入 [x]。 -/
def isqrtCode : Code :=
  .mu (.comp monusCode
    [ .comp mulCode [.comp .succ [.proj 0], .comp .succ [.proj 0]],
      .comp .succ [.proj 1] ])

/-- 用 μ 搜尋計算整數平方根（有限燃料）。 -/
def isqrtMu (x : Nat) : Option Nat := eval 1000 isqrtCode [x]

/-- μ 運算子的原生寫法：從 n 開始找最小的 p n 為真的值（無界搜尋，partial）。 -/
partial def leastFrom (p : Nat → Bool) (n : Nat) : Nat :=
  if p n then n else leastFrom p (n + 1)

/-- 用 Lean 原生的 μ 寫的整數平方根：最小的 n 使 x < (n+1)²。 -/
def isqrtNative (x : Nat) : Nat := leastFrom (fun n => decide (x < (n + 1) * (n + 1))) 0

/-! ## 檢驗（#guard：無輸出即通過） -/

-- 前驅與截斷減法
#guard (List.range 20).all (fun n => eval 100 predCode [n] == some (n - 1))
#guard (List.range 15).all (fun x => (List.range 15).all (fun y =>
  eval 200 monusCode [y, x] == some (x - y)))

-- 加法與乘法：對 0…10 的所有組合
#guard (List.range 11).all (fun x => (List.range 11).all (fun y =>
  eval 1000 addCode [x, y] == some (x + y)))
#guard (List.range 11).all (fun x => (List.range 11).all (fun y =>
  eval 1000 mulCode [x, y] == some (x * y)))

-- μ 搜尋：常數 0 的最小根為 0；後繼永不為 0 → 搜尋失敗
#guard eval 100 (.mu .zero) [] == some 0
#guard eval 50 (.mu .succ) [] == none

-- μ 搜尋版整數平方根與 Lean 原生版一致（0…200）
#guard (List.range 201).all (fun x => isqrtMu x == some (isqrtNative x))

-- 已知值
#guard isqrtMu 0 == some 0
#guard isqrtMu 15 == some 3
#guard isqrtMu 16 == some 4
#guard isqrtMu 99 == some 9
#guard isqrtMu 100 == some 10

-- 燃料不足時回傳 none，而不是錯誤的答案
#guard isqrtMu 10000 == none

end Ct.Mu
