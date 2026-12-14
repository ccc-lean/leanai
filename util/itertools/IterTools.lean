/-
  IterTools — 模仿 Python `itertools` 的迭代器函式庫。

  設計：
  - `Iter α` 是拉取式（pull-based）惰性迭代器：`next?` 回傳
    `Option (元素, 剩餘迭代器)`，與 Python 的 `__next__`/`StopIteration` 對應。
  - 無限迭代器（`count`／`cycle`／`repeat`）以 `partial` 實作——它們本來就
    不停機，抽取時用 `take`／`toList` 的 fuel 上界。
  - 串流組合器（chain、islice、takewhile…）同樣惰性、逐元素推進；
  - 組合學（product、permutations、combinations…）沿用 Python 的
    輸出順序，物件化為串列後包成迭代器（Python 為惰性，此處註明差異）。

  對應表（Python → 本庫）：itertools.count → Iter.count、cycle → Iter.cycle、
  repeat → Iter.repeat、accumulate → Iter.accumulate、chain → Iter.chain、
  compress → Iter.compress、dropWhile → Iter.dropWhile、filterFalse →
  Iter.filterFalse、groupby → Iter.groupby、islice → Iter.islice、
  pairwise → Iter.pairwise、starmap → Iter.starmap、takewhile → Iter.takewhile、
  tee → Iter.tee、zip_longest → Iter.zipLongest、product → Iter.product2／
  Iter.productOf、permutations → Iter.permutations、combinations →
  Iter.combinations、combinations_with_replacement →
  Iter.combinationsWithReplacement。
-/

/-! 拉取式惰性迭代器：`next?` 給出「一個元素 + 剩餘迭代器」。（SizeOf 生成對此遞迴型別會失敗，關閉 spec。） -/
set_option genSizeOfSpec false in
inductive Iter (α : Type) where
  | mk : (Unit → Option (α × Iter α)) → Iter α

namespace Iter

/-- 取下一個元素（`StopIteration` 對應 `none`）。 -/
def next? (it : Iter α) : Option (α × Iter α) :=
  match it with
  | .mk f => f ()

/-- 任何型別都有「空迭代器」，供 `partial` 編譯確認結果型別非空。 -/
instance : Nonempty (Iter α) := ⟨mk (fun _ => none)⟩

/-- 把元素接回迭代器開頭 -/
def cons (a : α) (it : Iter α) : Iter α := mk (fun _ => some (a, it))

/-- 從串列建立 -/
def ofList (xs : List α) : Iter α := go xs
where
  go : List α → Iter α
    | [] => mk (fun _ => none)
    | x :: rest => mk (fun _ => some (x, go rest))

/-- 從陣列建立 -/
def ofArray (xs : Array α) : Iter α := ofList xs.toList

/-- 映射（`Functor` 的樣子） -/
partial def map (f : α → β) (it : Iter α) : Iter β :=
  mk (fun _ =>
    match next? it with
    | none => none
    | some (a, rest) => some (f a, map f rest))

/-- 過濾（保留 `pred` 為真者；Python 的 filter） -/
partial def filter (pred : α → Bool) (it : Iter α) : Iter α :=
  mk (fun _ =>
    let rec go (it : Iter α) : Option (α × Iter α) :=
      match next? it with
      | none => none
      | some (a, rest) => if pred a then some (a, filter pred rest) else go rest
    go it)

/-- 取前 n 個 -/
def take (it : Iter α) (n : Nat) : List α :=
  match n with
  | 0 => []
  | k + 1 =>
    match next? it with
    | none => []
    | some (a, rest) => a :: take rest k

/-- 收成串列（fuel 為上限；無限迭代器必須靠它終止） -/
def toList (it : Iter α) (fuel : Nat := 10000) : List α := take it fuel

/-- 收成陣列 -/
def toArray (it : Iter α) (fuel : Nat := 10000) : Array α := (toList it fuel).toArray

/-! ## 無限迭代器 -/

/-- `itertools.count(start, step)`：等差數列（無限）。 -/
partial def count (start : Int := 0) (step : Int := 1) : Iter Int :=
  mk (fun _ => some (start, count (start + step) step))

/-- `itertools.cycle(xs)`：循環播放（無限；空串列 → 空迭代器）。 -/
partial def cycle (xs : List α) : Iter α := go xs xs
where
  go : List α → List α → Iter α
    | [], _ => mk (fun _ => none)
    | x :: rest, orig =>
      mk (fun _ =>
        some (x, if rest.isEmpty then go orig orig else go rest orig))

