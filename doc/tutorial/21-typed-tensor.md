# 第 21 章：形狀型別 Tensor（`sci/tensor/Tensor/Typed.lean`）

> **對應 Python 套件**：沒有直接對應——這是 Lean 才能做的事。
> NumPy/PyTorch 的形狀是執行期資料，接錯維度要跑到那一行才爆
> `shape mismatch`；leanai 的 `STensor` 把形狀寫進**型別**，
> `Mat 784 128 Float` 與 `Mat 256 10 Float` 相乘是**編譯錯誤**，
> 程式根本產不出來。
>
> **學完能做什麼**：用 `Vec n`/`Mat m n` 寫形狀安全的張量程式；
> batch/序列長用型別變數量化、執行期值在邊界打包；
> 形狀版 MLP/GPT（autograd 包裝 `SVar`）與動態版數值逐位元一致。

> **建置**：`Tensor.Typed` 已接進 `sci/tensor/Tensor.lean`，
> `lake build Tensor` 後 `import Tensor`（或只 `import Tensor.Typed`；
> `mat!`/`badd!` 字面值與漂亮錯誤訊息在 `Tensor.Typed.Elab`，
> 需另外 import）。測試在 `sci/tensor/tests/TypedCheck.lean`
> （編譯期 `#test` + `#guard_msgs` 負向測試 + 30 項執行期對照），
> 範例在 `sci/tensor/examples/TypedDemo.lean`：
>
> ```bash
> lake build Tensor
> lake env lean --run sci/tensor/tests/TypedCheck.lean
> lake env lean --run sci/tensor/examples/TypedDemo.lean
> ```

## 核心概念：形狀是型別的一部分

直覺：[第 1 章](01-tensor.md)的 `NDArray` 形狀存在資料裡
（`shape : Array Nat`），運算失敗回 `Except.error`；
`STensor (s : List Nat) α` 把形狀 `s` 提升到型別參數，
底層仍是同一個 `NDArray`，外加兩個證明欄位
（`shape_eq`、`valid`，執行期抹除，零成本）：

```lean
structure STensor (s : List Nat) (α : Type) where
  val : NDArray α
  shape_eq : val.shape = s.toArray
  valid : val.data.size = STensor.prod s

abbrev Vec (n : Nat) (α : Type) := STensor [n] α
abbrev Mat (m n : Nat) (α : Type) := STensor [m, n] α
abbrev Scalar (α : Type) := STensor [] α
```

日常用 `Vec`/`Mat`/`Scalar` 別名；三維以上直接寫
`STensor [b, t, d] Float`。運算的型別簽名就是規格：
`matmul : Mat m k α → Mat k n α → Mat m n α`，
內維度 `k` 對不起來，型別檢查器直接拒絕。

**所有運算都由構造證明**：data 以目標形狀的元素數建立
（`Array.ofFn`）或由既有 data 映射，`valid` 證明免費——
連 matmul 與 det/inv/solve 都不需要 unchecked 包裝。
本模組**無自訂 axiom、無 sorry**（`#print axioms` 只有
Lean 標準三公理子集）。唯一信任邊界是 `ofNDArray!`
（形狀不符 `panic!`，執行期 assert 語意）。
數值運算順序刻意與 NDArray 版一致，同輸入逐位元相同。

## 21.1 建立與基本運算

```lean
import Tensor.Typed
import Tensor.Typed.Elab
open Tensor

def main : IO Unit := do
  let a : Mat 2 3 Float := mat![[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]]
  let b : Mat 3 2 Float := mat![[7.0, 8.0], [9.0, 10.0], [11.0, 12.0]]
  IO.println s!"a =\n{a.val}"
  IO.println s!"a * b =\n{(a.matmul b).val}"
```

預期輸出（實際執行結果，節錄自 TypedDemo）：

```
a =
[1.000000, 2.000000, 3.000000]
[4.000000, 5.000000, 6.000000]
a * b =
[58.000000, 64.000000]
[139.000000, 154.000000]
```

