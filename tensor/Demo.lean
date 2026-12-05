import Tensor

open Tensor

def m : NDArray Int := (NDArray.ofList2D [[1, 2, 3], [4, 5, 6]]).toOption.get!

def mf : NDArray Float := (NDArray.ofList2D [[4.0, 2.0], [1.0, 3.0]]).toOption.get!

/-- 印出標籤與 Except 結果。 -/
def showN {α : Type} [ToString α] [Inhabited α] (label : String)
    (r : Except String (NDArray α)) : IO Unit :=
  IO.println s!"{label} = {match r with | .ok a => toString a | .error e => s!"錯誤：{e}"}"

def main : IO Unit := do
  -- 基本陣列（原本就有）
  IO.println s!"m = {m}"
  IO.println s!"m.shape = {m.shape}"
  IO.println s!"(m.sumAxis 0).toOption = {(m.sumAxis 0).toOption}"
  IO.println ""

  -- 建立：linspace、eye、diag
  IO.println s!"linspace 0 1 5 = {NDArray.linspace 0 1 5}"
  IO.println s!"eye 3 = {NDArray.eye 3}"
  showN "diag mf" (NDArray.diag mf)
  showN "diag [2,3,4]" (NDArray.diag (NDArray.ofList [2.0, 3.0, 4.0]))
  IO.println ""

  -- 形狀：flatten、vstack、hstack、row、col
  IO.println s!"flatten m = {NDArray.flatten m}"
  let top : NDArray Int := NDArray.full #[1, 3] 7
  showN "vstack (2x 7) m" (NDArray.vstack top m)
  showN "hstack mf eye 2" (NDArray.hstack mf (NDArray.eye 2))
  showN "row m 1" (NDArray.row m 1)
  showN "col m 2" (NDArray.col m 2)
  IO.println ""

  -- 逐元素：abs、log、sin、round、clip、power、scale、select
  let xs := NDArray.ofList [-2.0, -0.5, 0.5, 2.0]
  IO.println s!"abs xs = {NDArray.abs xs}"
  IO.println s!"exp (linspace 0 1 3) = {NDArray.exp (NDArray.linspace 0 1 3)}"
  IO.println s!"log (eye 2 + eye 2) = {NDArray.log ((NDArray.eye 2).add (NDArray.eye 2)).toOption.get!}"
  IO.println s!"sin (linspace 0 3.14159 3) = {NDArray.sin (NDArray.linspace 0 3.14159 3)}"
  IO.println s!"round (linspace 0 1 5) = {NDArray.round (NDArray.linspace 0 1 5)}"
  IO.println s!"clip xs (-0.5) 0.5 = {NDArray.clip xs (-0.5) 0.5}"
  IO.println s!"power xs 2 = {(NDArray.power xs (NDArray.full xs.shape 2.0)).toOption.get!}"
  IO.println s!"scale mf 10 = {NDArray.scale mf 10}"
  let cond : NDArray Bool := { shape := xs.shape, data := xs.data.map (· > 0) }
  showN "select cond 1 -1" ((NDArray.select cond (NDArray.full xs.shape 1.0) (NDArray.full xs.shape (-1.0))))
  IO.println ""

  -- 歸約：maxAxis、minAxis、prodAxis、cumsum、argmax
  showN "maxAxis m→f axis 1" ((m.map Int.toFloat).maxAxis 1)
  showN "minAxis m→f axis 0" ((m.map Int.toFloat).minAxis 0)
  IO.println s!"prodAll mf = {NDArray.prodAll mf}"
  showN "prodAxis mf axis 0" (NDArray.prodAxis mf 0)
  IO.println s!"cumsum (linspace 0 3 4) = {NDArray.cumsum (NDArray.linspace 0 3 4)}"
  IO.println s!"cumprod (linspace 1 4 4) = {NDArray.cumprod (NDArray.linspace 1 4 4)}"
  IO.println s!"argmaxAll (linspace 0 4 5) = {NDArray.argmaxAll (NDArray.linspace 0 4 5)}"
  IO.println s!"argminAll xs = {NDArray.argminAll xs}"
  IO.println s!"argmaxAxis m→f axis 0 = {((m.map Int.toFloat).argmaxAxis 0).toOption}"
  IO.println ""

  -- 矩陣：trace、norm、outer、kron、matvec
  IO.println s!"trace mf = {NDArray.trace mf}"
  IO.println s!"norm mf = {NDArray.norm mf}          -- Frobenius"
  IO.println s!"norm1 mf = {NDArray.norm1 mf}"
  IO.println s!"normInf mf = {NDArray.normInf mf}"
  showN "outer [1,2] [3,4,5]" (NDArray.outer (NDArray.ofList [1.0, 2.0]) (NDArray.ofList [3.0, 4.0, 5.0]))
  showN "kron eye2 mf" (NDArray.kron (NDArray.eye 2) mf)
  showN "matvec mf [1,1]" (NDArray.matvec mf (NDArray.ofList [1.0, 1.0]))
  IO.println ""

  -- 行列式、秩、反矩陣、解方程組
  IO.println s!"det mf = {NDArray.det mf}"
  IO.println s!"det eye 3 = {NDArray.det (NDArray.eye 3)}"
  IO.println s!"matrixRank mf = {NDArray.matrixRank mf}"
  showN "inv mf" (NDArray.inv mf)
  showN "inv mf @ mf" (do
    let im ← NDArray.inv mf
    NDArray.matmul im mf)
  showN "solve mf [1,1]" (NDArray.solve mf (NDArray.ofList [1.0, 1.0]))
  IO.println s!"det 奇異矩陣 = {NDArray.det ((NDArray.ofList2D [[1.0, 2.0], [2.0, 4.0]]).toOption.get!)}"
  IO.println ""

  -- Cholesky 與主特徵值
  let spd := (NDArray.ofList2D [[4.0, 2.0], [2.0, 3.0]]).toOption.get!
  showN "cholesky spd" (NDArray.cholesky spd)
  match NDArray.eigMax mf 200 with
  | .ok (eig, v) => IO.println s!"eigMax mf 200 = (特徵值 {eig}, 特徵向量 {v})"
  | .error e => IO.println s!"eigMax 錯誤：{e}"
  IO.println "(驗證：A @ v 應約等於 λ v)"
