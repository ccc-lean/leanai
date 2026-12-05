import Tensor

open Tensor

def m : NDArray Int := (NDArray.ofList2D [[1, 2, 3], [4, 5, 6]]).toOption.get!

#eval m
#eval m.shape
#eval m.sumAll
#eval (m.sumAxis 0).toOption
#eval (m.sumAxis 1).toOption
#eval (m.transpose).toOption
#eval (NDArray.matmul m (m.transpose.toOption.get!)).toOption
#eval (NDArray.add m (NDArray.scalar 10)).toOption

def v : NDArray Float := NDArray.ofList [1.0, 2.0, 3.0, 4.0]
#eval NDArray.mean v
#eval (NDArray.sqrt v).data
