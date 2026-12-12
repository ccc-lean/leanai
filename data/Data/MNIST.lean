import Tensor.Core

/-! # Data.MNIST：MNIST IDX 資料載入與批次建立

原 `NN.MNIST` / `IRNN.MNIST` 中重複的 loader 統一抽到這裡；
模型定義留在 `model/nn`、`model/irnn`。資料檔在 `data/mnist/`
（.gitignore 忽略，`sh data/mnist/download.sh` 下載）。 -/

namespace Data
open Tensor

/-- 已載入的 MNIST：圖片為原始 bytes（每張 784 個），標籤為原始 bytes。 -/
structure MnistData where
  images : ByteArray
  labels : ByteArray
  count : Nat

def readU32 (b : ByteArray) (off : Nat) : Nat :=
  (b.get! off).toNat * 16777216 + (b.get! (off + 1)).toNat * 65536
    + (b.get! (off + 2)).toNat * 256 + (b.get! (off + 3)).toNat

/-- 讀取 IDX 格式的圖片與標籤檔（未壓縮）。 -/
def loadMnist (imgPath lblPath : String) : IO MnistData := do
  let ib ← IO.FS.readBinFile imgPath
  let lb ← IO.FS.readBinFile lblPath
  pure { images := ib.extract 16 ib.size, labels := lb.extract 8 lb.size,
         count := readU32 ib 4 }

/-- 依樣本索引建立批次的原始陣列：x 為 [B, 784]（0~1），y 為 one-hot [B, 10]。
    供不使用 `Tensor.NDArray` 的後端（如 IRNN 的 `IR.Tensor`）包裝。 -/
def batchArrays (d : MnistData) (idxs : Array Nat) : Array Float × Array Float :=
  let xs := (Array.range (idxs.size * 784)).map fun k =>
    let i := idxs[k / 784]!
    (d.images.get! (i * 784 + k % 784)).toNat.toFloat / 255.0
  let ys := (Array.range (idxs.size * 10)).map fun k =>
    let i := idxs[k / 10]!
    if (d.labels.get! i).toNat == k % 10 then 1.0 else 0.0
  (xs, ys)

/-- 依樣本索引建立批次：x 為 [B, 784]（0~1），y 為 one-hot [B, 10]。 -/
def makeBatch (d : MnistData) (idxs : Array Nat) : NDArray Float × NDArray Float :=
  let (xs, ys) := batchArrays d idxs
  ({ shape := #[idxs.size, 784], data := xs }, { shape := #[idxs.size, 10], data := ys })

end Data
