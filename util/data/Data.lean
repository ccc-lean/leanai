import Data.DataFrame
import Data.Text
import Data.MNIST
import Data.Datasets
import Data.Preprocess
import Data.Scaler
import Data.Tokenizer

/-! # Data 函式庫入口

資料與資料相關程式的集中地（2026-12-12 重構決策）：
資料檔在 `data/mnist/`、`data/corpus/`；程式碼在 `util/data/` 的
`Data/` 模組下（2026-12-14 自 data/ 遷入 util/data/）。成員：

- `Data.DataFrame`：pandas 風格型別化表格（CSV/TSV、groupby、join、describe）
- `Data.Text`：字元級 Vocab 與語料工具（原 NN.Text / IRNN.Text）
- `Data.MNIST`：MNIST IDX loader 與批次建立（原 NN/IRNN.MNIST 的 loader 部分）
- `Data.Datasets`：內嵌資料集與合成資料產生器（原 ML.Datasets）
- `Data.Preprocess`：trainTestSplit / polyFeatures（原 ML.Preprocess）
- `Data.Scaler`：StandardScaler / MinMaxScaler（原 RStat.Scaler，保留相容別名）
- `Data.Tokenizer`：byte-level BPE tokenizer（訓練/編解碼/merges 存取，roadmap7 #9）

相依方向：Data 只依賴 Tensor / Lib，不依賴任何模型函式庫。 -/
