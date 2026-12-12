import Notebook

/-! # ColabCheck：Colab 模式單元測試（離線）
執行（leanai 根目錄）：`lake env lean --run util/notebook/tests/ColabCheck.lean`
含一次真實 cell 執行（`lake env lean --json` 子行程）。 -/

open Notebook

def contains (hay needle : String) : Bool :=
  (hay.splitOn needle).length > 1

def main : IO Unit := do
  let passedRef ← IO.mkRef 0
  let failedRef ← IO.mkRef 0
  let check : String → Bool → IO Unit := fun name ok => do
    if ok then
      passedRef.modify (· + 1); IO.println s!"PASS {name}"
    else
      failedRef.modify (· + 1); IO.println s!"FAIL {name}"

  -- cell 操作
  let doc := ColabDoc.demo
  check "demo 4 cells" (doc.cells.size == 4)
  let doc2 := doc.addAfter (some 2) .code "#eval 1"
  check "addAfter 插入位置" (doc2.cells.size == 5 && doc2.cells[2]!.source == "#eval 1")
  let doc3 := doc2.delete doc2.cells[2]!.id
  check "delete" (doc3.cells.size == 4)
  let doc4 := doc.move 2 (-1)
  check "move up" (doc4.cells[0]!.id == 2)
  let doc5 := doc.move 2 1
  check "move down" (doc5.cells[2]!.id == 2)
  check "move 邊界不動" ((doc.move 1 (-1)).cells[0]!.id == 1)

  -- markdown + TeX 渲染
  let html := renderMarkdownTex
    "# 標題\n\n行內 $x^2$ 與 **粗** *斜* `code` [連結](https://example.com)\n\n$$\\frac{a}{b}$$\n\n- 甲\n- 乙\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```lean\n#eval 1\n```"
  check "md h1" (contains html "<h1>標題</h1>")
  check "md 行內 TeX" (contains html "math inline" && contains html "\\(x^2\\)")
  check "md 區塊 TeX" (contains html "math display" && contains html "\\frac{a}{b}")
  check "md 粗斜 code 連結"
    (contains html "<strong>粗</strong>" && contains html "<em>斜</em>" &&
     contains html "<code>code</code>" &&
     contains html "<a href=\"https://example.com\">連結</a>")
  check "md 清單" (contains html "<li>甲</li>" && contains html "<li>乙</li>")
  check "md 表格" (contains html "<th>a</th>" && contains html "<td>2</td>")
  check "md fenced code" (contains html "nb-code" && contains html "#eval 1")
  check "md 跳脫" (contains (renderMarkdownTex "a < b & c") "&lt;")

  -- ipynb round-trip
  let docOut : ColabDoc := { doc with cells := doc.cells.map fun c =>
    if c.id == 2 then { c with outText := "144\n", execCount := some 3 }
    else if c.id == 4 then { c with errText := "2 行：unknown\n" }
    else c }
  let ipynb := exportIpynb docOut
  check "ipynb nbformat" (contains ipynb "\"nbformat\": 4")
  check "ipynb kernelspec lean4" (contains ipynb "\"name\": \"lean4\"")
  match importIpynb ipynb with
  | .error e => check s!"ipynb round-trip 解析（{e}）" false
  | .ok back =>
    check "ipynb round-trip cell 數" (back.cells.size == 4)
    check "ipynb round-trip source"
      (back.cells[0]!.source == doc.cells[0]!.source &&
       back.cells[1]!.source == doc.cells[1]!.source)
    check "ipynb round-trip 輸出"
      (contains back.cells[1]!.outText "144" &&
       back.cells[1]!.execCount == some 3)
    check "ipynb round-trip 錯誤" (contains back.cells[3]!.errText "unknown")
    check "ipynb round-trip 種類"
      (back.cells[0]!.kind == .markdown && back.cells[1]!.kind == .code)

  -- assemble：import hoist + 行號映射
  let docA : ColabDoc := { cells := #[({ id := 1, kind := .code, source := "import Data.DataFrame\ndef x := 1" } : ColabCell), ({ id := 2, kind := .markdown, source := "說明" } : ColabCell), ({ id := 3, kind := .code, source := "import Data.DataFrame\n#eval x" } : ColabCell)], nextId := 4 }
  let a := assemble docA 2
  check "assemble import 去重 hoist"
    ((a.text.splitOn "import Data.DataFrame").length == 2 &&
     a.text.startsWith "import Data.DataFrame")
  check "assemble marker" (contains a.text "%%COLAB_CELL_3%%")
  let loc := a.ranges[1]!
  check "locateLine" (locateLine a loc.2.1 == some (3, 1))

  -- parseLeanJson 分配
  let fake := "{\"data\":\"%%COLAB_CELL_1%%\\n\",\"pos\":{\"line\":2,\"column\":0},\"severity\":\"information\"}\n" ++
    "{\"data\":\"42\",\"pos\":{\"line\":3,\"column\":0},\"severity\":\"information\"}\n" ++
    "{\"data\":\"type mismatch\",\"pos\":{\"line\":3,\"column\":5},\"severity\":\"error\"}"
  let rr := parseLeanJson a fake
  check "parseLeanJson 輸出分配"
    ((rr.outputs.find? (·.1 == 1)).map (·.2) == some "42\n")
  check "parseLeanJson 錯誤相對行號"
    ((rr.errors.find? (·.1 == 1)).map (·.2) == some "1 行：type mismatch\n")

  -- 真實執行：def + #eval、錯誤 cell、leanai import
  let docRun : ColabDoc := { cells := #[({ id := 1, kind := .code, source := "def triple (n : Nat) : Nat := 3 * n" } : ColabCell), ({ id := 2, kind := .code, source := "#eval triple 14" } : ColabCell), ({ id := 3, kind := .code, source := "example : Nat := \"oops\"" } : ColabCell)], nextId := 4 }
  let ran ← runCells docRun 2 "."
  check "run #eval 輸出" (contains ran.cells[1]!.outText "42")
  check "run 錯誤映射 cell" (contains ran.cells[2]!.errText "1 行")
  check "run execCount" (ran.cells[1]!.execCount == some 1)
  let docImp : ColabDoc := { cells := #[({ id := 1, kind := .code, source := "import Data.DataFrame\n#eval (Data.DataFrame.parseCSV \"a\\n1\\n2\").toOption.map (·.nrows)" } : ColabCell)], nextId := 2 }
  let ranImp ← runCells docImp 0 "."
  check "run import leanai lib" (contains ranImp.cells[0]!.outText "some 2")

  -- 頁面渲染含 KaTeX 與 toolbar
  let page := renderColabPage doc "x.ipynb"
  check "page KaTeX CDN" (contains page "katex@0.16.11")
  check "page 匯出按鈕" (contains page "/export.ipynb")
  check "page cell textarea" (contains page "name=\"src_2\"")
  check "page scroll save on submit"
    (contains page "colabSaveScroll" && contains page "sessionStorage")
  check "page scroll restore on load" (contains page "colabRestoreScroll()")


  -- 常駐 kernel：狀態保留、錯誤隔離、import 擴充重播、restart、interrupt、timeout
  let session ← KernelSession.create "."
  let k1 ← session.execCell "def kfoo : Nat := 41\n#eval kfoo + 1"
  check "kernel exec def+#eval"
    (match k1 with | .ok r => r.ok && contains r.outText "42" | .error _ => false)
  let k2 ← session.execCell "#eval kfoo * 2"
  check "kernel 跨 cell 狀態（不重跑前綴）"
    (match k2 with | .ok r => r.ok && contains r.outText "82" | .error _ => false)
  let k3 ← session.execCell "example : Nat := \"oops\""
  check "kernel 錯誤 cell 相對行號"
    (match k3 with | .ok r => !r.ok && contains r.errText "1 行" | .error _ => false)
  let k4 ← session.execCell "#eval kfoo + 100"
  check "kernel 錯誤後狀態未污染"
    (match k4 with | .ok r => r.ok && contains r.outText "141" | .error _ => false)
  let k5 ← session.execCell
    "import Data.DataFrame\n#eval (Data.DataFrame.parseCSV \"a\\n1\\n2\").toOption.map (·.nrows)"
  check "kernel 中途 import（重啟+重播）"
    (match k5 with | .ok r => r.ok && contains r.outText "some 2" | .error _ => false)
  let k6 ← session.execCell "#eval kfoo"
  check "kernel import 重播後狀態仍在"
    (match k6 with | .ok r => r.ok && contains r.outText "41" | .error _ => false)
  session.interrupt
  let k7 ← session.execCell "#eval kfoo + 1"
  check "kernel interrupt 後自動恢復"
    (match k7 with | .ok r => r.ok && contains r.outText "42" | .error _ => false)
  let k8 ← session.execCell "#eval IO.sleep 3000" 1
  check "kernel timeout 中斷"
    (match k8 with | .ok r => r.timedOut | .error _ => false)
  let k9 ← session.execCell "#eval kfoo"
  check "kernel timeout 後恢復"
    (match k9 with | .ok r => r.ok && contains r.outText "41" | .error _ => false)
  let _ ← session.restart #["Init"]
  let k10 ← session.execCell "#eval kfoo"
  check "kernel restart 狀態清空"
    (match k10 with | .ok r => !r.ok && contains r.errText "kfoo" | .error _ => false)

  -- 文件層級：runCellKernel / runAllKernel
  let session2 ← KernelSession.create "."
  let (docK, _) ← runAllKernel session2 docRun "."
  check "runAllKernel 輸出" (contains docK.cells[1]!.outText "42")
  check "runAllKernel 錯誤映射" (contains docK.cells[2]!.errText "1 行")
  check "runAllKernel execCount 遞增"
    (docK.cells[0]!.execCount == some 1 && docK.cells[1]!.execCount == some 2)
  let pageK := renderColabPage doc "x.ipynb" "" "kernel：運行中"
  session.shutdown
  session2.shutdown
  check "page kernel 按鈕與狀態"
    (contains pageK "重啟 kernel" && contains pageK "中斷" &&
     contains pageK "kernel：運行中")

  -- 互動圖輸出（roadmap8 #6）：標記區塊原樣嵌入、周圍文字跳脫、ipynb text/html
  let chartBlock := "<!--rplot-i:start--><div class=\"rplot-i\">CHART</div><!--rplot-i:end-->"
  check "extractRplotHtml"
    (match extractRplotHtml ("前 <b>\n" ++ chartBlock ++ "\n後") with
     | some (b, blk, a) => contains b "前" && blk == chartBlock && contains a "後"
     | none => false)
  let cellChart : ColabCell := { id := 1, kind := .code, source := "#eval chart", outText := ("結果 <b>如下</b>\n" ++ chartBlock ++ "\n" ++ chartBlock) }
  let docChart : ColabDoc := { cells := #[cellChart], nextId := 2 }
  let pageChart := renderColabPage docChart "x.ipynb"
  check "colab 頁面嵌入兩張互動圖且文字跳脫"
    ((pageChart.splitOn "CHART").length == 3 &&
     contains pageChart "結果 &lt;b&gt;如下&lt;/b&gt;")
  let ipynbChart := exportIpynb docChart
  check "ipynb 互動圖以 text/html display_data 匯出"
    (contains ipynbChart "text/html" && contains ipynbChart "rplot-i:start" &&
     contains ipynbChart "<interactive plot>")
  match importIpynb ipynbChart with
  | .ok back =>
    check "ipynb 互動圖匯入保留標記"
      (contains back.cells[0]!.outText "rplot-i:start")
  | .error _ => check "ipynb 互動圖匯入" false

  let passed ← passedRef.get
  let failed ← failedRef.get
  IO.println s!"{passed}/{passed + failed} checks passed"
  if failed > 0 then IO.Process.exit 1
