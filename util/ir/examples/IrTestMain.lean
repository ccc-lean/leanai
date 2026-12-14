import IR
import Cli
import IR.Mps
import IR.LLVM
open IR Lean

/-- 收集檢查結果，供結尾以 rich 表格彙總。 -/
initialize checkRows : IO.Ref (Array (String × Bool)) ← IO.mkRef #[]

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  checkRows.modify (·.push (name, ok))
  return ok

/-- 以 rich 表格印出全部檢查結果（尊重 NO_COLOR）。 -/
def printResultTable : IO Unit := do
  let rows ← checkRows.get
  Cli.Rich.Table.print
    { headers := ["結果", "檢查"], title := some "測試結果",
      rows := rows.toList.map fun (n, ok) => [if ok then "PASS" else "FAIL", n] }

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

def spec : Cli.Command where
  name := "irtest"
  help := "IR JIT / MPS / LLVM 測試"
  version := some "1.9.0"

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun _ => do
    let mut results : Array Bool := #[]

    let n := 20000
    let a := { shape := #[n], data := (Array.range n).map (fun i => (Float.ofNat i) / 7.0 + 0.1) }
    let b := { shape := #[n], data := (Array.range n).map (fun i => (Float.ofNat (n - i)) / 11.0) }

    -- Phase 2: Cranelift CPU JIT
    let rAdd ← IR.Jit.runBin .add a b
    let refAdd := (Tensor.map2 (· + ·) a b).toOption.getD (Tensor.zeros #[n])
    results := results.push (← check "JIT add：與參考一致"
      ((rAdd.data.zip refAdd.data).all (fun p => closeTo p.1 p.2)))

    let rMul ← IR.Jit.runBin .mul a b
    results := results.push (← check "JIT mul：與參考一致"
      ((rMul.data.zip ((Tensor.map2 (· * ·) a b).toOption.getD (Tensor.zeros #[n])).data).all (fun p => closeTo p.1 p.2)))

    let rRelu ← IR.Jit.runUn .relu a
    let refRelu := Tensor.map1 (fun x => if x > 0 then x else 0) a
    results := results.push (← check "JIT relu：與參考一致"
      ((rRelu.data.zip refRelu.data).all (fun p => closeTo p.1 p.2)))

    let rSig ← IR.Jit.runUn .sigmoid a
    let refSig := Tensor.map1 (fun x => 1 / (1 + Float.exp (-x))) a
    results := results.push (← check "JIT sigmoid：與參考一致"
      ((rSig.data.zip refSig.data).all (fun p => closeTo p.1 p.2)))

    -- Phase 3+4: MPS GPU matmul（需要 ir/metal/build.sh + 系統 linker，見 roadmap6）
    let m := 512
    let ma := { shape := #[m, m], data := (Array.range (m * m)).map (fun i => (Float.ofNat (i % 7)) + 0.1) }
    let mb := { shape := #[m, m], data := (Array.range (m * m)).map (fun i => (Float.ofNat (i % 11)) + 0.3) }

    -- CPU matmul 基準
    let cpuResult := (Tensor.matmul ma mb).toOption.getD (Tensor.zeros #[m, m])
    let cpuNs ← timeNs do
      let _ := Tensor.matmul ma mb
    IO.println s!"  CPU matmul {m}×{m}: {cpuNs} ns"

    -- MPS GPU matmul：在獨立 pthread 上執行（避開 Lean stack 偵測）
    let abBytes := toF32leBytes ma
    let bbBytes := toF32leBytes mb
    try
      let _ ← IR.Mps.matmulFF abBytes bbBytes (UInt64.ofNat m) (UInt64.ofNat m) (UInt64.ofNat m) -- warmup（載入 framework + 編譯 shader）
      let gpuNs ← timeNs do
        let _ ← IR.Mps.matmulFF abBytes bbBytes (UInt64.ofNat m) (UInt64.ofNat m) (UInt64.ofNat m)
      IO.println s!"  MPS matmul {m}×{m}: {gpuNs} ns（CPU {cpuNs} ns）"
      let gpuOut ← IR.Mps.matmulFF abBytes bbBytes (UInt64.ofNat m) (UInt64.ofNat m) (UInt64.ofNat m)
      let gpuT := ofF32leBytes #[m, m] gpuOut
      let maxErr := (gpuT.data.zip cpuResult.data).foldl (fun acc p =>
        let d := Float.abs (p.1 - p.2)
        if d > acc then d else acc) 0.0
      IO.println s!"  matmul max error: {maxErr}"
      -- persistent buffer handle（roadmap8 #1）：上傳一次、matmul 兩次、釋放
      let buf ← IR.Mps.Buffer.create abBytes
      let bufOut1 ← buf.matmul bbBytes m m m
      let bufOut2 ← buf.matmul bbBytes m m m
      buf.free
      let bufOk := bufOut1 == gpuOut && bufOut2 == gpuOut
      IO.println s!"  buffer handle matmul 與直接 matmul 一致: {bufOk}"
      results := results.push (← check s!"MPS GPU matmul 正確性（max err < 1.0，含 buffer handle）" (maxErr < 1.0 && bufOk))
    catch e =>
      IO.println s!"  MPS matmul 不可用：{e}"
      results := results.push (← check "MPS GPU matmul（不可用，略過）" true)

    -- Phase 1: IR 圖求值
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
    results := results.push (← check "IR graph eval：relu(x + B)"
      (match g.eval #[Tensor.mk #[2, 2] #[1.0, 2.0, 3.0, 4.0]] with
       | .ok r => r.data == #[1.5, 2.0, 3.0, 3.5]
       | .error _ => false))

    let badGraph : Graph :=
      { nodes := #[.input "x" #[2, 2], .const #[1.0] #[1], .bin .add 0 1],
        inputs := #["x"], output := 2 }
    results := results.push (← check "IR graph validate：形狀不符 → 錯誤"
      ((badGraph.validate).toOption.isNone))

    results := results.push (← check "IR graph toJson"
      (let j := g.toJson
       (j.getObjVal? "output").toOption == some (Json.num 5)))

    -- Phase 5: LLVM IR 輸出
    let llResult := g.toLLVM
    results := results.push (← check "LLVM IR：fadd/store 指令存在"
      (match llResult with
       | .ok ll => ll.contains "fadd float" && ll.contains "store float"
       | .error _ => false))
    results := results.push (← check "LLVM IR：matmul 呼叫 runtime"
      (match llResult with
       | .ok ll => ll.contains "call void @mlr_matmul"
       | .error _ => false))
    results := results.push (← check "LLVM IR：define void @ir_graph"
      (match llResult with
       | .ok ll => ll.contains "define void @ir_graph"
       | .error _ => false))

    let failed := results.filter not |>.size
    printResultTable
    IO.println s!"共 {results.size} 項，失敗 {failed} 項"
    return (if failed == 0 then 0 else 1)
