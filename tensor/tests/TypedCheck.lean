import Tensor.Typed
import Tensor.Typed.Elab
import Lib.Test

/-! ## 形狀型別 Tensor 測試（roadmap7 #11）

三層驗證：
1. 編譯期 `#test`（Lib.Test）：純函數數值檢查，失敗即編譯錯誤。
2. 負向測試 `#guard_msgs`：故意寫錯維度，鎖定編譯錯誤訊息。
3. 執行期 `main`：與動態 NDArray 版逐項數值對照（應逐位元相同）、
   broadcast/reshape/concat/split roundtrip、existential 打包。

執行：`lake env lean --run tensor/tests/TypedCheck.lean`
（需先接線 `import Tensor.Typed` / `Tensor.Typed.Elab`，或手動編譯 olean。）
-/

open Tensor Lib.Test

set_option lib.test.quiet true

/-! ### 編譯期測試 -/

#test "mat! 字面值" (expectEq
  (mat![[1.0, 2.0], [3.0, 4.0]] : Mat 2 2 Float).val.data #[1.0, 2.0, 3.0, 4.0])
#test "matmul 數值" (expectEq
  ((mat![[1.0, 2.0], [3.0, 4.0]] : Mat 2 2 Float).matmul
    (mat![[5.0, 6.0], [7.0, 8.0]] : Mat 2 2 Float)).val.data
  #[19.0, 22.0, 43.0, 50.0])
#test "addBias" (expectEq
  ((mat![[1.0, 2.0], [3.0, 4.0]] : Mat 2 2 Float).addBias
    (Vec.ofList [10.0, 20.0])).val.data #[11.0, 22.0, 13.0, 24.0])
#test "badd! broadcast" (expectEq
  (badd! (Vec.ofList [1.0, 2.0]) (mat![[10.0, 20.0], [30.0, 40.0]] : Mat 2 2 Float)).val.data
  #[11.0, 22.0, 31.0, 42.0])
#test "reshape 字面維度" (expectEq
  ((STensor.zeros [2, 6] : Mat 2 6 Float).reshape [3, 4]).val.shape #[3, 4])
#test "concat/split roundtrip" (expectEq
  (let a : Mat 2 3 Float := mat![[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]]
   let b : Mat 1 3 Float := mat![[7.0, 8.0, 9.0]]
   (a.concatRows b).splitRows.1.val.data) #[1.0, 2.0, 3.0, 4.0, 5.0, 6.0])
#test "sumRows/sumCols" (expectEq
  ((mat![[1.0, 2.0], [3.0, 4.0]] : Mat 2 2 Float).sumRows.val.data) #[4.0, 6.0])
#test "softmaxRows 列和為 1" (expectApprox
  ((mat![[1.0, 2.0, 3.0]] : Mat 1 3 Float).softmaxRows.sumAll) 1.0 1e-12)
#test "eye matmul 恆等" (expectEq
  ((STensor.eye 3).matmul (mat![[1.0, 2.0], [3.0, 4.0], [5.0, 6.0]] : Mat 3 2 Float)).val.data
  #[1.0, 2.0, 3.0, 4.0, 5.0, 6.0])
