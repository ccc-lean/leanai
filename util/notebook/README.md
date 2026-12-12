# util/notebook：兩種 notebook 模式

同一個套件、共用 web server 與渲染元件，兩種執行模型：

## 1. Streamlit 式 app（`Notebook.App`，`notebookdemo`）

寫一支 Lean 腳本，widget（slider/selectbox/…）與輸出（metric/table/
chart）排成資料頁面；使用者改 widget 時整支腳本重跑。

```bash
sh web/tls/build.sh   # 首次（Mac）
lake exe notebookdemo --port 8501
```

## 2. Colab 式 literate notebook（`Notebook.Colab`，`colabdemo`）

Markdown（含 TeX）與 Lean code cell 混寫，逐 cell 或全部執行，
輸出顯示在 cell 下方，可匯出/匯入 `.ipynb`（nbformat 4）。

```bash
sh web/tls/build.sh   # 首次（Mac）
lake build colabkernel        # 首次（常駐 kernel）
lake exe colabdemo --port 8502
lake exe colabdemo --port 8502 --file util/notebook/examples/demo.ipynb
```

功能：

- **Cell**：code（Lean）/ markdown 兩種；新增、刪除、上/下移；
  markdown 雙擊或按鈕切換編輯/預覽。
- **Markdown + TeX**：標題、粗/斜體、code span、fenced code、清單、
  連結、表格、引用、分隔線；行內 `$...$` 與區塊 `$$...$$` 以
  KaTeX（CDN，pin 0.16.11）渲染，離線時顯示原始 TeX。
- **執行（常駐 kernel）**：▶ 只執行該 cell、▶▶ 重啟 kernel 後依序
  全部執行。`colabkernel` 子行程（自寫 REPL，`Notebook/Kernel.lean`）
  在同一 environment 增量 elaboration，狀態跨 cell 保留
  （def/namespace/open），不重跑前綴。Jupyter 語意：改前面的 cell
  不自動失效後面狀態，重跑已定義的 `def` 會報 already declared，
  用「重啟 kernel」或「全部執行」回到乾淨狀態。import 集在 kernel
  啟動時決定；cell 新增 import 時自動以擴充 import 集重啟並重播
  已執行 cell（副作用 `#eval` 會再跑一次）。「中斷」/逾時（120 秒）
  殺掉 kernel，下次執行自動重啟+重播恢復。kernel 無法啟動時退回
  prefix-rerun（串接前綴 cell 跑 `lake env lean --json`）並顯示原因。
  首次使用需建置 kernel：`lake build colabkernel`（或由 colabdemo
  以 `lake exe colabkernel` 自動建置）。cell 可 `import` leanai
  任何 lib；錯誤行號為 cell 內相對行號；輸出含 `<svg>` 直接渲染。
- **.ipynb**：匯出（下載）/ 匯入（上傳）nbformat 4，含 source、
  stream/error/display_data(SVG) 輸出、execution_count，
  kernelspec 為 `lean4`；也可填伺服器端路徑儲存/開啟。
  匯出的檔案可在 Jupyter/Colab 開啟（需 Lean kernel 才能在那邊執行）。

測試：

```bash
lake env lean --run util/notebook/tests/NotebookCheck.lean  # Streamlit 模式
lake env lean --run util/notebook/tests/ColabCheck.lean     # Colab 模式
```

## 安全

colab 模式會在本機執行任意 Lean 程式碼（等同在本機跑程式）。
只綁 127.0.0.1、本機單人使用，不要把 port 對外開放。
