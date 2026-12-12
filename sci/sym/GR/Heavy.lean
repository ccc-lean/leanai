import GR.Examples
open GR Sym

def envS : List (String × Float) := [("M", 1.0), ("r", 3.0), ("th", 1.0), ("ph", 0.4), ("t", 0.0)]

#eval (ricci schwarzschild).map (fun row => row.map (fun e => evalWith envS e))
#eval evalWith envS (ricciScalar schwarzschild)
#eval (einstein schwarzschild).map (fun row => row.map (fun e => evalWith envS e))
