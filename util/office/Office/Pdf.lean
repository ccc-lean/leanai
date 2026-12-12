import Lib.Zlib

/-! # Pdf：從零產生的 PDF 文件

對齊 Python reportlab 的核心子集：多頁文件、文字（內建 Helvetica /
Helvetica-Bold）、線條/矩形、表格、長條圖/折線圖（直接以 PDF 向量
運算子繪製，不經 SVG 轉換）、JPEG 圖片嵌入（DCTDecode 直通）。

座標系：**左上原點、y 向下**（同螢幕座標），單位為 point
（1/72 英吋）。文字的 y 是 baseline。內部轉換為 PDF 的左下原點。

限制（誠實版）：

- **不支援 CJK**：內建字型只有 Helvetica（WinAnsi 編碼），
  中日韓字元會被替換成 `?`。要印中文需嵌入字型子集化，
  本模組未實作。WinAnsi 可表示的拉丁字元與常用標點
  （‘’“”–—•€™ 等）有對映。
- 文字寬度以 Helvetica AFM 寬度表估算（粗體共用同一表，略有誤差）。
- 內容串流以 FlateDecode 壓縮（`Lib.Zlib.zlibCompress`）。
- JPEG 僅支援 baseline/progressive 的 SOF0/SOF1/SOF2 尺寸解析；
  CMYK JPEG 的 Adobe 標記反轉未處理。 -/

namespace Office.Pdf

/-- RGB 顏色（0..1）。 -/
abbrev Color := Float × Float × Float

def black : Color := (0, 0, 0)
def white : Color := (1, 1, 1)
def gray (g : Float) : Color := (g, g, g)
def rgb (r g b : Float) : Color := (r, g, b)

/-- 繪圖指令（左上原點座標）。 -/
inductive Cmd
  /-- 文字：x、baseline y、字級、粗體、顏色、內容。 -/
  | text (x y size : Float) (bold : Bool) (color : Color) (s : String)
  /-- 線段：起訖點、線寬、顏色。 -/
  | line (x1 y1 x2 y2 width : Float) (color : Color)
  /-- 矩形：左上、寬高、填色（none 不填）、描邊色與線寬。 -/
  | rect (x y w h : Float) (fill : Option Color)
      (stroke : Option Color) (strokeWidth : Float)
  /-- 圖片：Doc.images 索引、左上、顯示寬高。 -/
  | image (idx : Nat) (x y w h : Float)
deriving Repr, Inhabited

/-- 一頁。 -/
structure Page where
  width : Float := 595.28   -- A4
  height : Float := 841.89
  cmds : Array Cmd := #[]
deriving Repr, Inhabited

/-- A4 頁面（595.28 × 841.89 pt）。 -/
def Page.a4 : Page := {}
/-- Letter 頁面（612 × 792 pt）。 -/
def Page.letter : Page := { width := 612, height := 792 }

/-- 嵌入的 JPEG 圖片。 -/
structure JpegImage where
  data : ByteArray
  pixelWidth : Nat
  pixelHeight : Nat
  components : Nat
deriving Inhabited

/-- PDF 文件。 -/
structure Doc where
  title : String := ""
  pages : Array Page := #[]
  images : Array JpegImage := #[]
deriving Inhabited

def Doc.empty : Doc := {}

/-- 加一頁（預設 A4）。 -/
def Doc.addPage (doc : Doc) (page : Page := Page.a4) : Doc :=
  { doc with pages := doc.pages.push page }

/-- 修改最後一頁（沒有頁面時自動加 A4）。 -/
def Doc.onLastPage (doc : Doc) (f : Page → Page) : Doc :=
  if doc.pages.isEmpty then
    { doc with pages := #[f Page.a4] }
  else
    { doc with pages :=
        doc.pages.set! (doc.pages.size - 1) (f doc.pages[doc.pages.size - 1]!) }

/-! ## 文字寬度（Helvetica AFM，單位 1/1000 em） -/

private def helveticaWidths : Array Nat := #[
  278, 278, 355, 556, 556, 889, 667, 222, 333, 333, 389, 584, 278, 333, 278, 278,
  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
  1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
  222, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
  556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584]