`mat![[...], [...]]` 是矩陣字面值（各列等長在 elaboration 期檢查）。
其他建立方式：`STensor.zeros [m, n]`、`ones`、`eye n`、`arange n`、
`linspace`、`rand/randn`（帶 `Lib.Rng` 種子）、`xavierUniform`、
`heNormal`、`Vec.ofList [1.0, 2.0]`（長度進型別）、
`Mat.ofList2D`（執行期列長，回 existential 打包）。
逐元素運算有 `+ - * /` 與 unary 負號 instance（同形狀），
以及 `map`、`relu/sigmoid/tanh/exp/log/...`、`scale`、`addScalar`。

## 21.2 Broadcast 分層

NumPy 的 broadcast 規則（尾端對齊、1 可擴展）型別化後
證明義務很重，所以分兩層：

- **特化層（零證明）**：nn 最常見的形狀直接給專用函數——
  `addBias : Mat m n → Vec n → Mat m n`（每列加同一 bias）、
  `addCol`（每欄）、`mulBias`、`addScalar` 等。
- **通用層**：`badd a b` 帶證明義務
  `h : bcast s t = some u`，字面形狀由 `rfl` 自動解；
  `badd! a b` 是 elaborator 版，形狀不相容給自訂錯誤訊息。

```lean
  -- 專用層：addBias
  IO.println s!"a + bias = {(a.addBias (Vec.ofList [100.0, 200.0, 300.0])).val.data}"
  -- 通用層：badd!（[2,3] 與 [2,1] broadcast）
  let col : Mat 2 1 Float := mat![[1000.0], [2000.0]]
  IO.println s!"badd! a col = {(badd! a col).val.data}"
  IO.println s!"a + 1 = {(a.addScalar 1.0).val.data}"
```

預期輸出（實際執行結果）：

```
a + bias = #[101.000000, 202.000000, 303.000000, 104.000000, 205.000000, 306.000000]
badd! a col = #[1001.000000, 1002.000000, 1003.000000, 2004.000000, 2005.000000, 2006.000000]
a + 1 = #[2.000000, 3.000000, 4.000000, 5.000000, 6.000000, 7.000000]
```

## 21.3 故意寫錯：編譯期就擋下

這是本章的重點。把 784 維輸入接到 256 維權重
（NumPy 要跑到那一行才 `ValueError`）：

```lean
def bad1 : Mat 32 10 Float :=
  (STensor.zeros [32, 784] : Mat 32 784 Float).matmul
    (STensor.zeros [256, 10] : Mat 256 10 Float)
```

編譯錯誤（實際訊息；delaborator 讓兩邊都顯示成 `Mat` 形式）：

```
error: Application type mismatch: The argument
  STensor.zeros [256, 10]
has type
  Tensor.Mat 256 10 Float
but is expected to have type
  Mat 784 10 Float
in the application
  (STensor.zeros [32, 784]).matmul (STensor.zeros [256, 10])
```

broadcast 不相容與 reshape 元素數不符同樣在編譯期：

```lean
def bad2 := badd! (STensor.zeros [3, 4] : Mat 3 4 Float)
                  (STensor.zeros [5, 4] : Mat 5 4 Float)
-- error: badd!: broadcast 不相容：[3, 4] 與 [5, 4]（尾端對齊後某軸既不相等也非 1）

def bad3 : Mat 3 5 Float := (STensor.zeros [2, 6] : Mat 2 6 Float).reshape [3, 5]
-- error: Tactic `decide` proved that the proposition
--   STensor.prod [2, 6] = STensor.prod [3, 5] is false
```

`reshape` 的證明義務是元素數相等，字面形狀由 `decide`
自動證或證偽。這些負向案例在測試裡用 `#guard_msgs` 鎖定訊息，
訊息變了測試就紅。

## 21.4 動態維度：型別變數 + existential 打包

batch 與序列長執行期才知道，怎麼辦？分兩招：

**函數內量化**：把 batch 寫成型別變數，函數對任意 batch 成立，
零證明——這是 MLP/attention 的標準寫法：

