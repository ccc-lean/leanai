import PExpert.ProbCore
open ProbExpert

/-- 長度為 n 的馬可夫鏈：X0 ~ prior 1/2；P(Xi | Xi-1) 為 9/10（真）與 1/5（假）。 -/
def chainModel (n : Nat) (ev : List (String × Bool)) : Model :=
  let name (i : Nat) : String := s!"x{i}"
  let root : Node := { name := name 0, parents := [], cpt := [([], 1/2)] }
  let rest : List Node := (List.range n).map (fun i =>
    { name := name (i + 1), parents := [name i],
      cpt := [([(name i, true)], 9/10), ([(name i, false)], 1/5)] })
  { nodes := root :: rest, evidence := ev }

-- 30 個節點的鏈：列舉需要 2^31 個世界，只用變數消去。
#eval fmtProb ((posteriorVE (chainModel 30 []) "x30").getD 0)
#eval fmtProb ((posteriorVE (chainModel 30 [("x0", true)]) "x30").getD 0)
#eval fmtProb ((posteriorVE (chainModel 30 [("x30", true)]) "x0").getD 0)

-- 12 個節點：與列舉對照。
#eval verifyVE (chainModel 12 [("x12", false)])