/-- 估算文字寬度（pt）。非 ASCII 以 556/1000 em 估。 -/
def textWidth (size : Float) (s : String) : Float :=
  s.foldl (fun acc c =>
    let w := if 32 ≤ c.toNat && c.toNat ≤ 126 then
        helveticaWidths[c.toNat - 32]!.toFloat
      else 556
    acc + w * size / 1000) 0

/-! ## Page 繪圖 API（回傳新 Page，可鏈式呼叫） -/

def Page.text (p : Page) (x y size : Float) (s : String)
    (bold : Bool := false) (color : Color := black) : Page :=
  { p with cmds := p.cmds.push (.text x y size bold color s) }

/-- 置中文字（以 cx 為中心）。 -/
def Page.textCentered (p : Page) (cx y size : Float) (s : String)
    (bold : Bool := false) (color : Color := black) : Page :=
  p.text (cx - textWidth size s / 2) y size s bold color

/-- 靠右對齊文字（以 rx 為右緣）。 -/
def Page.textRight (p : Page) (rx y size : Float) (s : String)
    (bold : Bool := false) (color : Color := black) : Page :=
  p.text (rx - textWidth size s) y size s bold color

def Page.line (p : Page) (x1 y1 x2 y2 : Float)
    (width : Float := 1) (color : Color := black) : Page :=
  { p with cmds := p.cmds.push (.line x1 y1 x2 y2 width color) }

def Page.rect (p : Page) (x y w h : Float)
    (fill : Option Color := none) (stroke : Option Color := some black)
    (strokeWidth : Float := 1) : Page :=
  { p with cmds := p.cmds.push (.rect x y w h fill stroke strokeWidth) }

def Page.image (p : Page) (idx : Nat) (x y w h : Float) : Page :=
  { p with cmds := p.cmds.push (.image idx x y w h) }

/-- 畫表格：左上 (x, y)、欄寬、列資料（字串）。第一列可粗體並加底色。
    回傳 (新 Page, 表格底部 y)。文字靠左、儲存格內距 4pt；
    超寬文字不截斷（呼叫端負責欄寬）。 -/
def Page.table (p : Page) (x y : Float) (colWidths : Array Float)
    (rows : Array (Array String)) (fontSize : Float := 10)
    (headerBold : Bool := true) (rowHeight : Float := 0) :
    Page × Float := Id.run do
  let rh := if rowHeight > 0 then rowHeight else fontSize * 1.6
  let totalW := colWidths.foldl (· + ·) 0
  let mut pg := p
  let mut cy := y
  for r in [0:rows.size] do
    let isHeader := headerBold && r == 0
    if isHeader then
      pg := pg.rect x cy totalW rh (fill := some (gray 0.9))
        (stroke := none)
    -- 水平線
    pg := pg.line x cy (x + totalW) cy (width := 0.5)
      (color := gray 0.6)
    let mut cx := x
    for c in [0:colWidths.size] do
      let txt := (rows[r]![c]?).getD ""
      pg := pg.text (cx + 4) (cy + rh / 2 + fontSize * 0.35) fontSize txt
        (bold := isHeader)
      cx := cx + colWidths[c]!
    cy := cy + rh
  pg := pg.line x cy (x + totalW) cy (width := 0.5) (color := gray 0.6)
  -- 垂直線
  let mut cx := x
  for c in [0:colWidths.size + 1] do
    pg := pg.line cx y cx cy (width := 0.5) (color := gray 0.6)
    if c < colWidths.size then cx := cx + colWidths[c]!
  return (pg, cy)

