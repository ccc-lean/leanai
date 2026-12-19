# docsite：套件 registry + 文件網站產生器

roadmap8 #10（D10「清單即文件」）。單檔 Lean 程式
（`DocSiteMain.lean`，只用 core Lean + `Lean.Data.Json`，不 import leanai
任何 lib，建置約數秒）。

## 用法（儲存庫根目錄）

```bash
lake build docsite
./.lake/build/bin/docsite           # 重新產生 doc/registry.json + doc/site/
./.lake/build/bin/docsite --check   # 驗證既有 registry.json 與站台連結（CI 用）
./.lake/build/bin/docsite --out DIR # 站台輸出到 DIR
sh doc/tools/check.sh               # 建置 + 檢查 + 頁數/搜尋索引/search.js 語法
```

## Registry（清單即文件）

`doc/registry.json`（進 git）由產生器從 `lakefile.lean` 的 `lean_lib`
宣告產生：每個套件的 name、path（srcDir）、entry module、version
（package version）、description（套件 README 首段，無 README 者用
產生器內建 fallback）、deps（掃描 entry module 與 `srcDir/<Lib>/` 的
import 推導）。

驗證（`--check` 與一般模式皆跑）：registry 與 lakefile 的套件集合/
path/entry/version 一致、每個 path 與 entry module 檔案存在、deps
全部能在 registry 中解析、description 非空。新增/改名 `lean_lib`
後重跑 `docsite` 更新清單，否則 `--check` 會失敗提醒。

安裝方式（registry 頁與 JSON 皆有）：

```lean
-- 你的 lakefile.lean
require leanai from git "https://github.com/ccc-lean/leanai"
```

## 文件站

輸出 `doc/site/`（**gitignored**，不進 git）：

- 首頁：`doc/tutorial/README.md` + 套件一覽表
- 教學：`doc/tutorial/*.md`（22 章 + 附錄）與 `doc/tutorial/*.ipynb`
  （colab 撰寫的文件直接放這裡，cell 與輸出會渲染成頁面；
  輸出中的 `<script>` 會被移除，只留靜態 fallback）
- 套件：各套件 README 一頁；無 README 或共用目錄（DE/GR/NM/QM）
  產生 stub 頁（說明/import/相依/GitHub 連結）
- Notebook：`util/notebook/examples/demo.ipynb`
- 設計文件：`doc/md/*.md`（roadmap/design）
- Registry 頁：安裝說明 + 全套件表
- 全文搜尋：`search-index.json` + `assets/search-index.js`
  （vanilla JS，file:// 也能用）；側邊欄導覽；KaTeX 0.16.11 CDN
  渲染 `$…$`/`$$…$$`（離線時公式以原文顯示）
- `.nojekyll` 已產生，GitHub Pages 直接可用

站內連結全部檢查（相對連結必須指向已產生檔案；指向 repo 其他檔案的
markdown 連結改寫為 GitHub blob URL）。

## 部署 GitHub Pages

複製 `doc/github-pages.yml.example` 到 `.github/workflows/pages.yml`，
repo Settings → Pages → Source 選「GitHub Actions」。CI 只建置
`docsite`（不需要原生後端），跑 `--check` 後上傳 `doc/site`。

注意：既有 `doc/website/` 是手寫的專案首頁（已部署於
ccc-lean.github.io/leanai），與本文件站是兩個站；要合併時把
workflow 的 artifact 路徑與 Pages 設定對齊即可，產生器不動它。

## 限制

- Markdown 是子集：標題/段落/清單（巢狀以縮排呈現）/表格/引言/
  程式碼（Lean 基本高亮）/連結/粗斜體/圖片；無 footnote、
  reference-style 連結、HTML 區塊原樣輸出（會跳脫）
- deps 為 import 掃描推導（entry + 套件子目錄），非 Lake 解析結果
- 搜尋為子字串比對（標題+內文前 4000 字），無中文分詞/排名
- ipynb 輸出支援 text/html（去 script）、image/png、text/plain、stream
