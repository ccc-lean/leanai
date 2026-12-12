# nn 功能藍圖（改用 tensor 亂數與訓練補完）

接續 [`roadmap1_tensor.md`](roadmap1_tensor.md)、[`roadmap2_rstat.md`](roadmap2_rstat.md)、
[`roadmap3_rplot.md`](roadmap3_rplot.md)、[`roadmap4_ml.md`](roadmap4_ml.md)。

## 現況

nn 已建立在 tensor 之上：`NN.Autograd` 用 `NDArray Float` 做 tape 式反向自動微分
（add/sub/mul/div/matmul/激活/sum/gather），`NN.Layers`（Linear + 激活）、
`NN.Functional`（MSE、log-softmax、交叉熵）、`NN.Optim`（全批次 SGD）、
`NN.Adam`（Adam + GPT 單步訓練）、`NN.Transformer`（單頭因果注意力 GPT）、
`NN.MNIST`（MLP/CNN，im2col + gather 卷積）。

痛點：

- **亂數自帶一套**：`NN.Layers.lcg` 是手寫線性同餘（`randArray` 依賴它），
  MNIST 初始化、GPT 初始化與生成取樣都用它；與 repo 的唯一亂數來源
  `Lib.Rng`（PCG32，`lib` 套件）不一致，且只有均勻分佈。
- tensor 目前**沒有任何隨機函數**（`rand`/`randn`/`randPerm` 都缺），
  導致 nn 必須自帶 LCG。
- **訓練只能全批次**：`fit` 每步用整個資料集，無 minibatch、無 epoch 洗牌。
- 無 **dropout** 等正規化手段。

## 規劃原則

- **亂數唯一來源 = `Lib.Rng`**（PCG32、純函數式狀態、同種子必可重現）。
  tensor 包裝成 NDArray 層級的 `Tensor.Random`，nn 不再自帶 LCG；
  sci/rstat/ml 已用的 `Lib.Rng` 不動。
- **自動微分歸 nn**：tape、`backward` 留在 `NN.Autograd`，tensor 不做微分。
- API 對齊 PyTorch 慣例（`rand`/`randn`/`randPerm`、`dropout`、minibatch），
  但保持純函數式：隨機函數一律「吃 `Rng`、回傳（結果 × 新 `Rng`）」，
  不用 IO、不隱藏全域狀態。
- 驗證方式：tensor 以 `Demo.lean`/`#eval` 檢查統計性質（均值、變異數、可重現性）；
  nn 以訓練收斂基準（XOR、MNIST 子集）與 demo 輸出檢查。

## 第 0 階段：`Tensor.Random`（前置工程，✅ 已完成）

已於 `Tensor/Random.lean` 實作（`sci/tensor/lakefile.lean` 新增 `require lib`，
亂數核心只有 `Lib.Rng` 的 PCG32 一份）並在 `sci/tensor/Demo.lean` 驗證：
`rand` 100k 均值 0.499984（理論 0.5）、`randn` 100k 均值 8e-6/sd 1.0044、
`bernoulliMask(p=0.7)` 保留比例 0.700030、`randPerm` 為完整排列、
`xavierUniform` 全落在 ±sqrt(6/96)、`heNormal` sd 0.1817（理論 0.1768）、
同種子完全可重現且序列與直接使用 `Lib.Rng` 一致。

| 函數 | PyTorch 對應 | 說明 |
|---|---|---|
| `rand shape rng` | `torch.rand(shape)` | U[0,1) 逐元素，回傳 `NDArray Float × Rng` |
| `uniform shape a b rng` | `a + (b-a)*rand` | U[a,b)（初始化用，`a` 可為負） |
| `randn shape mean sd rng` | `torch.randn(shape)` | 常態 N(mean, sd²)（`Lib.Rng.rnormWith`，Box–Muller） |
| `bernoulliMask shape p rng` | `torch.bernoulli` | 0/1 遮罩（dropout 用；p 為保留機率） |
| `randPerm n rng` | `torch.randperm(n)` | 0..n-1 洗牌索引（minibatch 洗牌用，包 `shuffledIndicesWith`） |
| `xavierUniform shape fanIn rng` | `nn.init.xavier_uniform_` | 界限 `sqrt(6/(fanIn+fanOut))` 的均勻初始化 |
| `heNormal shape fanIn rng` | `nn.init.kaiming_normal_` | N(0, sqrt(2/fanIn)) 初始化 |

驗證基準：`rand` 均值 ≈ 0.5、`randn` 樣本均值/標準差接近 0/1（大樣本容差）、
`randPerm` 是 0..n-1 的排列、同種子完全可重現、序列與直接用 `Lib.Rng` 一致。

## 第一階段：nn 改用 `Tensor.Random`（✅ 已完成）