/-- 數字標籤格式化（圖表軸/數值用，至多 2 位小數去尾零）。 -/
private def fmtLabel (x : Float) : String :=
  let r := (x * 100).round / 100
  if r == r.floor && r.abs < 1e12 then toString r.toInt64.toInt
  else
    let s := toString r  -- %f 六位小數
    let trimmed := s.toList.reverse.dropWhile (fun c => c == '0')
    let trimmed := if trimmed.head? == some '.' then trimmed.drop 1
      else trimmed
    String.ofList trimmed.reverse

/-- 長條圖：左上 (x, y)、繪圖區寬高、標籤與值、標題。
    值假設非負；y 軸最大值自動取 1.1 倍。 -/
def Page.barChart (p : Page) (x y w h : Float)
    (labels : Array String) (values : Array Float)
    (title : String := "") (color : Color := rgb 0.25 0.45 0.75) :
    Page := Id.run do
  let mut pg := p
  let titleH := if title.isEmpty then 0 else 22
  if !title.isEmpty then
    pg := pg.textCentered (x + w / 2) (y + 14) 13 title (bold := true)
  let axisLeft := x + 44
  let axisTop := y + titleH + 8
  let axisBottom := y + h - 24
  let plotW := x + w - axisLeft - 8
  let plotH := axisBottom - axisTop
  let vmax := values.foldl max 0 * 1.1
  let vmax := if vmax ≤ 0 then 1 else vmax
  -- 格線與 y 軸標籤（5 段）
  for i in [0:6] do
    let frac := i.toFloat / 5
    let gy := axisBottom - frac * plotH
    pg := pg.line axisLeft gy (axisLeft + plotW) gy (width := 0.4)
      (color := gray 0.85)
    pg := pg.textRight (axisLeft - 5) (gy + 3.5) 9 (fmtLabel (vmax * frac))
  -- 軸線
  pg := pg.line axisLeft axisTop axisLeft axisBottom (width := 0.8)
  pg := pg.line axisLeft axisBottom (axisLeft + plotW) axisBottom
    (width := 0.8)
  let n := min labels.size values.size
  if n > 0 then
    let slot := plotW / n.toFloat
    let barW := slot * 0.62
    for i in [0:n] do
      let v := values[i]!
      let bh := v / vmax * plotH
      let bx := axisLeft + slot * i.toFloat + (slot - barW) / 2
      pg := pg.rect bx (axisBottom - bh) barW bh (fill := some color)
        (stroke := none)
      pg := pg.textCentered (bx + barW / 2) (axisBottom - bh - 4) 9
        (fmtLabel v)
      pg := pg.textCentered (bx + barW / 2) (axisBottom + 14) 9 labels[i]!
  return pg

/-- 折線圖：左上 (x, y)、繪圖區寬高、x 標籤與 y 值、標題。
    y 範圍自動（最小值向下、最大值向上各留 10% 邊距）。 -/
def Page.lineChart (p : Page) (x y w h : Float)
    (labels : Array String) (values : Array Float)
    (title : String := "") (color : Color := rgb 0.75 0.3 0.25) :
    Page := Id.run do
  let mut pg := p
  let titleH := if title.isEmpty then 0 else 22
  if !title.isEmpty then
    pg := pg.textCentered (x + w / 2) (y + 14) 13 title (bold := true)
  let axisLeft := x + 44
  let axisTop := y + titleH + 8
  let axisBottom := y + h - 24
  let plotW := x + w - axisLeft - 8
  let plotH := axisBottom - axisTop
  let n := min labels.size values.size
  if n == 0 then return pg
  let vmin0 := values.foldl min values[0]!
  let vmax0 := values.foldl max values[0]!
  let span := if vmax0 - vmin0 ≤ 0 then 1 else vmax0 - vmin0
  let vmin := vmin0 - span * 0.1
  let vmax := vmax0 + span * 0.1
  for i in [0:6] do
    let frac := i.toFloat / 5
    let gy := axisBottom - frac * plotH
    pg := pg.line axisLeft gy (axisLeft + plotW) gy (width := 0.4)
      (color := gray 0.85)
    pg := pg.textRight (axisLeft - 5) (gy + 3.5) 9
      (fmtLabel (vmin + (vmax - vmin) * frac))
  pg := pg.line axisLeft axisTop axisLeft axisBottom (width := 0.8)
  pg := pg.line axisLeft axisBottom (axisLeft + plotW) axisBottom
    (width := 0.8)
  let px := fun i =>
    axisLeft + (if n == 1 then plotW / 2
      else plotW * i.toFloat / (n - 1).toFloat)
  let py := fun v => axisBottom - (v - vmin) / (vmax - vmin) * plotH
  for i in [0:n - 1] do
    pg := pg.line (px i) (py values[i]!) (px (i + 1)) (py values[i + 1]!)
      (width := 1.6) (color := color)
  for i in [0:n] do
    pg := pg.rect (px i - 2.2) (py values[i]! - 2.2) 4.4 4.4
      (fill := some color) (stroke := none)
    pg := pg.textCentered (px i) (axisBottom + 14) 9 labels[i]!
  return pg

