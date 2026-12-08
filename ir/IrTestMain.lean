import IR
open IR Lean

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def closeTo (a b : Float) : Bool :=
  let diff := Float.abs (a - b)
  let mag := if Float.abs a > Float.abs b then Float.abs a else Float.abs b
  let ref := if mag > 1.0 then mag else 1.0
  diff < 1e-4 * ref

def timeNs (f : IO Unit) : IO Nat := do
  let t0 ← IO.monoNanosNow
  f
  let t1 ← IO.monoNanosNow
  return t1 - t0

def main : IO Unit := do
  let mut results : Array Bool := #[]

  let n := 20000
  let a := { shape := #[n], data := (Array.range n).map (fun i => (Float.ofNat i) / 7.0 + 0.1) }
  let b := { shape := #[n], data := (Array.range n).map (fun i => (Float.ofNat (n - i)) / 11.0) }

  let rAdd ← IR.Jit.runBin .add a b
  let refAdd := (Tensor.map2 (· + ·) a b).toOption.getD (Tensor.zeros #[n])
  results := results.push (← check "JIT add：與參考一致"
    ((rAdd.data.zip refAdd.data).all (fun p => closeTo p.1 p.2)))

  let rMul ← IR.Jit.runBin .mul a b
  let refMul := (Tensor.map2 (· * ·) a b).toOption.getD (Tensor.zeros #[n])
  results := results.push (← check "JIT mul：與參考一致"
    ((rMul.data.zip refMul.data).all (fun p => closeTo p.1 p.2)))

  let rRelu ← IR.Jit.runUn .relu a
  let refRelu := Tensor.map1 (fun x => if x > 0 then x else 0) a
  results := results.push (← check "JIT relu：與參考一致"
    ((rRelu.data.zip refRelu.data).all (fun p => closeTo p.1 p.2)))

  let rSig ← IR.Jit.runUn .sigmoid a
  let refSig := Tensor.map1 (fun x => 1 / (1 + Float.exp (-x))) a
  results := results.push (← check "JIT sigmoid：與參考一致"
    ((rSig.data.zip refSig.data).all (fun p => closeTo p.1 p.2)))

  -- 基準：JIT 的機器碼執行（不含 byte conversion）對大量資料應有優勢
  -- 簡單 add 的 byte conversion overhead 使 JIT 不一定更快（roadmap6 說明）

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