```lean
/-- 兩層 MLP 前向：任意 batch b，784→128→10 在型別上串接。 -/
def mlpForward {b : Nat}
    (w1 : Mat 784 128 Float) (b1 : Vec 128 Float)
    (w2 : Mat 128 10 Float) (b2 : Vec 10 Float)
    (x : Mat b 784 Float) : Mat b 10 Float :=
  ((x.matmul w1).addBias b1).relu.matmul w2 |>.addBias b2

/-- 單頭注意力：Mat t d → Mat t d，序列長 t 為型別變數。 -/
def attention {t d : Nat} (x : Mat t d Float)
    (wq wk wv wo : Mat d d Float) : Mat t d Float :=
  let q := x.matmul wq
  let k := x.matmul wk
  let v := x.matmul wv
  let scores := (q.matmul k.transpose).scale (1.0 / Float.sqrt d.toFloat)
  (STensor.softmaxRows scores).matmul v |>.matmul wo
```

**邊界打包**：檔案讀進來的 `NDArray` 形狀未知，
在邊界 checked 檢查一次（`STensor.ofNDArray`），
之後把執行期 batch 以 existential `Σ b, Mat b 10 Float` 打包帶走。
TypedDemo 實際輸出：

```
=== MLP 前向（784→128→10，batch=4） ===
logits shape = #[4, 10]（型別保證 [4, 10]）
softmax 後每列和 = #[1.000000, 1.000000, 1.000000, 1.000000]

=== 注意力（t=6, d=8） ===
attention shape = #[6, 8]

=== existential：執行期 batch 打包 ===
打包 batch=3，logits shape=#[3, 10]

=== reshape / concat / split ===
[2,6] reshape [3,4] shape = #[3, 4]
concatRows shape = #[3, 3]，split 回 #[2, 3]
```

其他形狀操作：`transpose`、`transposeLast2`（批次轉置）、
`bmatmul`、`flatten`、`squeeze/unsqueeze`、`concatRows/Cols`、
`splitRows/Cols`、`stackRows`、`repeatRows/Cols`；
reduction：`sumRows/sumCols`、`meanRows`、`varRows`、
`argmaxRows`、通用 `sumAxis/meanAxis`；索引：`get i j`
（`Fin` 索引，型別保證不越界）、`row/col`、`sliceRows`、
`gatherRows`、`embedding`、`oneHot`、`causalMask`；
nn 塊：`softmaxRows`、`logSoftmaxRows`、`layerNorm`、`crossEntropy`。

## 21.5 autograd 版：SVar 與形狀版 MLP/GPT

訓練需要 autograd。設計採「路線甲」：`SVar s` 包裝既有
`NN.Var`（[第 5 章](05-nn.md)），tape 不動；每個 SVar 運算
先以型別驗形狀、再呼叫既有 NN 運算、結果 checked 包裝
（底層若有 bug 形狀不符，回 `Except.error` 而非默默通過）。
形狀版模型在 `ai/nn/examples/TypedModels.lean`
（尚未接進 `NN.lean`，需手動編譯，見下）：

```lean
structure MLP (i h o : Nat) where
  l1 : Linear i h
  l2 : Linear h o

def MLP.forward {b : Nat} (m : MLP i h o) (x : SVar [b, i]) :
    M (SVar [b, o]) := do
  let y ← m.l1.forward x
  let y ← SVar.relu y
  m.l2.forward y
```

`Linear i o` 的權重是 `Mat i o`、bias 是 `Vec o`，
接錯層在編譯期就擋下。`GPTParams v d ctx h` 把 12 個參數的
形狀寫進結構欄位，取代動態版 `paramShapes` 的順序註解；
`gptLogits` 的序列長進型別、ctx 上界是 `omega` 證明義務。

驗證（實際執行結果）：形狀版 MLP/GPT 與動態版同參數同輸入
**逐位元一致**（GPT logits max diff = 0.000000），
XOR 訓練 200 步 loss 0.361 → 0.125：