/-! ## JPEG 解析與嵌入 -/

/-- 解析 JPEG 的 SOF0/SOF1/SOF2 取得尺寸與色版數。 -/
def parseJpeg (data : ByteArray) : Except String JpegImage := do
  let n := data.size
  if n < 4 || data[0]! != 0xFF || data[1]! != 0xD8 then
    throw "Pdf.parseJpeg: 不是 JPEG（缺 SOI）"
  let mut i := 2
  while i + 4 ≤ n do
    if data[i]! != 0xFF then throw "Pdf.parseJpeg: 標記同步錯誤"
    let marker := data[i + 1]!
    if marker == 0xC0 || marker == 0xC1 || marker == 0xC2 then
      -- SOF: 長度(2) 精度(1) 高(2) 寬(2) 色版數(1)
      unless i + 10 ≤ n do throw "Pdf.parseJpeg: SOF 不完整"
      let h := data[i + 5]!.toNat * 256 + data[i + 6]!.toNat
      let w := data[i + 7]!.toNat * 256 + data[i + 8]!.toNat
      let comp := data[i + 9]!.toNat
      return { data, pixelWidth := w, pixelHeight := h, components := comp }
    else if marker == 0xD8 || marker == 0x01 ||
        (0xD0 ≤ marker && marker ≤ 0xD7) then
      i := i + 2  -- 無長度欄位的標記
    else
      let len := data[i + 2]!.toNat * 256 + data[i + 3]!.toNat
      if len < 2 then throw "Pdf.parseJpeg: 段長度錯誤"
      i := i + 2 + len
  throw "Pdf.parseJpeg: 找不到 SOF 段"

/-- 把 JPEG 加入文件，回傳 (新 Doc, 圖片索引)；之後以 `Page.image` 放置。 -/
def Doc.addJpeg (doc : Doc) (data : ByteArray) :
    Except String (Doc × Nat) := do
  let img ← parseJpeg data
  return ({ doc with images := doc.images.push img }, doc.images.size)

/-! ## 渲染 -/

/-- PDF 數字格式化：至多 2 位小數、去尾零、避免 -0。 -/
private def num (x : Float) : String :=
  let r := (x * 100).round / 100
  if r == 0 then "0"
  else if r == r.floor && r.abs < 1e12 then toString r.toInt64.toInt
  else
    let s := toString r
    let trimmed := s.toList.reverse.dropWhile (fun c => c == '0')
    let trimmed := if trimmed.head? == some '.' then trimmed.drop 1
      else trimmed
    String.ofList trimmed.reverse

/-- 字元 → WinAnsi 位元組（無法表示者回 '?'）。 -/
private def winAnsiByte (c : Char) : UInt8 :=
  let n := c.toNat
  if 32 ≤ n && n ≤ 126 then UInt8.ofNat n
  else if 160 ≤ n && n ≤ 255 then UInt8.ofNat n
  else match c with
    | '€' => 0x80
    | '‘' => 0x91
    | '’' => 0x92
    | '“' => 0x93
    | '”' => 0x94
    | '•' => 0x95
    | '–' => 0x96
    | '—' => 0x97
    | '™' => 0x99
    | '\t' => 32
    | _ => 63  -- '?'