/-- `itertools.repeat(x[, times])`：重複同一值（`times` 省略時無限）。 -/
partial def «repeat» (x : α) (times : Option Nat := none) : Iter α :=
  match times with
  | some 0 => mk (fun _ => none)
  | some (k + 1) => mk (fun _ => some (x, «repeat» x (some k)))
  | none => mk (fun _ => some (x, «repeat» x none))

/-! ## 串流組合器 -/

/-- `itertools.accumulate(xs, op)`：累積折疊（預設輸出含首項的運行值）。 -/
def accumulate (xs : List α) (op : α → α → α) : Iter α := go xs none
where
  go : List α → Option α → Iter α
    | [], _ => mk (fun _ => none)
    | x :: rest, none => mk (fun _ => some (x, go rest (some x)))
    | x :: rest, some acc =>
      let acc' := op acc x
      mk (fun _ => some (acc', go rest (some acc')))

/-- `accumulate` 的加法版本（對應 Python 預設的 `operator.add`）。 -/
def accumulateAdd [Add α] (xs : List α) : Iter α := accumulate xs (· + ·)

/-- `itertools.chain(i, j)`：兩個迭代器接續。 -/
partial def chain (i1 : Iter α) (i2 : Iter α) : Iter α :=
  mk (fun _ =>
    match next? i1 with
    | some (a, i1') => some (a, chain i1' i2)
    | none => next? i2)

/-- `itertools.chain.from_iterable(xss)`：串接多個串列。 -/
partial def chainFromIterable (xss : List (List α)) : Iter α :=
  match xss with
  | [] => mk (fun _ => none)
  | xs :: rest => chain (ofList xs) (chainFromIterable rest)

/-- `itertools.compress(data, selectors)`：選擇器為真者留下。 -/
partial def compress (data : Iter α) (selectors : Iter Bool) : Iter α :=
  mk (fun _ =>
    match next? data, next? selectors with
    | some (d, d'), some (s, s') =>
      if s then some (d, compress d' s') else next? (compress d' s')
    | _, _ => none)

/-- `itertools.dropwhile(pred, it)`：略過開頭滿足 pred 的部分。 -/
partial def dropWhile (pred : α → Bool) (it : Iter α) : Iter α :=
  mk (fun _ =>
    match next? it with
    | none => none
    | some (a, rest) =>
      if pred a then next? (dropWhile pred rest) else some (a, rest))

/-- `itertools.filterfalse(pred, it)`：保留 pred 為「假」者。 -/
partial def filterFalse (pred : α → Bool) (it : Iter α) : Iter α :=
  mk (fun _ =>
    let rec go (it : Iter α) : Option (α × Iter α) :=
      match next? it with
      | none => none
      | some (a, rest) => if pred a then go rest else some (a, filterFalse pred rest)
    go it)

/-- `itertools.takewhile(pred, it)`：取開頭滿足 pred 的部分。 -/
partial def takewhile (pred : α → Bool) (it : Iter α) : Iter α :=
  mk (fun _ =>
    match next? it with
    | some (a, rest) => if pred a then some (a, takewhile pred rest) else none
    | none => none)

/-- `itertools.pairwise(it)`：相鄰元素成對（ABCD → AB, BC, CD）。 -/
partial def pairwise (it : Iter α) : Iter (α × α) :=
  mk (fun _ =>
    match next? it with
    | none => none
    | some (a, rest) =>
      match next? rest with
      | none => none
      | some (b, rest') => some ((a, b), pairwise (cons b rest')))

private def skipN (it : Iter α) : Nat → Iter α
  | 0 => it
  | k + 1 =>
    match next? it with
    | none => mk (fun _ => none)
    | some (_, rest) => skipN rest k

/-- `itertools.islice(it, start, stop, step)`：切片（stop 為絕對索引上限）。 -/
partial def islice (it : Iter α) (start stop : Nat) (step : Nat := 1) : Iter α :=
  -- 取樣數 = ⌈(stop − start) / step⌉（stop 為絕對索引上限）
  let st := max step 1
  let takes := if stop > start then (stop - start + st - 1) / st else 0
  go (skipN it start) takes st
where
  go : Iter α → Nat → Nat → Iter α
    | _, 0, _ => mk (fun _ => none)
    | it, k + 1, step =>
      mk (fun _ =>
        match next? it with
        | none => none
        | some (a, rest) =>
          let rest := skipN rest (step - 1)
          some (a, go rest k step))

/-- `itertools.starmap(f, it)`：對每個元素套用 f（此處元素為 Array）。 -/
def starmap (f : Array α → β) (it : Iter (Array α)) : Iter β := map f it

