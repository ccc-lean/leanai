import IterTools

open Iter

/-! util/itertools 示範：模仿 Python itertools 的惰性迭代器。 -/

def main : IO Unit := do
  IO.println "── 無限迭代器：count / cycle / repeat（配 take 收成）──"
  IO.println s!"count(5, 3) 取 4 個      : {take (count 5 3) 4}"
  IO.println s!"cycle([A, B]) 取 5 個     : {take (cycle ['A', 'B']) 5}"
  IO.println s!"repeat('x', 3)            : {take (Iter.«repeat» 'x' (some 3)) 5}"
  IO.println ""

  IO.println "── accumulate：運行累積 ──"
  IO.println s!"accumulate [1,2,3,4,5] (+): {toList (accumulateAdd [1, 2, 3, 4, 5])}"
  IO.println s!"accumulate [3,1,4,1,5] max: {toList (accumulate [3, 1, 4, 1, 5] max)}"
  IO.println ""

  IO.println "── 串流組合器 ──"
  IO.println s!"chain [1,2] [3,4]         : {toList (chain (ofList [1, 2]) (ofList [3, 4]))}"
  IO.println s!"compress ABCD [1,0,1,1]   : {toList (compress (ofList ['A', 'B', 'C', 'D'])
    (ofList [true, false, true, true]))}"
  IO.println s!"dropWhile (<5) [1,4,6,4,1]: {toList (dropWhile (· < 5) (ofList [1, 4, 6, 4, 1]))}"
  IO.println s!"takewhile (<7) [2,5,7,1]  : {toList (takewhile (· < 7) (ofList [2, 5, 7, 1]))}"
  IO.println s!"filterFalse (偶數剔除)    : {toList (filterFalse (· % 2 == 0) (ofList [1, 2, 3, 4, 5]))}"
  IO.println s!"pairwise ABCD             : {toList (pairwise (ofList [1, 2, 3, 4]))}"
  IO.println s!"islice count(0,1) 2..8/2  : {toList (islice (count 0 1) 2 8 2)}"
  IO.println s!"starmap2 pow [(2,5)...]   : {toList (starmap2 (fun a b => a ^ b)
    (ofList [(2, 5), (3, 2), (10, 3)]))}"
  IO.println s!"zipLongest ABC / 12 (0)   : {toList (zipLongest 0 0 ((ofList [1, 2, 3] : Iter Int)) ((ofList [4, 5] : Iter Int)))}"
  let [ta, tb] := tee (ofList ["a", "b"]) 2 | return ()
  IO.println s!"tee → 兩路: {toList ta} / {toList tb}"
  IO.println ""

  IO.println "── groupby：連續分組 ──"
  for (k, grp) in toList (groupby (fun x => x) (ofList [1, 1, 2, 2, 3])) do
    IO.println s!"  key {k} → {grp}"
  IO.println ""

  IO.println "── 組合學（順序同 Python）──"
  IO.println s!"product2 [1,2]×[3,4]      : {toList (product2 [1, 2] [3, 4])}"
  IO.println s!"productOf [[1,2],[3,4],[5,6]] 共 {toList (productOf [[1, 2], [3, 4], [5, 6]]) |>.length} 組"
  IO.println s!"permutations ABC 取 2     : {toList (permutations ['A', 'B', 'C'] (some 2))}"
  IO.println s!"permutations ABC 全排     : 共 {toList (permutations ['A', 'B', 'C'] none) |>.length} 種"
  IO.println s!"combinations ABC 取 2     : {toList (combinations ['A', 'B', 'C'] 2)}"
  IO.println s!"combWithReplacement ABC 2 : {toList (combinationsWithReplacement ['A', 'B', 'C'] 2)}"