/-- PDF 字串字面值跳脫（回傳含括號的位元組）。 -/
private def pdfString (s : String) : ByteArray := Id.run do
  let mut out : ByteArray := ByteArray.empty.push 40  -- (
  for c in s.toList do
    let b := winAnsiByte c
    if b == 40 || b == 41 || b == 92 then
      out := out.push 92 |>.push b
    else if b < 32 || b > 126 then
      -- 八進位 \ooo
      out := out.push 92
      out := out.push (UInt8.ofNat (48 + b.toNat / 64))
      out := out.push (UInt8.ofNat (48 + b.toNat / 8 % 8))
      out := out.push (UInt8.ofNat (48 + b.toNat % 8))
    else
      out := out.push b
  return out.push 41  -- )

private def colorOp (c : Color) (stroke : Bool) : String :=
  s!"{num c.1} {num c.2.1} {num c.2.2} {if stroke then "RG" else "rg"}\n"

/-- 一頁的內容串流（未壓縮）。 -/
private def contentStream (p : Page) : ByteArray := Id.run do
  let mut out : ByteArray := ByteArray.empty
  for cmd in p.cmds do
    match cmd with
    | .text x y size bold color s =>
      out := out ++ (colorOp color false).toUTF8
      out := out ++ (s!"BT /{if bold then "F2" else "F1"} {num size} Tf " ++
        s!"{num x} {num (p.height - y)} Td ").toUTF8
      out := out ++ pdfString s
      out := out ++ (" Tj ET\n").toUTF8
    | .line x1 y1 x2 y2 width color =>
      out := out ++ (colorOp color true).toUTF8
      out := out ++ (s!"{num width} w {num x1} {num (p.height - y1)} m " ++
        s!"{num x2} {num (p.height - y2)} l S\n").toUTF8
    | .rect x y w h fill stroke strokeWidth =>
      let ry := p.height - y - h
      match fill, stroke with
      | some fc, some sc =>
        out := out ++ (colorOp fc false).toUTF8
        out := out ++ (colorOp sc true).toUTF8
        out := out ++ (s!"{num strokeWidth} w {num x} {num ry} " ++
          s!"{num w} {num h} re B\n").toUTF8
      | some fc, none =>
        out := out ++ (colorOp fc false).toUTF8
        out := out ++ (s!"{num x} {num ry} {num w} {num h} re f\n").toUTF8
      | none, some sc =>
        out := out ++ (colorOp sc true).toUTF8
        out := out ++ (s!"{num strokeWidth} w {num x} {num ry} " ++
          s!"{num w} {num h} re S\n").toUTF8
      | none, none => pure ()
    | .image idx x y w h =>
      out := out ++ (s!"q {num w} 0 0 {num h} {num x} " ++
        s!"{num (p.height - y - h)} cm /Im{idx} Do Q\n").toUTF8
  return out

