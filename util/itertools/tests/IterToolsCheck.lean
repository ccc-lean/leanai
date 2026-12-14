import IterTools

/-! IterToolsCheck — itertools 各函式的輸出對照 Python 文件範例。 -/

open Iter

private def lt [BEq α] (a b : List α) : Bool := a == b
private def ltf [BEq α] (a b : List α) : Bool := a == b

def main : IO UInt32 := do
  let checksRef ← IO.mkRef (#[] : Array (String × Bool))
  let check : String → Bool → IO Unit := fun name cond =>
    checksRef.modify (·.push (name, cond))

  -- count / islice
  check "count" (lt (take (count 5 3) 4) [5, 8, 11, 14])
  check "islice" (lt (toList (islice (count 0 1) 2 8 2)) [2, 4, 6])
  -- cycle / repeat
  check "cycle" (lt (take (cycle [1, 2]) 5) [1, 2, 1, 2, 1])
  check "cycle empty" (lt (take (cycle ([] : List Int)) 3) ([] : List Int))
  check "repeat" (lt (take (Iter.«repeat» "x" (some 3)) 5) ["x", "x", "x"])
  check "repeat inf" (lt (take (Iter.«repeat» "y" none) 2) ["y", "y"])
  -- accumulate
  check "accumulate" (lt (toList (accumulate [1, 2, 3, 4, 5] (· + ·))) [1, 3, 6, 10, 15])
  check "accumulateAdd" (lt (toList (accumulateAdd [1, 2, 3, 4, 5])) [1, 3, 6, 10, 15])
  check "accumulate max" (lt (toList (accumulate [3, 1, 4, 1, 5] max)) [3, 3, 4, 4, 5])
  -- chain
  check "chain" (lt (toList (chain (ofList [1, 2]) (ofList [3, 4]))) [1, 2, 3, 4])
  check "chainFromIterable"
    (lt (toList (chainFromIterable [[1, 2], [3], [], [4, 5]])) [1, 2, 3, 4, 5])
  -- compress
  check "compress" (lt (toList (compress (ofList [1, 2, 3, 4]) (ofList [true, false, true, true]))) [1, 3, 4])
  -- dropWhile / takewhile / filterFalse
  check "dropWhile" (lt (toList (dropWhile (· < 5) (ofList [1, 4, 6, 4, 1]))) [6, 4, 1])
  check "takewhile" (lt (toList (takewhile (· < 7) (ofList [2, 5, 7, 1]))) [2, 5])
  check "filterFalse" (lt (toList (filterFalse (· % 2 == 0) (ofList [1, 2, 3, 4, 5]))) [1, 3, 5])
  check "filter" (lt (toList (filter (· % 2 == 0) (ofList [1, 2, 3, 4, 5]))) [2, 4])
  -- pairwise
  check "pairwise" (lt ((toList (pairwise (ofList [1, 2, 3, 4]))).map (fun p => [p.1, p.2]))
    [[1, 2], [2, 3], [3, 4]])
  -- starmap
  check "starmap" (lt (toList (starmap (fun a => a.foldl (· + ·) 0)
    (ofList [#[1, 2], #[3, 4], #[]]))) [3, 7, 0])
  check "starmap2 pow" (lt (toList (starmap2 (fun a b => a ^ b)
    (ofList [(2, 5), (3, 2), (10, 3)]))) [32, 9, 1000])
  -- tee
  let ts := tee (ofList [1, 2]) 2
  check "tee count" (ts.length == 2)
  let t1 := ts.getD 0 (ofList [9])
  let t2 := ts.getD 1 (ofList [9])
  check "tee 1" (lt (toList t1) [1, 2])
  check "tee 2" (lt (toList t2) [1, 2])
  -- zipLongest
  check "zipLongest" (ltf (toList (zipLongest 0 0 ((ofList [1, 2, 3] : Iter Int)) ((ofList [4, 5] : Iter Int)))
    |>.map (fun p => ('x', p.1 + p.2))) [('x', 5), ('x', 7), ('x', 3)])
  -- groupby
  check "groupby" (((toList (groupby (fun x => x) (ofList [1, 1, 2, 2, 3]))).map (·.1))
    == ([1, 2, 3] : List Int))
  check "groupby groups"
    (((toList (groupby (fun x => x) (ofList [1, 1, 2, 3]))).map (·.2)) ==
      ([#[1, 1], #[2], #[3]] : List (Array Int)))
  -- product
  check "product2" (lt ((toList (product2 [1, 2] [3, 4])).map (fun p => [p.1, p.2]))
    [[1, 3], [1, 4], [2, 3], [2, 4]])
  check "productOf" (lt (toList (productOf [[1, 2], [3, 4], [5, 6]]))
    [[1, 3, 5], [1, 3, 6], [1, 4, 5], [1, 4, 6],
     [2, 3, 5], [2, 3, 6], [2, 4, 5], [2, 4, 6]])
  -- permutations
  check "permutations full" (lt (toList (permutations [1, 2, 3] none))
    [[1, 2, 3], [1, 3, 2], [2, 1, 3], [2, 3, 1], [3, 1, 2], [3, 2, 1]])
  check "permutations r=2" (lt (toList (permutations [1, 2, 3] (some 2)))
    [[1, 2], [1, 3], [2, 1], [2, 3], [3, 1], [3, 2]])
  check "permutations r=0" (lt (toList (permutations [1, 2] (some 0))) [[]])
  -- combinations
  check "combinations" (lt (toList (combinations [1, 2, 3] 2)) [[1, 2], [1, 3], [2, 3]])
  check "combinations r=3" (lt (toList (combinations [1, 2, 3, 4] 3))
    [[1, 2, 3], [1, 2, 4], [1, 3, 4], [2, 3, 4]])
  -- combinationsWithReplacement
  check "combinationsWithReplacement"
    (lt (toList (combinationsWithReplacement [1, 2, 3] 2))
      [[1, 1], [1, 2], [1, 3], [2, 2], [2, 3], [3, 3]])

  let checks ← checksRef.get
  let failed := checks.filter fun c => !c.2
  for c in checks do
    IO.println s!"{if c.2 then "PASS" else "FAIL"} {c.1}"
  IO.println s!"{checks.size - failed.size}/{checks.size} checks passed"
  return if failed.isEmpty then 0 else 1
