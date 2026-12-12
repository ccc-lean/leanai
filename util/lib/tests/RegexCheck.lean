import Lib.Regex

/-
  RegexCheck — Lib.Regex 測試。
  執行：lake env lean --run lib/tests/RegexCheck.lean
-/

open Lib.Regex

def main : IO UInt32 := do
  let checksRef ← IO.mkRef (#[] : Array (String × Bool))
  let check : String → Bool → IO Unit := fun name cond =>
    checksRef.modify (·.push (name, cond))
  let rx (pat : String) (flags : Flags := {}) : Regex := (compile pat flags).toOption.get!
  let searchSpan (pat s : String) (flags : Flags := {}) : Option (Nat × Nat) :=
    ((rx pat flags).search s).map (·.span)
  let searchGroup (pat s : String) (i : Nat := 0) : Option String :=
    ((rx pat).search s).bind (·.group i)

  -- 字面與搜尋
  check "literal search" (searchSpan "abc" "xxabcyy" == some (2, 5))
  check "literal no match" (searchSpan "abc" "abx").isNone
  check "leftmost" (searchSpan "a+" "baaac" == some (1, 4))
  check "dot" (searchSpan "a.c" "axc" == some (0, 3))
  check "dot no newline" (searchSpan "a.c" "a\nc").isNone
  check "dotAll flag" (searchSpan "a.c" "a\nc" { dotAll := true } == some (0, 3))
  check "inline (?s)" (searchSpan "(?s)a.c" "a\nc" == some (0, 3))

  -- 量詞
  check "star empty" (searchSpan "a*" "bbb" == some (0, 0))
  check "plus" (searchSpan "a+" "baaa" == some (1, 4))
  check "quest greedy" (searchSpan "ab?" "ab" == some (0, 2))
  check "quest lazy" (searchSpan "ab??" "ab" == some (0, 1))
  check "star lazy" (searchGroup "<.*?>" "<a><b>" == some "<a>")
  check "star greedy" (searchGroup "<.*>" "<a><b>" == some "<a><b>")
  check "brace exact" (searchSpan "a{3}" "aaaaa" == some (0, 3))
  check "brace range" (searchSpan "a{2,4}" "aaaaaa" == some (0, 4))
  check "brace range lazy" (searchSpan "a{2,4}?" "aaaaaa" == some (0, 2))
  check "brace open" (searchSpan "a{2,}" "aaaa" == some (0, 4))
  check "brace literal" (searchSpan "a{" "a{" == some (0, 2))
  check "backtrack" (searchSpan "a*ab" "aaab" == some (0, 4))
  check "nested star empty body" (searchSpan "(a*)*b" "aaab" == some (0, 4))
  check "nested star no hang" (searchSpan "(a*)*c" "aaab").isNone

  -- 類別與跳脫
  check "class range" (searchSpan "[a-c]+" "xabcay" == some (1, 5))
  check "class neg" (searchSpan "[^a-c]+" "abcXYZ" == some (3, 6))
  check "class digit" (searchSpan "[0-9]+" "ab123" == some (2, 5))
  check "escape d" (searchSpan "\\d+" "ab123" == some (2, 5))
  check "escape D" (searchSpan "\\D+" "123abc" == some (3, 6))
  check "escape w" (searchSpan "\\w+" "  hi_1 " == some (2, 6))
  check "escape s" (searchSpan "a\\sb" "a b" == some (0, 3))
  check "class with escape" (searchSpan "[\\d.]+" "x1.5y" == some (1, 4))
  check "class bracket literal" (searchSpan "[]a]+" "b]a" == some (1, 3))
  check "class dash literal" (searchSpan "[a-]+" "x-a" == some (1, 3))
  check "escaped dot" (searchSpan "a\\.b" "a.b" == some (0, 3))
  check "hex escape" (searchSpan "\\x41+" "xAAA" == some (1, 4))

  -- 錨點與邊界
  check "caret" (searchSpan "^abc" "abc" == some (0, 3))
  check "caret no" (searchSpan "^abc" "xabc").isNone
  check "dollar" (searchSpan "abc$" "xabc" == some (1, 4))
  check "dollar before final newline" (searchSpan "abc$" "abc\n" == some (0, 3))
  check "multiline caret" (searchSpan "^b" "a\nb" { multiline := true } == some (2, 3))
  check "multiline dollar" (searchSpan "a$" "a\nb" { multiline := true } == some (0, 1))
  check "word boundary" (searchSpan "\\bcat\\b" "a cat here" == some (2, 5))
  check "word boundary no" (searchSpan "\\bcat\\b" "concatenate").isNone
  check "non boundary" (searchSpan "\\Bcat" "concatenate" == some (3, 6))
  check "startText" (searchSpan "\\Aabc" "abc" == some (0, 3))
  check "endText" (searchSpan "abc\\Z" "abc\n").isNone

  -- 群組與交替
  check "group capture" (searchGroup "(\\d+)-(\\d+)" "x12-34y" 2 == some "34")
  check "group unmatched" (searchGroup "(a)|(b)" "b" 1).isNone
  check "alternation order" (searchGroup "a|ab" "ab" == some "a")
  check "non-capturing" ((((rx "(?:ab)+").search "xababy").map (·.ngroups)) == some 0)
  check "named group" ((((rx "(?P<year>\\d{4})-(?P<mon>\\d{2})").search "2026-12")
    |>.bind (·.groupNamed "mon")) == some "12")
  check "backref" (searchSpan "(\\w+) \\1" "ha ha" == some (0, 5))
  check "backref no" (searchSpan "(\\w+) \\1" "ha ho").isNone
  check "named backref" (searchSpan "(?P<w>\\w+) (?P=w)" "ha ha" == some (0, 5))
  check "group repeat last" (searchGroup "(ab)+" "ababab" 1 == some "ab")
  check "group span" (((rx "(\\d+)").search "ab123").bind (·.groupSpan 1) == some (2, 5))

  -- 旗標
  check "ignoreCase" (searchSpan "abc" "xAbC" { ignoreCase := true } == some (1, 4))
  check "inline (?i)" (searchSpan "(?i)abc" "xAbC" == some (1, 4))
  check "scoped (?i:...)" (searchSpan "(?i:a)b" "Ab" == some (0, 2))
  check "scoped (?i:...) off after" (searchSpan "(?i:a)B" "Ab").isNone
  check "class icase" (searchSpan "[a-f]+" "xAbC" { ignoreCase := true } == some (1, 4))

  -- matchStart / fullMatch
  check "matchStart" (((rx "a+").matchStart "aaab").map (·.span) == some (0, 3))
  check "matchStart anchored" ((rx "a+").matchStart "baa").isNone
  check "fullMatch" (((rx "a+b").fullMatch "aaab").map (·.span) == some (0, 4))
  check "fullMatch partial no" ((rx "a+").fullMatch "aaab").isNone

  -- findIter / findAll
  check "findAll digits" ((rx "\\d+").findAll "a1 b22 c333" == #["1", "22", "333"])
  check "findAll one group" ((rx "(\\d+)-").findAll "1- 22- 3" == #["1", "22"])
  check "findAll empty matches" ((rx "a*").findAll "baa" == #["", "aa", ""])
  check "findAllGroups" ((rx "(\\d+)-(\\d+)").findAllGroups "1-2 3-4"
    == #[#["1", "2"], #["3", "4"]])
  check "findIter spans" (((rx "\\d+").findIter "a1b22").map (·.span)
    == #[(1, 2), (3, 5)])

  -- sub
  check "sub basic" (((rx "\\d+").sub "#" "a1b22").toOption == some "a#b#")
  check "sub backref" (((rx "(\\w+)@(\\w+)").sub "\\2@\\1" "user@host").toOption == some "host@user")
  check "sub named" (((rx "(?P<y>\\d{4})-(?P<m>\\d{2})").sub "\\g<m>/\\g<y>" "2026-12").toOption
    == some "12/2026")
  check "sub count" (((rx "\\d").sub "#" "123" 2).toOption == some "##3")
  check "sub empty match" (((rx "x*").sub "-" "ab").toOption == some "-a-b-")
  check "sub bad group" (((rx "a").sub "\\1" "a").toOption).isNone

  -- split
  check "split basic" ((rx "\\s+").split "a b  c" == #[some "a", some "b", some "c"])
  check "split with group" ((rx "(\\d+)").split "a1b22c"
    == #[some "a", some "1", some "b", some "22", some "c"])
  check "split maxsplit" ((rx ",").split "a,b,c" 1 == #[some "a", some "b,c"])
  check "split unmatched group" ((rx "(a)|(b)").split "xby"
    == #[some "x", none, some "b", some "y"])

  -- 編譯錯誤
  check "error unbalanced" ((compile "(abc").isOk == false)
  check "error nothing to repeat" ((compile "*abc").isOk == false)
  check "error multiple repeat" ((compile "a**").isOk == false)
  check "error bad escape" ((compile "\\q").isOk == false)
  check "error bad range" ((compile "[z-a]").isOk == false)
  check "error bad group ref" ((compile "(a)\\2").isOk == false)
  check "error lookahead" ((compile "(?=a)b").isOk == false)
  check "error min>max" ((compile "a{3,2}").isOk == false)
  check "error unterminated class" ((compile "[abc").isOk == false)

  -- Unicode（Char 索引）
  check "unicode span" (searchSpan "世+" "你好世界世" == some (2, 3))
  check "unicode word ascii only" (searchSpan "\\w+" "你好abc" == some (2, 5))

  let checks ← checksRef.get
  let mut failed := 0
  for (name, ok) in checks do
    if ok then IO.println s!"PASS {name}"
    else
      IO.println s!"FAIL {name}"
      failed := failed + 1
  IO.println s!"{checks.size - failed}/{checks.size} checks passed"
  return if failed == 0 then 0 else 1
