import Data.DataFrame

/-! # Data 函式庫入口

資料與資料相關程式的集中地（2026-12-12 重構決策）：
資料檔在 `data/mnist/`、`data/corpus/`，資料程式碼在本目錄的
`Data/` 模組下。目前成員：

- `Data.DataFrame`：pandas 風格型別化表格（CSV/TSV、groupby、join、describe）

待重構遷入：MNIST loader、ML.Datasets、Text/Vocab、Preprocess、Scaler。 -/
