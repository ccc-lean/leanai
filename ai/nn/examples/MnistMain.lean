import NN
import Cli

open Tensor NN Data

def runOrFail {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok a => pure a
  | .error msg => throw (IO.userError msg)

/-- 用法：lake exe mnist [mlp|cnn] [訓練步數] [訓練樣本數]
    預設：mlp、1000 步、全部 60000 筆（CPU 上較慢，可先用 10000）。 -/
def spec : Cli.Command where
  name := "mnist"
  help := "MNIST 訓練（nn 版）"
  version := some "1.9.0"
  positionals := [
    { name := "model", required := false, default := some "mlp",
      help := "mlp 或 cnn（其他值視為 mlp）" },
    { name := "steps", required := false, type := .int,
      default := some "1000", help := "訓練步數" },
    { name := "samples", required := false, type := .int,
      default := some "60000", help := "訓練樣本數" }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let which := p.getPositional "model" "mlp"
    let steps := p.getPositionalInt "steps" 1000
    let ntrainArg := p.getPositionalInt "samples" 60000
    if steps < 0 || ntrainArg < 0 then
      IO.eprintln "錯誤：訓練步數與訓練樣本數需為非負整數"
      return 2
    let steps := steps.toNat
    let ntrainArg := ntrainArg.toNat
    let train ← loadMnist "data/mnist/train-images-idx3-ubyte" "data/mnist/train-labels-idx1-ubyte"
    let test ← loadMnist "data/mnist/t10k-images-idx3-ubyte" "data/mnist/t10k-labels-idx1-ubyte"
    let ntrain := min ntrainArg train.count
    let model := if which == "cnn" then cnnModel 8 else mlpModel 64
    let acfg : AdamCfg := { lr := 0.002 }
    IO.println s!"模型：{model.name}，訓練樣本 {ntrain}，步數 {steps}，批次 32"
    let mut params := initModel model 7
    let mut st := initAdam params
    let mut rng := Lib.Rng.setSeed 12345
    for t in [1:steps + 1] do
      let mut idxs : Array Nat := #[]
      for _ in [0:32] do
        let (i, r') := Lib.Rng.nextBounded rng ntrain
        rng := r'
        idxs := idxs.push i
      let (xb, yb) := makeBatch train idxs
      let (ps', st', loss) ← runOrFail (trainBatch model acfg t params st xb yb)
      params := ps'
      st := st'
      if t % 100 == 0 then
        IO.println s!"{Cli.Rich.progressBar t steps}  loss {loss}"
    let acc ← runOrFail (accuracy model params test 1000)
    IO.println s!"測試準確率（測試集前 1000 筆）：{acc}"
    return 0
