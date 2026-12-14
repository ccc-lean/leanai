# 《Lean 語言入門》——用 leanai 互動環境學會 Lean

一本以**可執行程式碼**貫穿的 Lean 4 入門書：從零開始，
一路學到函數、遞迴、自訂型別、型別類別、Monad、IO，最後敲開
證明的大門。全部範例都經過實際執行驗證。

## 怎麼讀這本書

| 章 | 形式 | 讀法 |
|---|---|---|
| 第 1 章 | [01-cli.md](01-cli.md) | 用交談式 REPL `leanrepl` 逐行輸入 |
| 第 2–12 章 | 本目錄下各 `.md` + [code/](code/) 對應 `.lean` | 讀 md，然後執行 `lake env lean doc/book/code/NN-xxx.lean` 看完整輸出 |
| 每章皆有 | [notebook/](notebook/) 對應 `.ipynb` | 瀏覽器 notebook：逐 cell 執行、狀態跨 cell 保留 |

**三種學習環境**（可任選、可混用——同一份範例三處都有）：

```bash
# ① 第 1 章：交談式環境（終端機）
lake build leanrepl
.lake/build/bin/leanrepl

# ② 第 2 章起：直接執行程式檔（在 leanai 根目錄下）
lake env lean doc/book/code/02-types.lean

# ③ notebook：瀏覽器中的 Colab 式環境（每章一個 .ipynb）
lake build colabkernel colabdemo
lake exe colabdemo --port 8502 --file doc/book/notebook/02-types.ipynb
```

notebook 模式的賣點：**改完 cell 立刻 ▶ 執行**、輸出顯示在 cell 下方、
`def`/`namespace` 狀態跨 cell 保留（Jupyter 語意）；markdown cell 附加
說明與 TeX。首次使用需先建置常駐 kernel（`lake build colabkernel`）。

`#eval` 會把結果印在終端機／cell 下方——**每一段程式都建議真的跑一次**。

## 目錄

| 章 | 檔案 | notebook | 主題 | 關鍵字 |
|---|---|---|---|---|
| 1 | [01-cli.md](01-cli.md) | [01-cli.ipynb](notebook/01-cli.ipynb) | REPL 入門與基礎語法 | leanrepl、#eval、#check、函數、遞迴、structure |
| 2 | [02-types.md](02-types.md) | [02-types.ipynb](notebook/02-types.ipynb) | 型別系統 | Nat/Int/Float、Option、Type/Prop、宇宙 |
| 3 | [03-functions.md](03-functions.md) | [03-functions.ipynb](notebook/03-functions.ipynb) | 函數 | currying、泛型、map/filter/foldl、管線 |
| 4 | [04-recursion.md](04-recursion.md) | [04-recursion.ipynb](notebook/04-recursion.ipynb) | 模式匹配與遞迴 | 多分支、mutual、quick sort、fuel |
| 5 | [05-data.md](05-data.md) | [05-data.ipynb](notebook/05-data.ipynb) | 內建資料結構 | List、Array、Except、String、HashMap |
| 6 | [06-do.md](06-do.md) | [06-do.ipynb](notebook/06-do.ipynb) | do 記法 | let mut、for/while、break/continue、gcd |
| 7 | [07-custom-types.md](07-custom-types.md) | [07-custom-types.ipynb](notebook/07-custom-types.ipynb) | 自訂型別 | structure、inductive、二元樹、deriving、namespace |
| 8 | [08-classes.md](08-classes.md) | [08-classes.ipynb](notebook/08-classes.ipynb) | 型別類別 | class/instance、運算子重載、ToString、Functor |
| 9 | [09-monads.md](09-monads.md) | [09-monads.ipynb](notebook/09-monads.ipynb) | Monad | pure/bind、Option/Except、StateT、do 的本質 |
| 10 | [10-io.md](10-io.md) | [10-io.ipynb](notebook/10-io.ipynb) | IO | 檔案讀寫、try/catch、main、字數統計工具 |
| 11 | [11-proofs.md](11-proofs.md) | [11-proofs.ipynb](notebook/11-proofs.ipynb) | 證明入門 | rfl、simp、omega、induction、型別即規格 |
| 12 | [12-next.md](12-next.md) | [12-next.ipynb](notebook/12-next.ipynb) | 終章：生態與實戰 | lake 專案、leanai 實戰、學習路線圖 |

## 可執行程式碼

所有章節的完整程式碼都在 [`code/`](code/)，每支檔案獨立可執行：

```text
code/
├── 02-types.lean          型別系統
├── 03-functions.lean      函數
├── 04-recursion.lean      模式匹配與遞迴
├── 05-data.lean           內建資料結構（import Std.Data.HashMap）
├── 06-do.lean             do 記法
├── 07-custom-types.lean   自訂型別（import Std.Data.HashMap）
├── 08-classes.lean        型別類別
├── 09-monads.lean         Monad
├── 10-io.lean             IO（附 main，可用 --run 當 CLI 跑）
├── 11-proofs.lean         證明入門
└── 12-next.lean           終章（import Tensor、Ct，需先 lake build）
```

批次執行全部章節：

```bash
lake build Tensor Ct   # 第 12 章需要
for f in doc/book/code/*.lean; do echo "=== $f ==="; lake env lean "$f" 2>&1; done
```

## notebook 環境

[`notebook/`](notebook/) 下每章一個 `.ipynb`（nbformat 4，kernelspec `lean4`）：
markdown 說明 cell + 可執行的 Lean code cell，內容與該章 `.md`／`.lean` 對應。
以 colab 式 web 介面開啟：

```bash
sh web/framework/tls/build.sh   # 僅首次（需要 cargo）
lake build colabkernel colabdemo
lake exe colabdemo --port 8502 --file doc/book/notebook/02-types.ipynb
# 瀏覽器開 http://localhost:8502
```

- cell ▶ 單獨執行；▶▶ 重啟 kernel 後依序全部執行
- 匯入的 `.ipynb` 也可匯出回 Jupyter/Colab（需 Lean kernel 才能在該處執行）
- 第 12 章的 notebook 會 `import Tensor`、`import Ct`，需先 `lake build Tensor Ct`

## 這本書怎麼教 Lean

- **每段程式碼都跑過**：文中輸出即真實執行結果
- **語言本身優先**：只依賴 Lean 內建（Init、Std），不看任何框架也能學
- **命令式與函式並重**：do/for/while 與遞迴/map/foldl 並行教學
- **證明是常態**：最後一章不是「附加品」，而是 Lean 的本質
- **與 leanai 銜接**：學完語言，第 12 章無縫接上 leanai 各模組與
  [doc/tutorial/](../../tutorial/) 實戰系列

## 前置需求

- 已建置 leanai（見 [入門教學](../../tutorial/00-getting-started.md)）
- 終端機基本操作

## 授權與回饋

本書隨 leanai 專案發布（見根目錄 LICENSE）。
發現錯誤請開 issue；`leanrepl` 的實作在 `util/cli/Cli/`，
歡迎直接閱讀原始碼——你已經有足夠的語言能力了。
