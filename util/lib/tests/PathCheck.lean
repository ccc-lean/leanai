import Lib.Path

/-
  PathCheck — Lib.Path 測試。
  執行：lake env lean --run lib/tests/PathCheck.lean
-/

open Lib

def main : IO UInt32 := do
  let checksRef ← IO.mkRef (#[] : Array (String × Bool))
  let check : String → Bool → IO Unit := fun name cond =>
    checksRef.modify (·.push (name, cond))
  let p (s : String) : Path := Path.ofString s

  -- 正規化
  check "normalize slashes" ((p "a//b/./c/").toString == "a/b/c")
  check "normalize empty" ((p "").toString == ".")
  check "normalize root" ((p "/").toString == "/")
  check "normalize keep dotdot" ((p "a/../b").toString == "a/../b")
  check "isAbsolute" ((p "/usr/bin").isAbsolute && !(p "usr/bin").isAbsolute)

  -- parts / name / stem / suffix
  check "parts absolute" ((p "/usr/bin/python").parts == #["/", "usr", "bin", "python"])
  check "parts relative" ((p "a/b").parts == #["a", "b"])
  check "parts dot" ((p ".").parts == #[])
  check "name" ((p "/a/b.txt").name == "b.txt" && (p "/").name == "")
  check "stem suffix" ((p "a.tar.gz").stem == "a.tar" && (p "a.tar.gz").suffix == ".gz")
  check "suffixes" ((p "a.tar.gz").suffixes == #[".tar", ".gz"])
  check "hidden file no suffix"
    ((p ".bashrc").suffix == "" && (p ".bashrc").stem == ".bashrc")
  check "trailing dot no suffix" ((p "a.").suffix == "")

  -- parent / parents
  check "parent" ((p "/a/b/c").parent == p "/a/b")
  check "parent root" ((p "/").parent == p "/")
  check "parent single" ((p "a").parent == p ".")
  check "parents" ((p "/a/b/c").parents == #[p "/a/b", p "/a", p "/"])

  -- with*
  check "withName" ((p "/a/b.txt").withName "c.md" == some (p "/a/c.md"))
  check "withName invalid" ((p "/a/b.txt").withName "x/y").isNone
  check "withSuffix" ((p "a.txt").withSuffix ".md" == some (p "a.md"))
  check "withSuffix remove" ((p "a.txt").withSuffix "" == some (p "a"))
  check "withSuffix add" ((p "a").withSuffix ".txt" == some (p "a.txt"))
  check "withSuffix invalid" ((p "a.txt").withSuffix "md").isNone
  check "withStem" ((p "a.tar.gz").withStem "b" == some (p "b.gz"))

  -- join / Div
  check "join" ((p "/a" / "b" / "c.txt") == p "/a/b/c.txt")
  check "join absolute wins" ((p "/a").joinPath (p "/x") == p "/x")
  check "join dot" ((p "." / "a") == p "a")

  -- relativeTo
  check "relativeTo" ((p "/a/b/c").relativeTo (p "/a") == some (p "b/c"))
  check "relativeTo self" ((p "/a").relativeTo (p "/a") == some (p "."))
  check "relativeTo not sub" ((p "/a/b").relativeTo (p "/x")).isNone
  check "relativeTo abs vs rel" ((p "/a").relativeTo (p "a")).isNone
  check "isRelativeTo" ((p "/a/b").isRelativeTo (p "/a"))

  -- matchGlob（PurePath.match 語意）
  check "match star" ((p "a/b.txt").matchGlob "*.txt")
  check "fnmatch star eats slash like Python"
    (Path.matchComponent "*.txt" "a/b.txt")
  check "match question" ((p "ab.txt").matchGlob "a?.txt")
  check "match class" ((p "b.txt").matchGlob "[ab].txt")
  check "match class neg" (!(p "b.txt").matchGlob "[!ab].txt")
  check "match class range" ((p "file7").matchGlob "file[0-9]")
  check "match from right" ((p "x/y/z.py").matchGlob "y/*.py")
  check "match from right fail" (!(p "x/y/z.py").matchGlob "x/*.py")
  check "match doublestar" ((p "a/b/c/d.txt").matchGlob "a/**/*.txt")
  check "match doublestar zero" ((p "a/d.txt").matchGlob "a/**/*.txt")
  check "match absolute" ((p "/a/b.txt").matchGlob "/a/*.txt")
  check "match absolute fail" (!(p "/x/a/b.txt").matchGlob "/a/*.txt")

  -- IO：暫存目錄樹
  let tmp ← Path.tempDir "leanai-pathtest-"
  check "tempDir exists" (← tmp.isDir)
  let sub := tmp / "sub" / "deep"
  sub.mkdir (parents := true)
  check "mkdir parents" (← sub.isDir)
  sub.mkdir (parents := true) (existOk := true)
  check "mkdir existOk" true
  (tmp / "a.txt").writeText "hello"
  (tmp / "b.md").writeText "# hi"
  (tmp / "sub" / "c.txt").writeText "nested"
  (sub / "d.txt").writeText "deep"
  check "writeText/readText" ((← (tmp / "a.txt").readText) == "hello")
  check "exists/isFile/isDir"
    ((← (tmp / "a.txt").exists) && (← (tmp / "a.txt").isFile)
      && (← (tmp / "sub").isDir) && !(← (tmp / "nope").exists))
  let txts ← tmp.glob "*.txt"
  check "glob top" (txts == #[tmp / "a.txt"])
  let allTxt ← tmp.rglob "*.txt"
  check "rglob" (allTxt == #[tmp / "a.txt", tmp / "sub" / "c.txt",
    tmp / "sub" / "deep" / "d.txt"])
  let star ← tmp.glob "sub/**"
  check "glob doublestar" (star.size == 4)
  let entries ← tmp.iterdir
  check "iterdir sorted" (entries == #[tmp / "a.txt", tmp / "b.md", tmp / "sub"])
  let tf ← Path.tempFile "leanai-pathtest-" ".txt"
  check "tempFile" ((← tf.isFile) && tf.suffix == ".txt")
  tf.removeFile
  check "removeFile" (!(← tf.exists))
  let cwd ← Path.cwd
  check "cwd absolute" cwd.isAbsolute
  let abs ← (p "a/b").absolute
  check "absolute" (abs.isAbsolute && abs.name == "b")
  let abs2 ← (p "/a/b/../c").absolute
  check "absolute folds dotdot" (abs2 == p "/a/c")
  match ← Path.home with
  | some h =>
    check "home absolute" h.isAbsolute
    let expanded ← (p "~/x").expandUser
    check "expandUser" (expanded == h / "x")
  | none => check "home present" false
  tmp.removeAll
  check "removeAll" (!(← tmp.exists))

  let checks ← checksRef.get
  let failed := checks.filter fun c => !c.2
  for c in checks do
    IO.println s!"{if c.2 then "PASS" else "FAIL"} {c.1}"
  IO.println s!"{checks.size - failed.size}/{checks.size} checks passed"
  return if failed.isEmpty then 0 else 1
