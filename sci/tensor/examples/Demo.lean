import Tensor

open Tensor

def m : NDArray Int := (NDArray.ofList2D [[1, 2, 3], [4, 5, 6]]).toOption.get!

def mf : NDArray Float := (NDArray.ofList2D [[4.0, 2.0], [1.0, 3.0]]).toOption.get!

/-- 印出標籤與 Except 結果。 -/
def showN {α : Type} [ToString α] [Inhabited α] (label : String)
    (r : Except String (NDArray α)) : IO Unit :=
  IO.println s!"{label} = {match r with | .ok a => toString a | .error e => s!"錯誤：{e}"}"

/-- 由對角線值建立 rows × cols 的對角矩陣（其餘為 0）。 -/
def diagFlat (vals : Array Float) (rows cols : Nat) : NDArray Float :=
  { shape := #[rows, cols],
    data := (Array.range (rows * cols)).map fun k =>
      if k / cols == k % cols then vals[k / cols]! else 0.0 }

def fmt6 (v : Float) : String := (Float.round (v * 10000) / 10000).toString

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
  IO.println ""

  -- 索引與形狀（第一階段）
  let g : NDArray Float := (((NDArray.arange 12).map (·.toFloat)).reshape #[3, 4]).toOption.get!
  IO.println s!"g = {g}"
  showN "sliceAxis g 0 1 3（第 1~2 列）" (NDArray.sliceAxis g 0 1 3)
  showN "sliceAxis g 1 0 4 2（每列第 0、2 行）" (NDArray.sliceAxis g 1 0 4 2)
  showN "sliceAxis g 0 (-2) 3（負索引：最後兩列）" (NDArray.sliceAxis g 0 (-2) 3)
  showN "concatenate g g axis 0" (NDArray.concatenate g g 0)
  showN "concatenate g g axis 1" (NDArray.concatenate g g 1)
  IO.println s!"expandDims g 0 shape = {(NDArray.expandDims g 0).toOption.get!.shape}"
  IO.println s!"squeeze 後 shape = {(NDArray.expandDims g 0).toOption.get!.squeeze.shape}"
  IO.println s!"squeezeAxis (1×3) axis 0 = {(NDArray.squeezeAxis (NDArray.full #[1, 3] (9 : Float)) 0).toOption.get!}"
  let t3 : NDArray Float := (((NDArray.arange 24).map (·.toFloat)).reshape #[2, 3, 4]).toOption.get!
  showN "permuteAxes #[2,0,1]（2×3×4 → 4×2×3）" (NDArray.permuteAxes t3 #[2, 0, 1])
  IO.println s!"  攤平 = {(NDArray.permuteAxes t3 #[2, 0, 1]).toOption.get!.flatten.data}（new[i][j][k] = old[j][k][i]）"
  showN "tile g #[2, 1]" (NDArray.tile g #[2, 1])
  showN "repeatAxis g 2 axis 1" (NDArray.repeatAxis g 2 1)
  showN "flip g axis 1" (NDArray.flip g 1)
  showN "roll g 1 axis 0" (NDArray.roll g 1 0)
  showN "roll g (-1) axis 1（負位移）" (NDArray.roll g (-1) 1)
  showN "triu g" (NDArray.triu g)
  showN "triu g 1" (NDArray.triu g 1)
  showN "tril g (-1)" (NDArray.tril g (-1))
  IO.println s!"pad g 1（常數 0） = {NDArray.pad g 1 (0.0 : Float)}"
  IO.println ""

  -- 比較、邏輯與遮罩（第二階段）
  let h : NDArray Float := (NDArray.ofList2D [[1.0, 4.0], [2.0, 3.0]]).toOption.get!
  IO.println s!"gt h (full 2) = {(NDArray.gt h (NDArray.full h.shape 2.0)).toOption.get!}"
  IO.println s!"ge h 2 = {(NDArray.ge h (NDArray.full h.shape 2.0)).toOption.get!}"
  IO.println s!"eqCmp h (full 3) = {(NDArray.eqCmp h (NDArray.full h.shape 3.0)).toOption.get!}"
  let mask := (NDArray.gt h (NDArray.full h.shape 2.0)).toOption.get!
  IO.println s!"logicalNot mask = {NDArray.logicalNot mask}"
  IO.println s!"logicalOr mask (full true) = {(NDArray.logicalOr mask (NDArray.full mask.shape true)).toOption.get!}"
  IO.println s!"anyAll mask = {NDArray.anyAll mask}、allAll mask = {NDArray.allAll mask}"
  IO.println s!"anyAxis mask 0 = {(NDArray.anyAxis mask 0).toOption}"
  IO.println s!"allAxis mask 0 = {(NDArray.allAxis mask 0).toOption}"
  IO.println s!"nonzero h = {NDArray.nonzero h}（多維索引）"
  IO.println s!"countNonzero h = {NDArray.countNonzero h}"
  showN "whereMask h mask（大於 2 的元素）" (NDArray.whereMask h mask)
  IO.println s!"tanh (full 1) = {NDArray.tanh (NDArray.full h.shape 1.0)}"
  IO.println s!"sigmoid (full 0) = {NDArray.sigmoid (NDArray.full h.shape 0.0)}"
  IO.println s!"sign xs = {NDArray.sign xs}"
  showN "maximum h (full 2)" (NDArray.maximum h (NDArray.full h.shape 2.0))
  showN "minimum h (full 2)" (NDArray.minimum h (NDArray.full h.shape 2.0))
  IO.println s!"arcsin (full 0.5) = {NDArray.arcsin (NDArray.full h.shape 0.5)}"
  IO.println s!"arctan2 (full 1) (full 1) = {(NDArray.arctan2 (NDArray.full h.shape 1.0) (NDArray.full h.shape 1.0)).toOption.get!}（應為 π/4 ≈ 0.785）"
  IO.println ""

  -- 排序與集合（第三階段）
  let u : NDArray Float := (NDArray.ofList [3.0, 1.0, 2.0, 3.0, 1.0])
  IO.println s!"u = {u}"
  IO.println s!"sortAxis g axis 0 = {(NDArray.sortAxis g 0).toOption.get!}"
  IO.println s!"sortAxis g axis 1 = {(NDArray.sortAxis g 1).toOption.get!}"
  IO.println s!"argsortAll u = {NDArray.argsortAll u}（排序後 [1, 1, 2, 3, 3]）"
  IO.println s!"argsortAxis g axis 1 = {(NDArray.argsortAxis g 1).toOption.get!}（g 的每列已遞增，應為 0 1 2 3）"
  IO.println s!"unique u = {NDArray.unique u}（應為 [1, 2, 3]）"
  IO.println s!"searchsorted [0,1,2,3] 2.5 = {NDArray.searchsorted ((NDArray.arange 4).map (·.toFloat)) 2.5}（應為 3）"
  IO.println ""

  -- 線性代數補完（第四階段）
  -- lstsq：擬合 y = 1·t - 0.95（NumPy 文件的經典範例）
  let lsa := (NDArray.ofList2D [[0.0, 1.0], [1.0, 1.0], [2.0, 1.0], [3.0, 1.0]]).toOption.get!
  let lsb := (NDArray.ofList [-1.0, 0.2, 0.9, 2.1])
  showN "lstsq（最小平方，理論 [1, -0.95]）" (NDArray.lstsq lsa lsb)
  showN "pinv mf（A @ pinv A 應為 I）" (do
    let p ← NDArray.pinv mf
    NDArray.matmul mf p)
  showN "matrixPower mf 3" (NDArray.matrixPower mf 3)
  showN "matrixPower mf 0（應為 I）" (NDArray.matrixPower mf 0)
  showN "matrixPower mf (-1)（應等於 inv mf）" (NDArray.matrixPower mf (-1))
  showN "expm diag(1,2)（對角 [e, e²]）" (NDArray.expm (diagFlat #[1.0, 2.0] 2 2))
  IO.println s!"slogdet mf = {NDArray.slogdet mf}（det = 10，log|det| = 2.3026）"
  IO.println s!"slogdet 奇異 = {NDArray.slogdet ((NDArray.ofList2D [[1.0, 2.0], [2.0, 4.0]]).toOption.get!)}"
  IO.println s!"cond eye 3 = {NDArray.cond (NDArray.eye 3)}（應為 1）"
  IO.println s!"cond diag(1,100) = {NDArray.cond (diagFlat #[1.0, 100.0] 2 2)}（應為 100）"
  let utri := (NDArray.ofList2D [[2.0, 1.0], [0.0, 4.0]]).toOption.get!
  showN "solveTriangular U [3,4]（解 [1,1]）" (NDArray.solveTriangular utri (NDArray.ofList [3.0, 4.0]))
  IO.println ""

  -- SciPy 經典功能（第五階段）
  -- convolve：np.convolve([1,2,3], [0,1,0.5]) = [0, 1, 2.5, 4, 1.5]
  let cv := (NDArray.ofList [1.0, 2.0, 3.0])
  showN "convolve full（理論 [0,1,2.5,4,1.5]）" (NDArray.convolve cv (NDArray.ofList [0.0, 1.0, 0.5]))
  showN "convolve same" (NDArray.convolve cv (NDArray.ofList [0.0, 1.0, 0.5]) "same")
  showN "convolve valid" (NDArray.convolve cv (NDArray.ofList [0.0, 1.0, 0.5]) "valid")
  -- FFT：[1,2,3,4] → [10, -2+2i, -2, -2-2i]；[1,1,1,1] → [4,0,0,0]
  IO.println s!"fft [1,1,1,1] = {(NDArray.fft (NDArray.ofList [1.0, 1.0, 1.0, 1.0])).toOption.get!}"
  IO.println s!"fft [1,2,3,4] = {(NDArray.fft (NDArray.ofList [1.0, 2.0, 3.0, 4.0])).toOption.get!}"
  showN "ifft 還原 [1,2,3,4]" (do
    let f ← NDArray.fft (NDArray.ofList [1.0, 2.0, 3.0, 4.0])
    NDArray.ifftC f)
  -- 積分：∫₀² x² dx = 8/3 ≈ 2.6667；梯形 [1,2,3] dx=1 → 4
  IO.println s!"trapz [1,2,3] dx 1 = {NDArray.trapz cv}"
  IO.println s!"trapz [1,2,3] x=[0,2,3] = {(NDArray.trapz cv (NDArray.ofList [0.0, 2.0, 3.0])).toOption.get!}（應為 5.5）"
  IO.println s!"simpson x² 於 [0,1,2] = {(NDArray.simpson (NDArray.ofList [0.0, 1.0, 4.0])).toOption.get!}（8/3 ≈ 2.6667）"
  IO.println s!"simpson [1,1,1] = {(NDArray.simpson (NDArray.ofList [1.0, 1.0, 1.0])).toOption.get!}（應為 2）"
  -- cdist
  showN "cdist 歐氏（[[0,0],[1,1]] vs [[0,0],[0,1]]）" (NDArray.cdist
    ((NDArray.ofList2D [[0.0, 0.0], [1.0, 1.0]]).toOption.get!)
    ((NDArray.ofList2D [[0.0, 0.0], [0.0, 1.0]]).toOption.get!))
  showN "cdist 餘弦" (NDArray.cdist
    ((NDArray.ofList2D [[1.0, 0.0], [1.0, 1.0]]).toOption.get!)
    ((NDArray.ofList2D [[1.0, 0.0]]).toOption.get!) .cosine)
  -- polyfit：三點 [0,1,2]、[1,3,7] 精確擬合 y = x² + x + 1 → [1,1,1]
  showN "polyfit（理論 [1,1,1]）" (NDArray.polyfit (NDArray.ofList [0.0, 1.0, 2.0]) (NDArray.ofList [1.0, 3.0, 7.0]) 2)
  IO.println s!"polyval [1,2,3] @ 2 = {NDArray.polyval (NDArray.ofList [1.0, 2.0, 3.0]) 2.0}（應為 11）"
  showN "polyvalOn [1,2,3] @ [0,1,2]" (pure (NDArray.polyvalOn (NDArray.ofList [1.0, 2.0, 3.0]) (NDArray.ofList [0.0, 1.0, 2.0])))
  -- interp：xp=[0,1,2] fp=[0,10,20]
  let xpv := (NDArray.ofList [0.0, 1.0, 2.0])
  let fpv := (NDArray.ofList [0.0, 10.0, 20.0])
  IO.println s!"interp 0.5 = {(NDArray.interp 0.5 xpv fpv).toOption.get!}（應為 5）"
  IO.println s!"interp -1（夾端點）= {(NDArray.interp (-1.0) xpv fpv).toOption.get!}、interp 5 = {(NDArray.interp 5.0 xpv fpv).toOption.get!}"
  IO.println ""

  -- 張量收縮（第六階段）
  let a3 : NDArray Float := (((NDArray.arange 24).map (·.toFloat)).reshape #[2, 3, 4]).toOption.get!
  let b45 : NDArray Float := (((NDArray.arange 20).map (·.toFloat)).reshape #[4, 5]).toOption.get!
  -- tensordotN：收縮 a3 的軸 2 與 b45 的軸 0 → 2×3×5，等於 einsum "ijk,kl->ijl"
  showN "tensordotN a3 b45 1" (NDArray.tensordotN a3 b45 1)
  showN "einsum ijk,kl->ijl（應與上相同）" (NDArray.einsum "ijk,kl->ijl" a3 (some b45))
  -- einsum 對照矩陣乘法
  showN "einsum ij,jk->ik（= matmul）" (NDArray.einsum "ij,jk->ik" mf (some (NDArray.eye 2)))
  showN "einsum i,i->（= dot [1,2,3]·[4,5,6] = 32）" (NDArray.einsum "i,i->" (NDArray.ofList [1.0, 2.0, 3.0]) (some (NDArray.ofList [4.0, 5.0, 6.0])))
  showN "einsum i,j->ij（= outer）" (NDArray.einsum "i,j->ij" (NDArray.ofList [1.0, 2.0]) (some (NDArray.ofList [3.0, 4.0, 5.0])))
  showN "einsum ij->i（列加總）" (NDArray.einsum "ij->i" g)
  showN "einsum ij->（總和）" (NDArray.einsum "ij->" g)
  showN "einsum ij,jk（省略箭頭，推斷 ->ik）" (NDArray.einsum "ij,jk" mf (some (NDArray.eye 2)))
  -- 三維批次矩陣乘法：bij,bjk->bik
  let ba : NDArray Float := (((NDArray.arange 8).map (·.toFloat)).reshape #[2, 2, 2]).toOption.get!
  showN "einsum bij,bjk->bik" (NDArray.einsum "bij,bjk->bik" ba (some ba))
  IO.println s!"  攤平 = {(NDArray.einsum "bij,bjk->bik" ba (some ba)).toOption.get!.flatten.data}（應為 [2,3,6,11,46,55,66,79]）"
  IO.println s!"  ba[0] = {(NDArray.sliceAxis ba 0 0 1).toOption.get!.flatten.data}"
  IO.println s!"  批次 0 應為 ba[0] @ ba[0] = [[2, 3], [6, 11]]"
  -- tensordot 與 einsum 結果逐元素一致
  match NDArray.tensordotN a3 b45 1, NDArray.einsum "ijk,kl->ijl" a3 (some b45) with
  | .ok x, .ok y =>
    IO.println s!"tensordot 與 einsum 一致：{x.flatten.data == y.flatten.data}"
  | _, _ => IO.println "比對失敗"
  IO.println ""

  -- 自動微分（第六階段）
  match AD.run (do
    -- y = x1·x2 + exp(x1)；∂y/∂x1 = x2 + e^{x1}、∂y/∂x2 = x1
    let x1 ← AD.mkVar (NDArray.ofList [1.0, 2.0])
    let x2 ← AD.mkVar (NDArray.ofList [3.0, 4.0])
    let t1 ← AD.mul x1 x2
    let t2 ← AD.exp x1
    let y ← AD.add t1 t2
    let g ← AD.grad y #[x1, x2]
    pure (g[0]!, g[1]!)) with
  | .ok ((d1, d2), _) =>
    IO.println s!"AD: ∂(x1·x2+e^x1)/∂x1 = {d1}（理論 [5.718282, 11.389056]）"
    IO.println s!"AD: ∂(x1·x2+e^x1)/∂x2 = {d2}（理論 [1, 2]）"
  | .error e => IO.println s!"AD 錯誤：{e}"
  -- 廣播：x [2,3] + y [3]，∂z/∂y 應為 [2,2,2]（沿列加總）
  match AD.run (do
    let x ← AD.mkVar (NDArray.full #[2, 3] 1.0)
    let y ← AD.mkVar (NDArray.ofList [1.0, 1.0, 1.0])
    let z ← AD.add x y
    let g ← AD.grad z #[y]
    pure g[0]!) with
  | .ok (d, _) => IO.println s!"AD: 廣播加法的 ∂z/∂y = {d}（理論 [2, 2, 2]）"
  | .error e => IO.println s!"AD 錯誤：{e}"
  -- sigmoid/tanh/relu 在 0 的導數：0.25、1、0
  match AD.run (do
    let x ← AD.mkVar (NDArray.ofList [0.0, 0.0, -1.0, 2.0])
    let s ← AD.sigmoid x
    let t ← AD.tanh x
    let r ← AD.relu x
    let gs ← AD.grad s #[x]
    let gt2 ← AD.grad t #[x]
    let gr ← AD.grad r #[x]
    pure (gs[0]!.data[0]!, gt2[0]!.data[1]!, gr[0]!.data[2]!, gr[0]!.data[3]!)) with
  | .ok ((ds, dt, dr0, dr2), _) =>
    IO.println s!"AD: sigmoid'(0) = {ds}（0.25）、tanh'(0) = {dt}（1）、relu'(-1) = {dr0}（0）、relu'(2) = {dr2}（1）"
  | .error e => IO.println s!"AD 錯誤：{e}"
  -- 梯度下降線性迴歸：資料 (0,1),(1,3),(2,7),(3,13) 的最小平方直線為 w=4, b=0
  let xData : NDArray Float := (NDArray.ofList [0.0, 1.0, 2.0, 3.0])
  let yData : NDArray Float := (NDArray.ofList [1.0, 3.0, 7.0, 13.0])
  let mut w := 0.0
  let mut b := 0.0
  for step in [0:301] do
    match AD.run (do
      let wv ← AD.mkVar (NDArray.scalar w)
      let bv ← AD.mkVar (NDArray.scalar b)
      let xv ← AD.mkVar xData
      let yv ← AD.mkVar yData
      let wx ← AD.mul wv xv
      let pred ← AD.add wx bv
      let diff ← AD.sub pred yv
      let sq ← AD.mul diff diff
      let loss ← AD.sum sq
      let g ← AD.grad loss #[wv, bv]
      pure (g[0]!.data[0]!, g[1]!.data[0]!)) with
    | .ok ((dw, db), _) =>
      w := w - 0.01 * dw
      b := b - 0.01 * db
      if step % 150 == 0 then
        IO.println s!"GD 第 {step} 步：w = {fmt6 w}, b = {fmt6 b}"
    | .error e => IO.println s!"GD 錯誤：{e}"
  IO.println s!"GD 收斂：w ≈ 4, b ≈ 0 → w = {fmt6 w}, b = {fmt6 b}"
  IO.println ""

  -- 稀疏矩陣（第六階段）
  match CSR.ofDense ((NDArray.ofList2D [[1.0, 0.0, 2.0], [0.0, 3.0, 0.0], [4.0, 0.0, 5.0]]).toOption.get!) with
  | .ok sa => do
    IO.println s!"CSR: nnz = {CSR.nnz sa}（9 個元素中 5 個非零）、isValid = {sa.isValid}"
    let b2 := (NDArray.ofList2D [[5.0, 4.0], [3.0, 2.0], [1.0, 0.0]]).toOption.get!
    showN "CSR.toDense（還原原矩陣）" (pure (sa.toDense))
    showN "CSR.matvec [1,1,1]" (CSR.matvec sa (NDArray.ofList [1.0, 1.0, 1.0]))
    showN "CSR @ 稠密（= 稠密 matmul）" (CSR.matmulDense sa b2)
    showN "稠密 matmul 對照" (NDArray.matmul ((NDArray.ofList2D [[1.0, 0.0, 2.0], [0.0, 3.0, 0.0], [4.0, 0.0, 5.0]]).toOption.get!) b2)
    match CSR.ofDense b2 with
    | .ok sb => do
      let ab ← IO.ofExcept (CSR.matmul sa sb)
      let st := CSR.transpose sa
      let asum ← IO.ofExcept (CSR.add sa st)
      showN "CSR @ CSR（轉回稠密）" (pure ab.toDense)
      showN "CSR.add sa saᵀ（= sa + saᵀ）" (pure asum.toDense)
      let sst ← IO.ofExcept (CSR.matmul sa st)
      showN "CSR.transpose（轉回稠密）" (pure st.toDense)
      IO.println s!"transpose 後 nnz = {CSR.nnz st}、sa @ saᵀ 的非零個數 = {(sst.toDense.data.filter (· != 0)).size}"
    | .error e => IO.println s!"CSR 錯誤：{e}"
  | .error e => IO.println s!"CSR 錯誤：{e}"
  IO.println ""

  -- 步幅式 View（第六階段）：切片/反轉/排列都是 O(1) 後設資料操作
  let big : NDArray Float := (((NDArray.arange 48).map (·.toFloat)).reshape #[6, 8]).toOption.get!
  let v0 := View.ofDense big
  -- 鏈式切片：列 1:5 再行 [0,2,4,6]，與稠密版 sliceAxis 兩次結果比對
  let v1 ← IO.ofExcept (View.slice v0 0 1 5)
  let v2 ← IO.ofExcept (View.slice v1 1 0 8 2)
  let dense2 := ((NDArray.sliceAxis ((NDArray.sliceAxis big 0 1 5).toOption.get!) 1 0 8 2).toOption.get!)
  IO.println s!"View 鏈式切片 shape = {v2.shape}（4×4）"
  IO.println s!"View 切片與稠密 sliceAxis 一致：{v2.toDense.data == dense2.data}"
  IO.println s!"v2 前 4 元素 = {v2.toDense.data.extract 0 4}（應為 [8, 10, 12, 14]）"
  -- 反轉（負步幅）
  let vf ← IO.ofExcept (View.flip v0 1)
  IO.println s!"View.flip 與稠密 flip 一致：{vf.toDense.data == (NDArray.flip big 1).toOption.get!.data}"
  -- 廣義轉置（3 維）
  let t3v : NDArray Float := (((NDArray.arange 24).map (·.toFloat)).reshape #[2, 3, 4]).toOption.get!
  let vp ← IO.ofExcept (View.permute (View.ofDense t3v) #[2, 0, 1])
  IO.println s!"View.permute 與稠密 permuteAxes 一致：{vp.toDense.data == (NDArray.permuteAxes t3v #[2, 0, 1]).toOption.get!.data}"
  -- row / col / expand（步幅 0 廣播）
  let vr ← IO.ofExcept (View.row v0 2)
  IO.println s!"View.row 2 = {vr.toDense.data}（big 第 3 列）"
  let ve ← IO.ofExcept (View.expand (View.ofDense (NDArray.ofList [1.0, 2.0])) 0 3)
  IO.println s!"View.expand 步幅 0 廣播 = {ve.toDense.data}（[1,2] 重複 3 次）"
  -- get 與 offset：切片後的 view 讀值
  IO.println s!"View.get v2 [2,1] = {v2.get #[2, 1]}（big[3, 2] = 26）"
  IO.println ""

  -- QR 分解
  match NDArray.qr mf with
  | .ok (q, r) => do
    IO.println s!"qr mf → Q = {q}"
    IO.println s!"           R = {r}"
    showN "Q @ R（應等於 mf）" (NDArray.matmul q r)
    showN "Qᵀ @ Q（應為 I）" (do
      let qt ← q.transpose
      NDArray.matmul qt q)
  | .error e => IO.println s!"qr 錯誤：{e}"
  IO.println ""

  -- LU 分解
  match NDArray.lu mf with
  | .ok (p, l, u) => do
    IO.println s!"lu mf → P = {p}"
    IO.println s!"        L = {l}"
    IO.println s!"        U = {u}"
    showN "P @ mf（= L @ U）" (NDArray.matmul p mf)
    showN "L @ U" (NDArray.matmul l u)
  | .error e => IO.println s!"lu 錯誤：{e}"
  IO.println ""

  -- 對稱特徵分解（Jacobi）
  match NDArray.eigSym spd with
  | .ok (vals, vecs) => do
    IO.println s!"eigSym spd → 特徵值 {vals}"
    IO.println s!"             特徵向量（各行）{vecs}"
    showN "V @ diag(λ) @ Vᵀ（應等於 spd）" (do
      let vt ← vecs.transpose
      let d := diagFlat vals.data 2 2
      let vd ← NDArray.matmul vecs d
      NDArray.matmul vd vt)
  | .error e => IO.println s!"eigSym 錯誤：{e}"
  IO.println ""

  -- SVD
  let tall := (NDArray.ofList2D [[3.0, 0.0], [0.0, 2.0], [0.0, 0.0]]).toOption.get!
  match NDArray.svd tall with
  | .ok (u, σ, v) => do
    IO.println s!"svd tall → U = {u}"
    IO.println s!"           σ = {σ}"
    IO.println s!"           V = {v}"
    showN "U @ diag(σ) @ Vᵀ（應等於 tall）" (do
      let vt ← v.transpose
      let d := diagFlat σ.data 2 2
      let ud ← NDArray.matmul u d
      NDArray.matmul ud vt)
  | .error e => IO.println s!"svd 錯誤：{e}"
  IO.println ""

  -- 一般特徵分解（QR 演算法 + 反迭代）
  match NDArray.eig mf with
  | .ok (vals, vecs) => do
    IO.println s!"eig mf → 特徵值 {vals}（理論值 [5, 2]）"
    IO.println s!"         特徵向量（各行）{vecs}"
    showN "A @ v₁（應約等於 λ₁ v₁）" (do
      let v1 : NDArray Float := { shape := #[2], data := #[vecs.data[0]!, vecs.data[2]!] }
      NDArray.matvec mf v1)
    IO.println s!"λ₁ v₁ = {vals.data[0]! * vecs.data[0]!}, {vals.data[0]! * vecs.data[2]!}"
  | .error e => IO.println s!"eig 錯誤：{e}"
  IO.println ""

  -- 複數特徵分解：旋轉矩陣的特徵值為 e^{±iθ} = ±i
  let rot := (NDArray.ofList2D [[0.0, -1.0], [1.0, 0.0]]).toOption.get!
  match NDArray.eigC rot with
  | .ok (vals, vecs) => do
    IO.println s!"eigC rot → 特徵值 {vals}（理論值 i 與 -i）"
    IO.println s!"           特徵向量（各行）{vecs}"
    let lam := vals.data[0]!
    let v1 : NDArray Complex := { shape := #[2], data := #[vecs.data[0]!, vecs.data[2]!] }
    let av ← IO.ofExcept (NDArray.cMatvec (NDArray.toComplex rot) v1)
    IO.println s!"A @ v₁ = {av}"
    IO.println s!"λ₁ v₁ = {lam * vecs.data[0]!}, {lam * vecs.data[2]!}"
  | .error e => IO.println s!"eigC 錯誤：{e}"
  -- 實特徵值矩陣走複數路徑也一致
  match NDArray.eigC mf with
  | .ok (vals, _) => IO.println s!"eigC mf  → 特徵值 {vals}（理論值 [5, 2]，虛部應為 0）"
  | .error e => IO.println s!"eigC 錯誤：{e}"

  -- ── Tensor.Random（包裝 Lib.Rng 的 PCG32，可重現）──
  IO.println "── Tensor.Random ──"
  -- 同種子完全可重現，且序列與直接使用 Lib.Rng 一致
  let (r1, _) := rand #[3] (Lib.Rng.setSeed 42)
  let (r2, _) := rand #[3] (Lib.Rng.setSeed 42)
  let (u0, _) := (Lib.Rng.setSeed 42).nextFloat
  IO.println s!"rand #[3] 同種子可重現 = {r1.data == r2.data}、與 Lib.Rng 一致 = {r1.data[0]! == u0}"
  IO.println s!"  rand #[3] = {r1}"
  -- randn：100k 樣本均值 ≈ 0、標準差 ≈ 1
  let (g, _) := randn #[100000] 0 1 (Lib.Rng.setSeed 7)
  let gmu := g.data.foldl (· + ·) 0 / 100000
  let gsd := Float.sqrt
    (g.data.foldl (fun acc v => acc + (v - gmu) * (v - gmu)) 0 / 99999)
  IO.println s!"randn 100k：mean = {gmu}（≈0）、sd = {gsd}（≈1）"
  -- randPerm：0..n-1 的隨機排列（minibatch 洗牌用）
  let (perm, _) := randPerm 8 (Lib.Rng.setSeed 3)
  IO.println s!"randPerm 8 = {perm}"
  -- bernoulliMask：dropout 用的 0/1 遮罩，保留比例 ≈ pKeep
  let (bm, _) := bernoulliMask #[100000] 0.7 (Lib.Rng.setSeed 5)
  let keep := bm.data.foldl (· + ·) 0 / 100000
  IO.println s!"bernoulliMask p=0.7 保留比例 = {keep}（≈0.7）"
  -- 初始化：Xavier 均勻（界限 sqrt(6/(fanIn+fanOut))）與 He 常態
  let (xw, _) := xavierUniform #[64, 32] 64 32 (Lib.Rng.setSeed 9)
  let bnd := Float.sqrt (6.0 / 96.0)
  IO.println s!"xavierUniform [64,32]：全部落在 [-{bnd}, {bnd}] = {xw.data.all (fun v => Float.abs v <= bnd)}"
  let (hw, _) := heNormal #[64, 32] 64 (Lib.Rng.setSeed 11)
  let hmu := hw.data.foldl (· + ·) 0 / 2048
  let hsd := Float.sqrt
    (hw.data.foldl (fun acc v => acc + (v - hmu) * (v - hmu)) 0 / 2047)
  IO.println s!"heNormal [64,32]：sd = {hsd}（理論 sqrt(2/64) = {Float.sqrt (2.0/64.0)}）"