/-- `starmap` 的二元版本：把 (a, b) 展開套用 `f a b`。 -/
def starmap2 (f : α → β → γ) (it : Iter (α × β)) : Iter γ :=
  map (fun p => f p.1 p.2) it

/-- `itertools.tee(it, n)`：分成 n 個獨立迭代器。
    本實作以有界 `toList` 物化來源（Python 版為惰性緩衝）。 -/
def tee (it : Iter α) (n : Nat := 2) (fuel : Nat := 10000) : List (Iter α) :=
  let xs := toList it fuel
  (List.range n).map (fun _ => ofList xs)

private partial def zipRestR (fill : β) (i1 : Iter α) : Iter (α × β) :=
  mk (fun _ =>
    match next? i1 with
    | some (a, i1') => some ((a, fill), zipRestR fill i1')
    | none => none)

private partial def zipRestL (fill : α) (i2 : Iter β) : Iter (α × β) :=
  mk (fun _ =>
    match next? i2 with
    | some (b, i2') => some ((fill, b), zipRestL fill i2')
    | none => none)

/-- `itertools.zip_longest(i1, i2, fillvalue)`：短者以 fill 補滿
（兩側元素型別不同，故各給一個填充值）。 -/
partial def zipLongest (fillA : α) (fillB : β) (i1 : Iter α) (i2 : Iter β) : Iter (α × β) :=
  mk (fun _ =>
    match next? i1, next? i2 with
    | some (a, i1'), some (b, i2') => some ((a, b), zipLongest fillA fillB i1' i2')
    | some (a, i1'), none => some ((a, fillB), zipRestR fillB i1')
    | none, some (b, i2') => some ((fillA, b), zipRestL fillA i2')
    | none, none => none)

/-! ## groupby — 連續分組

Python 版的 group 為惰性子迭代器（共用底層狀態）；此處每組先物化為
`Array α`（行為等價，鍵相同的「連續段」為一組）。 -/

private partial def groupCollect [BEq β] (key : α → β) (k : β) (acc : Array α) (it : Iter α) :
    Array α × Iter α :=
  match next? it with
  | none => (acc, mk (fun _ => none))
  | some (b, rest) =>
    if key b == k then groupCollect key k (acc.push b) rest
    else (acc, cons b rest)

partial def groupby [BEq β] (key : α → β) (it : Iter α) : Iter (β × Array α) :=
  mk (fun _ =>
    match next? it with
    | none => none
    | some (a, rest) =>
      let k := key a
      let (grp, rest') := groupCollect key k #[a] rest
      some ((k, grp), groupby key rest'))

/-! ## 組合學（輸出順序與 Python 一致；物件化後包成迭代器） -/

/-- `itertools.product(xs, ys)`：笛卡兒積。 -/
def product2 (xs : List α) (ys : List β) : Iter (α × β) :=
  ofList (xs.flatMap fun x => ys.map fun y => (x, y))

/-- `itertools.product(*xss)`：多串列笛卡兒積（最右側變化最快）。 -/
def productOf (xss : List (List α)) : Iter (List α) :=
  ofList (productOfList xss)
where
  productOfList : List (List α) → List (List α)
    | [] => [[]]
    | xs :: rest => xs.flatMap fun x => (productOfList rest).map (fun r => x :: r)

/-- `itertools.permutations(xs[, r])`：排列。 -/
def permutations [BEq α] (xs : List α) (r : Option Nat := none) : Iter (List α) :=
  ofList (permsOf xs (r.getD xs.length))
where
  permsOf : List α → Nat → List (List α)
    | _, 0 => [[]]
    | xs, k + 1 =>
      if xs.isEmpty then []  -- r 超過長度：同 Python 回空
      else xs.flatMap fun x => (permsOf (xs.erase x) k).map (x :: ·)

/-- `itertools.combinations(xs, r)`：組合（依位置遞增排序）。 -/
def combinations (xs : List α) (r : Nat) : Iter (List α) :=
  ofList (comb xs r)
where
  comb : List α → Nat → List (List α)
    | _, 0 => [[]]
    | [], _ => []
    | x :: rest, k + 1 => (comb rest k).map (x :: ·) ++ comb rest (k + 1)

/-- `itertools.combinations_with_replacement(xs, r)`：可重複組合。 -/
def combinationsWithReplacement (xs : List α) (r : Nat) : Iter (List α) :=
  ofList (comb xs r)
where
  comb : List α → Nat → List (List α)
    | _, 0 => [[]]
    | [], _ => []
    | x :: rest, k + 1 => (comb (x :: rest) k).map (x :: ·) ++ comb rest (k + 1)

instance : Functor Iter where
  map := map

end Iter