#test "ofNDArray checked 拒絕錯誤形狀" (expectTrue
  (STensor.ofNDArray [3, 4] (NDArray.zeros #[2, 6])).isNone)
#test "pack/unpack" (expectTrue
  (match STensor.pack (NDArray.zeros #[2, 3] : NDArray Float) with
   | some ⟨s, t⟩ => s == [2, 3] && t.val.data.size == 6
   | none => false))

/-! ### 負向測試：寫錯維度必須編譯失敗（訊息鎖定） -/

/--
error: Application type mismatch: The argument
  STensor.zeros [256, 10]
has type
  Tensor.Mat 256 10 Float
but is expected to have type
  Mat 784 10 Float
in the application
  (STensor.zeros [32, 784]).matmul (STensor.zeros [256, 10])
-/
#guard_msgs in
def badMatmul : Mat 32 10 Float :=
  (STensor.zeros [32, 784] : Mat 32 784 Float).matmul
    (STensor.zeros [256, 10] : Mat 256 10 Float)

/--
error: Application type mismatch: The argument
  w2
has type
  Mat 128 10 Float
but is expected to have type
  Mat 784 10 Float
in the application
  STensor.matmul x w2
-/
#guard_msgs in
def badSymbolic {b : Nat} (x : Mat b 784 Float) (w2 : Mat 128 10 Float) :
    Mat b 10 Float :=
  x.matmul w2

/--
error: Application type mismatch: The argument
  STensor.zeros [4]
has type
  Tensor.Vec 4 Float
but is expected to have type
  Vec 8 Float
in the application
  (STensor.zeros [4, 8]).addBias (STensor.zeros [4])
-/
#guard_msgs in
def badBias : Mat 4 8 Float :=
  (STensor.zeros [4, 8] : Mat 4 8 Float).addBias (STensor.zeros [4] : Vec 4 Float)

/--
error: badd!: broadcast 不相容：[3, 4] 與 [5, 4]（尾端對齊後某軸既不相等也非 1）
-/
#guard_msgs in
def badBcast := badd! (STensor.zeros [3, 4]) (STensor.zeros [5, 4])

/--
error: mat!: 各列長度不一致（期望 2，得到 1）
-/
#guard_msgs in
def badLiteral : Mat 2 2 Float := mat![[1.0, 2.0], [3.0]]

/-! ### 執行期對照測試 -/

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

/-- 兩組 Float 陣列最大絕對差。 -/
def maxDiff (a b : Array Float) : Float :=
  (a.zip b).foldl (fun acc p => max acc (Float.abs (p.1 - p.2))) 0

def main : IO Unit := do
  let mut results : Array Bool := #[]
  let rng := Lib.Rng.setSeed 42

  -- matmul vs NDArray（逐位元）
  let (a, rng) := STensor.randn [7, 5] 0 1 rng
  let (b, rng) := STensor.randn [5, 3] 0 1 rng
  let dyn := (NDArray.matmul a.val b.val).toOption.getD default
  results := results.push (← check "matmul vs NDArray 逐位元"
    (maxDiff (a.matmul b).val.data dyn.data == 0))

  -- transpose / add / mul / scale vs NDArray
  let dynT := (NDArray.transpose a.val).toOption.getD default
  results := results.push (← check "transpose vs NDArray"
    (a.transpose.val.data == dynT.data && a.transpose.val.shape == #[5, 7]))
  let (c, rng) := STensor.randn [7, 5] 0 1 rng
  let dynAdd := (NDArray.add a.val c.val).toOption.getD default
  results := results.push (← check "add vs NDArray 逐位元"
    ((a + c).val.data == dynAdd.data))
  results := results.push (← check "scale vs NDArray"
    ((a.scale 2.5).val.data == (NDArray.scale a.val 2.5).data))

  -- addBias vs NDArray broadcast add
  let (bias, rng) := STensor.randn [5] 0 1 rng
  let dynBias := (NDArray.add a.val bias.val).toOption.getD default
  results := results.push (← check "addBias vs NDArray broadcast 逐位元"
    ((a.addBias bias).val.data == dynBias.data))

  -- 通用 broadcast vs NDArray zipWith
  let (col, rng) := STensor.randn [7, 1] 0 1 rng
  let dynB := (NDArray.add col.val bias.val).toOption.getD default
  results := results.push (← check "badd [7,1]+[5] vs NDArray 逐位元"
    ((col.badd bias).val.data == dynB.data))
  results := results.push (← check "broadcastTo [5]->[7,5]"
    ((bias.broadcastTo [7, 5]).val.data.size == 35
      && (bias.broadcastTo [7, 5]).val.data[5]! == bias.val.data[0]!))

  -- bmatmul vs 逐批 matmul
  let (ba, rng) := STensor.randn [3, 4, 5] 0 1 rng
  let (bb, rng) := STensor.randn [3, 5, 2] 0 1 rng
  let bm := ba.bmatmul bb
  let sliceA : Mat 4 5 Float :=
    STensor.ofData (ba.val.data.extract 20 40) (by simp [STensor.prod, ba.valid])
  let sliceB : Mat 5 2 Float :=
    STensor.ofData (bb.val.data.extract 10 20) (by simp [STensor.prod, bb.valid])
  results := results.push (← check "bmatmul 第 1 批 vs matmul"
    (bm.val.data.extract 8 16 == (sliceA.matmul sliceB).val.data))

  -- reshape / flatten / squeeze / unsqueeze roundtrip
  let r := a.reshape [35]
  results := results.push (← check "reshape [7,5]->[35] data 不變"
    (r.val.data == a.val.data && r.val.shape == #[35]))
  results := results.push (← check "flatten 後 reshape 回 [7,5]"
    ((a.flatten.reshape [7, 5]).val.data == a.val.data))
  let row1 : Mat 1 5 Float := STensor.ofData (a.val.data.extract 0 5) (by simp [STensor.prod, a.valid])
  results := results.push (← check "squeezeRow/unsqueezeRow roundtrip"
    (row1.squeezeRow.unsqueezeRow.val.data == row1.val.data))
  results := results.push (← check "unsqueezeFront/squeezeFront roundtrip"
    (a.unsqueezeFront.squeezeFront.val.data == a.val.data))

  -- concat/split roundtrip（列與行）
  let (d, rng) := STensor.randn [2, 5] 0 1 rng
  let cat := a.concatRows d
  results := results.push (← check "concatRows 形狀與 splitRows roundtrip"
    (cat.val.shape == #[9, 5] && cat.splitRows.1.val.data == a.val.data
      && cat.splitRows.2.val.data == d.val.data))
  let (e, rng) := STensor.randn [7, 2] 0 1 rng
  let catC := a.concatCols e
  results := results.push (← check "concatCols 形狀與 splitCols roundtrip"
    (catC.val.shape == #[7, 7] && catC.splitCols.1.val.data == a.val.data
      && catC.splitCols.2.val.data == e.val.data))

  -- reduction vs NDArray
  let dynSumRows := (NDArray.sumAxis a.val 0).toOption.getD default
  results := results.push (← check "sumRows vs NDArray.sumAxis 0 逐位元"
    (a.sumRows.val.data == dynSumRows.data))
  let dynSumCols := (NDArray.sumAxis a.val 1).toOption.getD default
  results := results.push (← check "sumCols vs NDArray.sumAxis 1 逐位元"
    (a.sumCols.val.data == dynSumCols.data))
  results := results.push (← check "sumAxis 通用版 = sumRows"
    ((a.sumAxis ⟨0, by decide⟩).val.data == a.sumRows.val.data))
  results := results.push (← check "sumAxis 1 = sumCols"
    ((a.sumAxis ⟨1, by decide⟩).val.data == a.sumCols.val.data))
  results := results.push (← check "meanAll vs NDArray.mean"
    (Float.abs (a.meanAll - NDArray.mean a.val) < 1e-12))

  -- 索引/切片/gather
  results := results.push (← check "row/col/Mat.get 一致"
    ((a.row ⟨2, by decide⟩).val.data[3]! == a.get ⟨2, by decide⟩ ⟨3, by decide⟩
      && (a.col ⟨3, by decide⟩).val.data[2]! == a.get ⟨2, by decide⟩ ⟨3, by decide⟩))
  results := results.push (← check "sliceRows"
    ((a.sliceRows 2 3).val.data == a.val.data.extract 10 25))
  results := results.push (← check "sliceCols"
    ((a.sliceCols 1 2).val.shape == #[7, 2]
      && (a.sliceCols 1 2).val.data[0]! == a.val.data[1]!))
  let gathered := a.gatherRows #[⟨6, by decide⟩, ⟨0, by decide⟩]
  results := results.push (← check "gatherRows"
    (gathered.val.shape == #[2, 5]
      && gathered.val.data.extract 0 5 == a.val.data.extract 30 35))

  -- softmax / layerNorm 性質
  let sm := a.softmaxRows
  let rowSums := sm.sumCols
  results := results.push (← check "softmaxRows 每列和 ≈ 1"
    (rowSums.val.data.all (fun v => Float.abs (v - 1) < 1e-12)))
  let ln := STensor.layerNorm a (STensor.ones [5]) (STensor.zeros [5])
  results := results.push (← check "layerNorm 每列平均 ≈ 0"
    (ln.meanCols.val.data.all (fun v => Float.abs v < 1e-9)))

  -- det/inv/solve vs NDArray
  let sq : Mat 3 3 Float := mat![[2.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]]
  results := results.push (← check "det = 8"
    (match sq.det with | some v => Float.abs (v - 8) < 1e-9 | none => false))
  results := results.push (← check "inv 後 matmul ≈ I"
    (match sq.inv with
     | some inv => maxDiff (sq.matmul inv).val.data (STensor.eye 3).val.data < 1e-9
     | none => false))
  results := results.push (← check "solve"
    (match sq.solve (Vec.ofList [1.0, 2.0, 3.0]) with
     | some x => maxDiff (sq.matvec x).val.data #[1.0, 2.0, 3.0] < 1e-9
     | none => false))

  -- existential 打包：執行期 batch
  let dynBatch : NDArray Float := (STensor.randn [4, 784] 0 1 rng).1.val
  let packed : Option (Σ b, Mat b 10 Float) :=
    match dynBatch.shape.toList with
    | [b, 784] =>
      (STensor.ofNDArray [b, 784] dynBatch).map fun x =>
        ⟨b, x.matmul (STensor.zeros [784, 10] : Mat 784 10 Float)⟩
    | _ => none
  results := results.push (← check "existential packBatch [4,784]->[4,10]"
    (match packed with
     | some ⟨b, y⟩ => b == 4 && y.val.shape == #[4, 10]
     | none => false))

  -- crossEntropy vs 手算
  let logits : Mat 2 3 Float := mat![[1.0, 2.0, 3.0], [0.5, 0.5, 0.5]]
  let ce := STensor.crossEntropy logits (fun i => if i.val == 0 then ⟨2, by decide⟩ else ⟨0, by decide⟩)
  results := results.push (← check "crossEntropy 合理範圍"
    (ce > 0 && ce < 2))

  let passed := results.filter id |>.size
  IO.println s!"{passed}/{results.size} checks passed"
  if passed != results.size then
    IO.Process.exit 1