/-- 文件 → PDF 位元組（含 xref 表；內容串流 FlateDecode 壓縮）。 -/
def render (doc : Doc) : ByteArray := Id.run do
  let pages := if doc.pages.isEmpty then #[Page.a4] else doc.pages
  -- 物件編號：1 Catalog、2 Pages、3 F1、4 F2、5.. 圖片、其後每頁 2 個
  let imgBase := 5
  let pageBase := imgBase + doc.images.size
  let pageObj := fun i => pageBase + 2 * i
  let contentObj := fun i => pageBase + 2 * i + 1
  let infoObj := pageBase + 2 * pages.size
  let totalObjs := infoObj + (if doc.title.isEmpty then 0 else 1)
  let mut objs : Array ByteArray := Array.replicate totalObjs ByteArray.empty
  objs := objs.set! 1
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8
  let kids := String.intercalate " "
    ((List.range pages.size).map fun i => s!"{pageObj i} 0 R")
  objs := objs.set! 2
    s!"<< /Type /Pages /Kids [{kids}] /Count {pages.size} >>".toUTF8
  objs := objs.set! 3
    ("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica " ++
     "/Encoding /WinAnsiEncoding >>").toUTF8
  objs := objs.set! 4
    ("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold " ++
     "/Encoding /WinAnsiEncoding >>").toUTF8
  for i in [0:doc.images.size] do
    let img := doc.images[i]!
    let cs := match img.components with
      | 1 => "/DeviceGray"
      | 4 => "/DeviceCMYK"
      | _ => "/DeviceRGB"
    let dict := s!"<< /Type /XObject /Subtype /Image " ++
      s!"/Width {img.pixelWidth} /Height {img.pixelHeight} " ++
      s!"/ColorSpace {cs} /BitsPerComponent 8 /Filter /DCTDecode " ++
      s!"/Length {img.data.size} >>\nstream\n"
    objs := objs.set! (imgBase + i)
      (dict.toUTF8 ++ img.data ++ "\nendstream".toUTF8)
  -- XObject 資源字典（所有頁共用列出全部圖片）
  let xobjects := String.intercalate " "
    ((List.range doc.images.size).map
      fun i => s!"/Im{i} {imgBase + i} 0 R")
  for i in [0:pages.size] do
    let p := pages[i]!
    objs := objs.set! (pageObj i)
      (s!"<< /Type /Page /Parent 2 0 R " ++
       s!"/MediaBox [0 0 {num p.width} {num p.height}] " ++
       s!"/Contents {contentObj i} 0 R " ++
       "/Resources << /Font << /F1 3 0 R /F2 4 0 R >> " ++
       (if doc.images.isEmpty then ""
        else s!"/XObject << {xobjects} >> ") ++
       ">> >>").toUTF8
    let raw := contentStream p
    let comp := ByteArray.mk (Lib.Zlib.zlibCompress raw.data)
    let dict := s!"<< /Length {comp.size} /Filter /FlateDecode >>\nstream\n"
    objs := objs.set! (contentObj i)
      (dict.toUTF8 ++ comp ++ "\nendstream".toUTF8)
  if !doc.title.isEmpty then
    objs := objs.set! infoObj
      ("<< /Title ".toUTF8 ++ pdfString doc.title ++
       " /Producer (leanai Office.Pdf) >>".toUTF8)
  -- 組裝 + xref
  let mut out : ByteArray :=
    "%PDF-1.4\n%".toUTF8 ++ ByteArray.mk #[0xE2, 0xE3, 0xCF, 0xD3] ++
    "\n".toUTF8
  let mut offsets : Array Nat := Array.replicate totalObjs 0
  for n in [1:totalObjs] do
    offsets := offsets.set! n out.size
    out := out ++ s!"{n} 0 obj\n".toUTF8 ++ objs[n]! ++ "\nendobj\n".toUTF8
  let xrefPos := out.size
  let pad10 (v : Nat) : String :=
    let s := toString v
    String.ofList (List.replicate (10 - s.length) '0') ++ s
  let mut xref := s!"xref\n0 {totalObjs}\n0000000000 65535 f \n"
  for n in [1:totalObjs] do
    xref := xref ++ s!"{pad10 offsets[n]!} 00000 n \n"
  let info := if doc.title.isEmpty then ""
    else s!" /Info {infoObj} 0 R"
  out := out ++ xref.toUTF8
  out := out ++ s!"trailer\n<< /Size {totalObjs} /Root 1 0 R{info} >>\n".toUTF8
  out := out ++ s!"startxref\n{xrefPos}\n%%EOF\n".toUTF8
  return out

/-- 寫 PDF 檔。 -/
def writeFile (path : String) (doc : Doc) : IO Unit :=
  IO.FS.writeBinFile path (render doc)

end Office.Pdf
