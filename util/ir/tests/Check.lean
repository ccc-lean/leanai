import IR
open IR Lean

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def main : IO Unit := do
  let mut results : Array Bool := #[]

  -- 1) 圖：y = relu(x · W + B)，W 單位矩陣、B 對角 0.5/-0.5
  let g : Graph :=
    { nodes := #[
        .input "x" #[2, 2],
        .const #[1.0, 0.0, 0.0, 1.0] #[2, 2],
        .matmul 0 1,
        .const #[0.5, 0.0, 0.0, -0.5] #[2, 2],
        .bin .add 2 3,
        .un .relu 4 ],
      inputs := #["x"],
      output := 5 }
  let shapes := g.validate
  results := results.push (← check "validate：形狀推導（2×2 全程）"
    (match shapes with
     | .ok ss => ss.size == 6 && ss[2]! == #[2, 2] && ss[5]! == #[2, 2]
     | .error _ => false))

  -- 2) 參考求值
  let r := (g.eval #[Tensor.mk #[2, 2] #[1.0, 2.0, 3.0, 4.0]]).toOption.getD (Tensor.zeros #[2, 2])
  results := results.push (← check "eval：relu(x + B) = [1.5, 2, 3, 3.5]"
    (r.data == #[1.5, 2.0, 3.0, 3.5] && r.shape == #[2, 2]))

  -- 3) 形狀錯誤被驗證器抓出
  let bad : Graph :=
    { nodes := #[
        .input "x" #[2, 2],
        .const #[1.0, 1.0, 1.0] #[3],
        .bin .add 0 1 ],
      inputs := #["x"],
      output := 2 }
  results := results.push (← check "validate：形狀不符 → 錯誤"
    ((bad.validate).toOption.isNone))

  -- 4) 引用較晚節點 → 錯誤
  let bad2 : Graph :=
    { nodes := #[
        .input "x" #[2],
        .bin .add 1 1 ],
      inputs := #["x"],
      output := 1 }
  results := results.push (← check "validate：引用較晚節點 → 錯誤"
    ((bad2.validate).toOption.isNone))

  -- 5) JSON 序列化欄位
  let j := g.toJson
  let okJson := (j.getObjVal? "output").toOption == some (Json.num 5) &&
    ((j.getObjVal? "inputs").toOption.any (fun v => v == Json.arr #[Json.str "x"]))
  results := results.push (← check "toJson：inputs/output 欄位" okJson)

  -- 6) reduce：sum(axis=0, keepDims=true)
  let g3 : Graph :=
    { nodes := #[
        .input "m" #[2, 3],
        .reduce .sum 0 0 true ],
      inputs := #["m"],
      output := 1 }
  let r3 := (g3.eval #[Tensor.mk #[2, 3] #[1.0, 2.0, 3.0, 4.0, 5.0, 6.0]]).toOption.getD (Tensor.zeros #[1, 3])
  results := results.push (← check "reduce sum(axis=0, keepDims)：[5, 7, 9]"
    (r3.shape == #[1, 3] && r3.data == #[5.0, 7.0, 9.0]))

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