已移除 `NN.Layers.lcg`/`randArray`（nn 不再自帶亂數）：`linearLayer` 改用
`xavierUniform`；`NN.MNIST.initModel` 改用 `uniform`（1/√fan_in 界限不變）；
`NN.Transformer.initParams` 改用 `uniform`（U[−0.1, 0.1)）；
`generate` 與 `MnistMain` 的批次抽樣改用 `Lib.Rng`（`nextFloat`/`nextBounded`）。
驗證：Demo 線性迴歸還原 y=2x+1（loss 0）、XOR 收斂（loss 4e-4）、梯度檢查 [22,44]、
`gpt` 生成正常（400 步）、`mnist mlp` 60 步/2000 筆測試準確率 0.786。

驗證基準：XOR 收斂、MNIST 子集準確率不低於改版前（±2% 內）、
同種子初始化與生成完全可重現。

## 第二階段：minibatch 訓練（✅ 已完成）

已於 `NN/Optim.lean` 實作：`splitBatches`（`randPerm` 洗牌後切成 ≤ batchSize 的索引批）、
`rowsByIdx`（依索引取列成批）、`trainStepBatch`（單批 SGD）、`fitMiniBatch`
（每 epoch 洗牌切批、逐批更新、回傳 `FitResult`：model/losses/lastLoss）。
驗證：XOR 批大小 2、1500 epoch 後 loss 由 0.27 收斂至 4e-4、預測 ≈ [0,1,1,0]、
同 seed 的 loss 歷史完全可重現。

| 項目 | PyTorch 對應 | 說明 |
|---|---|---|
| `splitBatches` | `DataLoader` 的切批 | 以 `randPerm` 洗牌後切成大小 ≤ batchSize 的索引批 |
| `trainStepBatch` | 單批訓練 | 現有 `trainStep` 本來就吃任意 [N,·]，直接重用 |
| `fitMiniBatch` | 迭代 epoch | 每 epoch 洗牌 → 逐批更新 → 回報平均 loss；回傳最終模型與 loss 歷史 |

## 第三階段：正規化與優化器補完（✅ 已完成）

已於 `NN/Layers.lean`、`NN/Optim.lean`、`NN/Adam.lean` 實作：
`dropoutMask`（inverted dropout 遮罩，保留值乘 `1/(1-pDrop)`）、
`dropoutVar`（遮罩以常數 `input` 進圖，反向經 `mul` 自動正確；推論傳全 1 遮罩即恆等）、
`sgdUpdateWd`（L2 weight decay，`sgdUpdate` 變成 `wd=0` 的特例）、
`adamParamWd`/`adamStepWd`（AdamW 的 decoupled weight decay，動量不含 wd）、
`AdamCfg` 新增 `wd` 欄位（預設 0，行為不變；`gptTrainStep` 改走 AdamW）、
`stepLR`（階梯排程 `baseLR · gamma^(step/stepSize)`）。
驗證：dropout 梯度檢查 loss=52、dL/dx=[4,0,12,16] 與手算一致；
SGD/AdamW 零梯度時參數收縮至 0.95 且動量保持 0；`stepLR(0.1,100,0.5)` 在
step 1/100/250 為 0.1/0.05/0.025；`mnist` 與 `gpt` 執行檔行為不變。

| 項目 | PyTorch 對應 | 說明 |
|---|---|---|
| `dropout` | `nn.Dropout` | 訓練時 `bernoulliMask` 乘上並縮放 `1/(1-p)`，推論恆等（遮罩以 `input` 進圖，梯度自動正確） |
| weight decay | `SGD(weight_decay)` | SGD/Adam 更新式加上 `wd * p` 項 |
| 學習率排程 | `StepLR` | 每 k 步乘衰減因子的簡單排程 |

## 里程碑

| 階段 | 內容 | 狀態 |
|---|---|---|
| ✅ 已完成 | tape 自動微分、Linear/激活/損失、SGD/Adam、小型 GPT、MNIST MLP/CNN | — |
| ✅ 第 0 階段 | `Tensor.Random`（rand/randn/uniform/bernoulliMask/randPerm/xavier/heNormal，包裝 Lib.Rng） | 完成 |
| ✅ 第一階段 | nn 移除自帶 LCG，初始化與生成改用 `Tensor.Random`/`Lib.Rng` | 完成 |
| ✅ 第二階段 | minibatch 訓練（splitBatches、trainStepBatch、fitMiniBatch + loss 歷史） | 完成 |
| ✅ 第三階段 | dropoutMask/dropoutVar、sgdUpdateWd、AdamW（adamStepWd + AdamCfg.wd）、stepLR | 完成 |
| ❌ 不做 | GPU/FFI、多頭注意力與KV快取、ONNX 匯出、混合精度 | 不做 |

（`roadmap4_ml.md` 第五階段維持不做：digits、Pipeline、核 SVM、GBDT。）