```bash
lake env lean --root=ai/nn -o /tmp/typednn/examples/TypedModels.olean \
  ai/nn/examples/TypedModels.lean   # 先 mkdir -p /tmp/typednn/examples
LEAN_PATH=/tmp/typednn:$(lake env printenv LEAN_PATH) \
  lean --run ai/nn/tests/TypedCheck.lean
# PASS  MLP 形狀版 vs 動態版逐位元
# PASS  GPT 形狀版 vs 動態版 logits 逐位元
# 9/9 checks passed
```

誠實限制：通用 broadcast 的符號形狀需手證
`bcast s t = some u`（`badd!` 只對字面形狀給自訂訊息）；
`Vec.get`/`Mat.get` 受 abbrev 限制，入口是 `a.get i j`/`a.getVec i`；
任意 rank `permute` 未做（有 `transpose`/`transposeLast2`）；
irnn 不整合（其 Tensor 是另一套型別）；SVar 每運算一次
checked 形狀驗證（O(rank)，可忽略），autograd 本身仍是動態 tape。

## 常用 API 表

| 用途 | API | 說明 |
|---|---|---|
| 型別 | `STensor s α`、`Vec n α`、`Mat m n α`、`Scalar α` | 形狀進型別，證明欄位抹除 |
| 建立 | `STensor.zeros/ones [m,n]`、`eye n`、`arange`、`linspace`、`rand/randn`、`xavierUniform/heNormal` | 隨機帶種子 |
| 字面值 | `mat![[1,2],[3,4]]`（需 `Tensor.Typed.Elab`）、`Vec.ofList`、`Mat.ofList2D` | 列等長編譯期檢查 |
| 逐元素 | `+ - * /`、`.map`、`.relu/.sigmoid/.tanh/.exp/...`、`.scale`、`.addScalar` | 同形狀 |
| Broadcast | `.addBias/.addCol/.mulBias`（特化）、`badd`/`badd!`（通用） | 通用版帶證明義務 |
| 線性代數 | `.matmul`、`.matvec`、`.dot`、`.transpose`、`.bmatmul`、`det/inv/solve`（`Option`） | 內維度型別保證 |
| 形狀操作 | `.reshape [..]`、`.flatten`、`.concatRows/Cols`、`.splitRows/Cols`、`squeeze/unsqueeze` | reshape 元素數 `decide` 證 |
| Reduction | `.sumRows/.sumCols`、`.meanRows`、`.argmaxRows`、`.sumAxis` | |
| 索引 | `a.get i j`、`a.getVec i`、`.row/.col`、`.sliceRows`、`.embedding`、`.oneHot` | `Fin` 索引不越界 |
| nn 塊 | `STensor.softmaxRows`、`logSoftmaxRows`、`layerNorm`、`crossEntropy` | |
| 邊界 | `STensor.ofNDArray s a : Option _`、`ofNDArray!`（panic）、`pack`、`a.toNDArray` | checked 一次後型別保證 |
| autograd | `NN.SVar s`、`NN.Linear i o`、`NN.MLP i h o`、`NN.GPTParams v d ctx h` | 在 `ai/nn/examples/TypedModels.lean` |

## 練習

1. **接錯一層**：把 `mlpForward` 的 `w2` 改成 `Mat 256 10`，
   看編譯錯誤訊息指出哪裡對不起來；再改回來。
   提示：錯誤會顯示期望 `Mat 128 10`。
2. **任意 batch**：用同一個 `mlpForward` 分別餵 batch=1 與
   batch=16 的輸入，確認都不用改程式。
   提示：`STensor.randn [b, 784] 0 1 rng`。
3. **邊界打包**：造一個形狀 `[5, 100]` 的 NDArray，
   用 `ofNDArray [5, 784]` 檢查，觀察回 `none`；
   再用 `pack` 打包任意形狀並印出 `Σ` 的第一分量。
   提示：`match` 解構 `⟨s, t⟩`。

## 下一步

- 上一章：[20-llm.md](20-llm.md)
- 回到動態版對照：[01-tensor.md](01-tensor.md)、[05-nn.md](05-nn.md)
- 總覽：[README.md](README.md)；速查：[appendix-cheatsheet.md](appendix-cheatsheet.md)
