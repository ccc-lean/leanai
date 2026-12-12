import Tensor.Typed
import Tensor.Typed.Elab

/-! ## 形狀型別 Tensor 示範（roadmap7 #11）

執行：`lake env lean --run tensor/examples/TypedDemo.lean`
（接線後；或先手動編譯 Tensor/Typed.olean 與 Tensor/Typed/Elab.olean。）

重點：維度寫在型別裡，接錯在**編譯期**就被擋下，
不用等執行期 shape error。故意寫錯的例子見檔尾註解與 tests 的 #guard_msgs。
-/

open Tensor

/-- 兩層 MLP 前向（純 STensor 版）：batch `b` 是型別變數，
    任意 batch 都成立，784→128→10 在型別上串接。 -/
def mlpForward {b : Nat}
    (w1 : Mat 784 128 Float) (b1 : Vec 128 Float)
    (w2 : Mat 128 10 Float) (b2 : Vec 10 Float)
    (x : Mat b 784 Float) : Mat b 10 Float :=
  ((x.matmul w1).addBias b1).relu.matmul w2 |>.addBias b2

/-- 單頭注意力：`Mat t d → Mat t d`，序列長 `t` 為型別變數。 -/
def attention {t d : Nat} (x : Mat t d Float)
    (wq wk wv wo : Mat d d Float) : Mat t d Float :=
  let q := x.matmul wq
  let k := x.matmul wk
  let v := x.matmul wv
  let scores := (q.matmul k.transpose).scale (1.0 / Float.sqrt d.toFloat)
  (STensor.softmaxRows scores).matmul v |>.matmul wo

def main : IO Unit := do
  IO.println "=== mat! 字面值 ==="
  let a : Mat 2 3 Float := mat![[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]]
  let b : Mat 3 2 Float := mat![[7.0, 8.0], [9.0, 10.0], [11.0, 12.0]]
  IO.println s!"a =\n{a.val}"
  IO.println s!"a * b =\n{(a.matmul b).val}"

  IO.println "\n=== broadcast 分層 ==="
  -- 專用層：addBias（nn 最常見）
  IO.println s!"a + bias = {(a.addBias (Vec.ofList [100.0, 200.0, 300.0])).val.data}"
  -- 通用層：badd! 檢查形狀字面值，錯誤訊息自訂
  let col : Mat 2 1 Float := mat![[1000.0], [2000.0]]
  IO.println s!"badd! a col = {(badd! a col).val.data}"
  -- 純量
  IO.println s!"a + 1 = {(a.addScalar 1.0).val.data}"

  IO.println "\n=== MLP 前向（784→128→10，batch=4） ==="
  let rng := Lib.Rng.setSeed 42
  let (w1, rng) := STensor.xavierUniform [784, 128] 784 128 rng
  let (w2, rng) := STensor.xavierUniform [128, 10] 128 10 rng
  let (x, _) := STensor.randn [4, 784] 0 1 rng
  let logits := mlpForward w1 (STensor.zeros [128]) w2 (STensor.zeros [10]) x
  IO.println s!"logits shape = {logits.val.shape}（型別保證 [4, 10]）"
  IO.println s!"softmax 後每列和 = {(STensor.softmaxRows logits).sumCols.val.data}"

  IO.println "\n=== 注意力（t=6, d=8） ==="
  let (ax, rng) := STensor.randn [6, 8] 0 0.5 rng
  let (wq, rng) := STensor.randn [8, 8] 0 0.5 rng
  let (wk, rng) := STensor.randn [8, 8] 0 0.5 rng
  let (wv, rng) := STensor.randn [8, 8] 0 0.5 rng
  let (wo, _) := STensor.randn [8, 8] 0 0.5 rng
  IO.println s!"attention shape = {(attention ax wq wk wv wo).val.shape}"

  IO.println "\n=== existential：執行期 batch 打包 ==="
  -- 檔案讀進來的 NDArray 形狀未知，邊界 checked 一次後打包
  let dyn : NDArray Float := (STensor.randn [3, 784] 0 1 rng).1.val
  let packed : Option (Σ b, Mat b 10 Float) :=
    match dyn.shape.toList with
    | [b, 784] =>
      (STensor.ofNDArray [b, 784] dyn).map fun x =>
        ⟨b, mlpForward w1 (STensor.zeros [128]) w2 (STensor.zeros [10]) x⟩
    | _ => none
  match packed with
  | some ⟨b, y⟩ => IO.println s!"打包 batch={b}，logits shape={y.val.shape}"
  | none => IO.println "形狀不符（應為 [b, 784]）"

  IO.println "\n=== reshape / concat / split ==="
  let r : Mat 3 4 Float := (STensor.zeros [2, 6] : Mat 2 6 Float).reshape [3, 4]
  IO.println s!"[2,6] reshape [3,4] shape = {r.val.shape}"
  let cat := a.concatRows (mat![[7.0, 8.0, 9.0]] : Mat 1 3 Float)
  IO.println s!"concatRows shape = {cat.val.shape}，split 回 {cat.splitRows.1.val.shape}"

/-! ### 故意寫錯會怎樣（取消註解即編譯失敗，訊息範例）

```lean
def bad1 : Mat 32 10 Float :=
  (STensor.zeros [32, 784] : Mat 32 784 Float).matmul
    (STensor.zeros [256, 10] : Mat 256 10 Float)
-- error: Application type mismatch: The argument
--   STensor.zeros [256, 10]
-- has type
--   Tensor.Mat 256 10 Float
-- but is expected to have type
--   Mat 784 10 Float

def bad2 := badd! (STensor.zeros [3, 4]) (STensor.zeros [5, 4])
-- error: badd!: broadcast 不相容：[3, 4] 與 [5, 4]（尾端對齊後某軸既不相等也非 1）

def bad3 : Mat 3 5 Float := (STensor.zeros [2, 6]).reshape [3, 5]
-- error: Tactic `decide` proved that the proposition
--   STensor.prod [2, 6] = STensor.prod [3, 5] is false
```
完整負向測試（#guard_msgs 鎖定訊息）見 tensor/tests/TypedCheck.lean。
-/
