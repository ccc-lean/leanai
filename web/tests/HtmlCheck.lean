import Web.Html

open Web.Html

/-- 測試小框架：收集 (名稱, 是否通過)。 -/
structure Tally where
  total : Nat := 0
  failed : Nat := 0

def check (t : Tally) (name : String) (cond : Bool) : IO Tally := do
  if cond then
    IO.println s!"PASS {name}"
    return { t with total := t.total + 1 }
  else
    IO.println s!"FAIL {name}"
    return { t with total := t.total + 1, failed := t.failed + 1 }

def selTexts (doc : Node) (sel : String) : Array String :=
  match doc.select sel with
  | .ok ns => ns.map (·.textContent)
  | .error e => #["<error: " ++ e ++ ">"]

def selCount (doc : Node) (sel : String) : Nat :=
  match doc.select sel with
  | .ok ns => ns.size
  | .error _ => 999999

def main : IO UInt32 := do
  let mut t : Tally := {}

  -- 基本巢狀與文字
  let doc := parse "<html><body><h1>標題</h1><p>Hello <b>world</b></p></body></html>"
  t ← check t "basic h1" (selTexts doc "h1" == #["標題"])
  t ← check t "basic nested text" (selTexts doc "p" == #["Hello world"])
  t ← check t "root tag" (doc.tag? == some "#document")
  t ← check t "textContent whole" (doc.textContent == "標題Hello world")
  t ← check t "textContentSep" ((parse "<p>a<b>b</b>c</p>").textContentSep "|"
    == "a|b|c")

  -- 大小寫正規化
  let doc := parse "<DIV CLASS=\"Box\">X</DIV>"
  t ← check t "case-insensitive tag" (selCount doc "div" == 1)
  t ← check t "class value case-sensitive" (selCount doc ".Box" == 1 && selCount doc ".box" == 0)

  -- void 元素
  let doc := parse "<p>a<br>b<img src=\"x.png\">c</p><hr><p>d</p>"
  t ← check t "void br/img inside p" (selTexts doc "p" == #["abc", "d"])
  t ← check t "void img attr" (match doc.selectFirst "img" with
    | .ok (some img) => img.attr "src" == some "x.png" && img.children.isEmpty
    | _ => false)
  t ← check t "void hr closes p" (selCount doc "hr" == 1)

  -- 自動關閉 li / p / td / option
  let doc := parse "<ul><li>一<li>二<li>三</ul>"
  t ← check t "auto-close li" (selTexts doc "li" == #["一", "二", "三"])
  let doc := parse "<p>第一段<p>第二段<div>區塊</div>"
  t ← check t "auto-close p by p/div" (selTexts doc "p" == #["第一段", "第二段"])
  let doc := parse "<table><tr><td>a<td>b<tr><td>c<td>d</table>"
  t ← check t "auto-close td/tr" (selTexts doc "td" == #["a", "b", "c", "d"]
    && selCount doc "tr" == 2)
  let doc := parse "<select><option>甲<option>乙</select>"
  t ← check t "auto-close option" (selTexts doc "option" == #["甲", "乙"])
  let doc := parse "<dl><dt>詞<dd>義<dt>詞2<dd>義2</dl>"
  t ← check t "auto-close dt/dd" (selTexts doc "dt" == #["詞", "詞2"]
    && selTexts doc "dd" == #["義", "義2"])

  -- entity
  let doc := parse "<p>a &amp; b &lt;x&gt; &quot;q&quot; &apos;s&apos;</p>"
  t ← check t "named entities" (selTexts doc "p" == #["a & b <x> \"q\" 's'"])
  let doc := parse "<p>&#65;&#x42;&#x1F600;&nbsp;end</p>"
  t ← check t "numeric entities" (selTexts doc "p" == #["AB😀\u00A0end"])
  let doc := parse "<p>&unknown; &amp 無分號</p>"
  t ← check t "unknown entity kept" (selTexts doc "p" == #["&unknown; &amp 無分號"])
  let doc := parse "<a href=\"?a=1&amp;b=2\">x</a>"
  t ← check t "entity in attr" (match doc.selectFirst "a" with
    | .ok (some a) => a.attr "href" == some "?a=1&b=2"
    | _ => false)

  -- 屬性形式
  let doc := parse "<input type=text disabled><a href='single'>s</a><div id=main class = \"a  b\">d</div>"
  t ← check t "unquoted+boolean attr" (match doc.selectFirst "input" with
    | .ok (some i) => i.attr "type" == some "text" && i.attr "disabled" == some ""
    | _ => false)
  t ← check t "single-quoted attr" (match doc.selectFirst "a" with
    | .ok (some a) => a.attr "href" == some "single"
    | _ => false)
  t ← check t "attr spaces + multi class" (selCount doc "#main.a.b" == 1)
  let doc := parse "<div id=\"first\" id=\"second\">x</div>"
  t ← check t "duplicate attr first wins" (selCount doc "#first" == 1 && selCount doc "#second" == 0)

  -- script/style raw text、title RCDATA
  let doc := parse "<script>if (a<b) { x = \"</p>\"; }</script><p>after</p>"
  t ← check t "script raw text" (selTexts doc "script" == #["if (a<b) { x = \"</p>\"; }"]
    && selTexts doc "p" == #["after"])
  let doc := parse "<style>a > b { color: red; }</style><p>x</p>"
  t ← check t "style raw text" (selTexts doc "style" == #["a > b { color: red; }"])
  let doc := parse "<title>a &amp; <b> c</title>"
  t ← check t "title rcdata" (selTexts doc "title" == #["a & <b> c"])

  -- 註解/doctype/PI 跳過
  let doc := parse "<!DOCTYPE html><!-- 註解 <p>假</p> --><?pi data?><p>真</p>"
  t ← check t "comment/doctype/pi skipped" (selTexts doc "p" == #["真"])

  -- 壞 HTML 復原
  let doc := parse "<div><p>未關閉"
  t ← check t "unclosed EOF" (selTexts doc "div p" == #["未關閉"])
  let doc := parse "</span><p>x</p></div>"
  t ← check t "stray close ignored" (selTexts doc "p" == #["x"])
  let doc := parse "<p>1 < 2 且 a<b</p>"
  t ← check t "literal lt" (selTexts doc "p" == #["1 < 2 且 a"])
  let doc := parse ""
  t ← check t "empty input" (doc.children.isEmpty)
  let doc := parse "<div><span>x</div>y"
  t ← check t "mismatched close pops through" (selTexts doc "div span" == #["x"]
    && doc.textContent == "xy")

  -- selector
  let doc := parse "<div id=\"main\" class=\"wrap lead\">
      <p class=\"intro\">一</p>
      <section><p class=\"intro deep\">二</p><a href=\"/x\">連結</a></section>
      <p data-kind=\"note\">三</p>
      <a href=\"/y\" class=\"intro\">四</a>
    </div>"
  t ← check t "sel tag" (selTexts doc "p" == #["一", "二", "三"])
  t ← check t "sel .class" (selTexts doc ".intro" == #["一", "二", "四"])
  t ← check t "sel #id" (selCount doc "#main" == 1)
  t ← check t "sel tag.class" (selTexts doc "p.intro" == #["一", "二"])
  t ← check t "sel tag#id.class" (selCount doc "div#main.wrap" == 1)
  t ← check t "sel descendant" (selTexts doc "div p" == #["一", "二", "三"])
  t ← check t "sel child" (selTexts doc "div > p" == #["一", "三"])
  t ← check t "sel child chain" (selTexts doc "div > section > a" == #["連結"])
  t ← check t "sel descendant vs child" (selTexts doc "#main a" == #["連結", "四"]
    && selTexts doc "#main > a" == #["四"])
  t ← check t "sel [attr]" (selTexts doc "[data-kind]" == #["三"])
  t ← check t "sel [attr=value]" (selTexts doc "[data-kind=note]" == #["三"]
    && selTexts doc "[data-kind=\"note\"]" == #["三"]
    && selCount doc "[data-kind=other]" == 0)
  t ← check t "sel [href]" (selTexts doc "a[href]" == #["連結", "四"])
  t ← check t "sel comma union order" (selTexts doc "a, p.intro" == #["一", "二", "連結", "四"])
  t ← check t "sel comma no duplicates" (selTexts doc "p, .intro" == #["一", "二", "三", "四"])
  t ← check t "sel *" (selCount doc "section > *" == 2)
  t ← check t "sel no match" (selCount doc "article" == 0)
  t ← check t "sel invalid" (match doc.select "p >" with | .error _ => true | .ok _ => false)
  t ← check t "sel invalid bracket" (match doc.select "[data-kind" with | .error _ => true | .ok _ => false)
  t ← check t "sel empty" (match doc.select "  " with | .error _ => true | .ok _ => false)
  t ← check t "selectFirst" (match doc.selectFirst ".intro" with
    | .ok (some n) => n.textContent == "一"
    | _ => false)

  -- findAll / findBy*
  t ← check t "findByTag" ((doc.findByTag "P").size == 3)
  t ← check t "findByClass" ((doc.findByClass "deep").size == 1)
  t ← check t "findById" (match doc.findById "main" with
    | some n => n.tag? == some "div"
    | none => false)

  IO.println s!"\n{t.total - t.failed}/{t.total} PASS"
  return if t.failed == 0 then 0 else 1
