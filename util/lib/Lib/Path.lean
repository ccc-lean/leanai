/-! # Lib.Path — 路徑操作（Python `pathlib` 式）

對應 Python `pathlib` 的日常子集：純路徑運算（`PurePosixPath` 語意）+
IO 操作（glob/rglob、mkdir、暫存檔等）。

設計決定：
- 內部存正規化後的 `String`（Posix 語意，目標 macOS/Linux；
  Windows 路徑不處理）。正規化照 Python：重複分隔符與 `.` 摺疊、
  尾端 `/` 去除、`..` 保留不解析、空路徑變 `.`。
- Python 拋 ValueError 的地方（withName/withSuffix/relativeTo）回 `Option`。
- `matchGlob` 照 `PurePath.match`：相對 pattern 從右端比對，
  `**` 比對任意多層，`*`/`?`/`[...]` 在單一 component 內比對。
- `absolute` 只做詞彙正規化（不解析 symlink，不像 Python `resolve()`）。
- glob 遍歷深度上限 64 層（防 symlink 迴圈）。 -/

namespace Lib

/-- Posix 路徑（正規化字串）。請用 `Path.ofString` 或字串字面量建構。 -/
structure Path where
  toString : String
deriving BEq, DecidableEq, Repr, Inhabited

namespace Path

/-- 把 component 列表組回正規化路徑字串。 -/
private def render (absolute : Bool) (comps : List String) : String :=
  match absolute, comps with
  | true, [] => "/"
  | true, _ => "/" ++ String.intercalate "/" comps
  | false, [] => "."
  | false, _ => String.intercalate "/" comps

/-- 切分並正規化：回傳 (是否絕對, components)。 -/
private def splitNorm (s : String) : Bool × List String :=
  let absolute := s.startsWith "/"
  let comps := (s.splitOn "/").filter fun c => !c.isEmpty && c != "."
  (absolute, comps)

/-- 由字串建構（正規化，同 `PurePosixPath(s)`）。 -/
def ofString (s : String) : Path :=
  let (abs, comps) := splitNorm s
  ⟨render abs comps⟩


/-- components（不含根目錄標記）。 -/
def components (p : Path) : Array String :=
  (splitNorm p.toString).2.toArray

def isAbsolute (p : Path) : Bool := p.toString.startsWith "/"

/-- Python `parts`：絕對路徑第一個 part 是 `/`；`.` 的 parts 為空。 -/
def parts (p : Path) : Array String :=
  if p.isAbsolute then #["/"] ++ p.components else p.components

/-- 最後一個 component；根目錄與 `.` 回空字串（同 Python `name`）。 -/
def name (p : Path) : String :=
  p.components.back?.getD ""

/-- 副檔名（含點）；`.bashrc` 這類隱藏檔回空字串（同 Python `suffix`）。 -/
def suffix (p : Path) : String :=
  let n := p.name
  match n.toList.reverse.findIdx? (· == '.') with
  | some i =>
    -- 點不在開頭、且點後有字元才算副檔名
    if i == 0 || i == n.length - 1 then ""
    else (n.drop (n.length - 1 - i)).toString
  | none => ""

/-- 所有副檔名（同 Python `suffixes`）：`a.tar.gz` → `[".tar", ".gz"]`。 -/
def suffixes (p : Path) : Array String :=
  let n := p.name
  let chars := n.toList
  -- 找出所有合法的點位置（不在開頭）
  let dotIdx := chars.zipIdx.filterMap fun (c, i) =>
    if c == '.' && i > 0 && i < n.length - 1 then some i else none
  (dotIdx.map fun i =>
    let rest := (n.drop i).toString
    match rest.splitOn "." with
    | _ :: seg :: _ => "." ++ seg
    | _ => rest).toArray

/-- 去掉最後一個副檔名的 name（同 Python `stem`）。 -/
def stem (p : Path) : String :=
  let n := p.name
  let suf := p.suffix
  if suf.isEmpty then n else (n.take (n.length - suf.length)).toString

/-- 父目錄（同 Python `parent`）：`/` 的 parent 是 `/`，`a` 的是 `.`。 -/
def parent (p : Path) : Path :=
  let (abs, comps) := splitNorm p.toString
  ⟨render abs (comps.dropLast)⟩

/-- 所有祖先目錄，由近到遠（同 Python `parents`）。 -/
def parents (p : Path) : Array Path := Id.run do
  let mut result : Array Path := #[]
  let mut cur := p.parent
  let mut fuel := p.components.size + 1
  while fuel > 0 do
    result := result.push cur
    let next := cur.parent
    if next == cur then break
    cur := next
    fuel := fuel - 1
  return result

private def validName (s : String) : Bool :=
  !s.isEmpty && s != "." && s != ".." && !(s.toList.contains '/')

/-- 換掉 name（同 Python `with_name`；不合法回 none）。 -/
def withName (p : Path) (name : String) : Option Path :=
  if !validName name || p.name.isEmpty then none
  else
    let (abs, comps) := splitNorm p.toString
    some ⟨render abs (comps.dropLast ++ [name])⟩

/-- 換掉 stem（同 Python `with_stem`）。 -/
def withStem (p : Path) (stem : String) : Option Path :=
  p.withName (stem ++ p.suffix)

/-- 換掉副檔名（同 Python `with_suffix`；空字串表示移除副檔名）。 -/
def withSuffix (p : Path) (suffix : String) : Option Path :=
  if p.name.isEmpty then none
  else if suffix.isEmpty then p.withName p.stem
  else if suffix.startsWith "." && validName suffix then
    p.withName (p.stem ++ suffix)
  else none

/-- 路徑拼接（同 Python `/` 運算子）：右邊是絕對路徑時以右邊為準。 -/
def joinPath (p : Path) (other : Path) : Path :=
  if other.isAbsolute then other
  else
    let (abs, comps) := splitNorm p.toString
    ⟨render abs (comps ++ other.components.toList)⟩

instance : Div Path := ⟨joinPath⟩
instance : HDiv Path String Path := ⟨fun p s => p.joinPath (ofString s)⟩

/-- 相對路徑（同 Python `relative_to`；不是子路徑回 none）。 -/
def relativeTo (p base : Path) : Option Path :=
  if p.isAbsolute != base.isAbsolute then none
  else
    let pc := p.components.toList
    let bc := base.components.toList
    if pc.take bc.length == bc then
      some ⟨render false (pc.drop bc.length)⟩
    else none

def isRelativeTo (p base : Path) : Bool := (p.relativeTo base).isSome

instance : ToString Path := ⟨Path.toString⟩
instance : Ord Path := ⟨fun a b => compare a.parts.toList b.parts.toList⟩
instance : LT Path := ⟨fun a b => compare a b = .lt⟩
instance : LE Path := ⟨fun a b => compare a b ≠ .gt⟩
instance : DecidableLT Path := fun a b => decEq (compare a b) .lt
instance : DecidableLE Path := fun a b =>
  match decEq (compare a b) .gt with
  | .isTrue h => .isFalse (fun hle => hle h)
  | .isFalse h => .isTrue h

/-- 轉成 Lean core 的 `System.FilePath`（IO 操作用）。 -/
def toFilePath (p : Path) : System.FilePath := ⟨p.toString⟩

/-! ## Glob 比對（純函數） -/

/-- 單一 component 的 fnmatch：`*`、`?`、`[seq]`、`[!seq]`（含範圍 `a-z`）。
    同 Python `fnmatch`，`*` 不特別排除 `/`（component 本來就不含 `/`）。 -/
def matchComponent (pattern name : String) : Bool :=
  go pattern.toList name.toList ((pattern.length + 1) * (name.length + 1))
where
  go : List Char → List Char → Nat → Bool
    | _, _, 0 => false
    | [], [], _ + 1 => true
    | [], _ :: _, _ + 1 => false
    | '*' :: prest, s, fuel + 1 =>
      go prest s fuel || (match s with
        | [] => false
        | _ :: srest => go ('*' :: prest) srest fuel)
    | '?' :: prest, _ :: srest, fuel + 1 => go prest srest fuel
    | '[' :: prest, c :: srest, fuel + 1 =>
      match parseClass prest with
      | some (neg, ranges, rest) =>
        let inside := ranges.any fun (lo, hi) => lo ≤ c && c ≤ hi
        if inside != neg then go rest srest fuel else false
      | none => c == '[' && go prest srest fuel
    | p :: prest, c :: srest, fuel + 1 => p == c && go prest srest fuel
    | _ :: _, [], _ + 1 => false
  parseClass : List Char → Option (Bool × List (Char × Char) × List Char)
    | '!' :: rest => parseClassBody rest true []
    | rest => parseClassBody rest false []
  parseClassBody : List Char → Bool → List (Char × Char) →
      Option (Bool × List (Char × Char) × List Char)
    | ']' :: rest, neg, acc =>
      if acc.isEmpty then none else some (neg, acc, rest)
    | a :: '-' :: b :: rest, neg, acc =>
      if b == ']' then parseClassBody (b :: rest) neg ((a, a) :: ('-', '-') :: acc)
      else parseClassBody rest neg ((a, b) :: acc)
    | c :: rest, neg, acc => parseClassBody rest neg ((c, c) :: acc)
    | [], _, _ => none

/-- `PurePath.match` 語意：相對 pattern 從路徑右端比對；
    `**` 比對任意多層（包含零層）；絕對 pattern 須比對整條路徑。
    注意：Python 3.12 的 `PurePath.match` 對中段 `**` 有缺陷
    （`a/b/c/d.txt`.match(`a/**/*.txt`) 為 False，3.13 才修正）；
    本實作採正確的 glob 語意，與 Python 3.13 `full_match` 一致。 -/
def matchGlob (p : Path) (pattern : String) : Bool :=
  let (patAbs, patComps) := splitNorm pattern
  let comps := p.components.toList
  if patAbs then
    p.isAbsolute && matchParts patComps comps (patComps.length + comps.length + 2)
  else
    -- 從右端比對：嘗試每個後綴起點
    (List.range (comps.length + 1)).any fun i =>
      matchParts patComps (comps.drop i) (patComps.length + comps.length + 2)
where
  matchParts : List String → List String → Nat → Bool
    | _, _, 0 => false
    | [], [], _ + 1 => true
    | [], _ :: _, _ + 1 => false
    | "**" :: prest, comps, fuel + 1 =>
      matchParts prest comps fuel ||
        (match comps with
         | [] => false
         | _ :: crest => matchParts ("**" :: prest) crest fuel)
    | pat :: prest, c :: crest, fuel + 1 =>
      matchComponent pat c && matchParts prest crest fuel
    | _ :: _, [], _ + 1 => false

/-! ## IO 操作 -/

def «exists» (p : Path) : IO Bool := p.toFilePath.pathExists
def isDir (p : Path) : IO Bool := p.toFilePath.isDir
def isFile (p : Path) : IO Bool := do
  return (← p.exists) && !(← p.isDir)

def cwd : IO Path := do
  return ofString (← IO.currentDir).toString

/-- 家目錄（`$HOME`；未設定回 none）。 -/
def home : IO (Option Path) := do
  return (← IO.getEnv "HOME").map ofString

/-- 展開開頭的 `~`（同 Python `expanduser`）。 -/
def expandUser (p : Path) : IO Path := do
  if p.toString == "~" || p.toString.startsWith "~/" then
    match ← home with
    | some h =>
      let rest := if p.toString == "~" then "" else (p.toString.drop 2).toString
      return h.joinPath (ofString rest)
    | none => return p
  else return p

/-- 絕對路徑（詞彙正規化，不解析 symlink；`..` 以詞彙方式摺疊）。 -/
def absolute (p : Path) : IO Path := do
  let base ← if p.isAbsolute then pure p else return (← cwd).joinPath p
  -- 詞彙摺疊 ..
  let mut stack : List String := []
  for c in base.components do
    if c == ".." then stack := stack.dropLast
    else stack := stack ++ [c]
  return ⟨render true stack⟩

def readText (p : Path) : IO String := IO.FS.readFile p.toFilePath
def writeText (p : Path) (content : String) : IO Unit :=
  IO.FS.writeFile p.toFilePath content

/-- 建立目錄。`parents` 為 true 時連同上層一起建（同 `mkdir(parents=True)`）；
    `existOk` 為 true 時目錄已存在不報錯。 -/
def mkdir (p : Path) (parents : Bool := false) (existOk : Bool := false) : IO Unit := do
  if ← p.isDir then
    if existOk then return
    else throw (IO.userError s!"mkdir: 已存在 {p}")
  if parents then IO.FS.createDirAll p.toFilePath
  else IO.FS.createDir p.toFilePath

/-- 刪除檔案。 -/
def removeFile (p : Path) : IO Unit := IO.FS.removeFile p.toFilePath
/-- 刪除空目錄。 -/
def removeDir (p : Path) : IO Unit := IO.FS.removeDir p.toFilePath
/-- 遞迴刪除目錄樹（同 `shutil.rmtree`）。 -/
def removeAll (p : Path) : IO Unit := IO.FS.removeDirAll p.toFilePath

/-- 列出目錄內容（不遞迴），依路徑字串排序。 -/
def iterdir (p : Path) : IO (Array Path) := do
  let entries ← p.toFilePath.readDir
  let paths := entries.map fun e => p.joinPath (ofString e.fileName)
  return paths.qsort fun a b => a.toString < b.toString

/-- glob 遍歷：pattern 可含 `*`、`?`、`[...]`、`**`（任意多層）。
    回傳符合的路徑（檔案與目錄），依字串排序。 -/
partial def glob (p : Path) (pattern : String) : IO (Array Path) := do
  let (_, patComps) := splitNorm pattern
  let results ← walk p patComps 64
  return results.qsort fun a b => a.toString < b.toString
where
  walk (dir : Path) (parts : List String) (depth : Nat) : IO (Array Path) := do
    match parts, depth with
    | [], _ => return if ← dir.exists then #[dir] else #[]
    | _ :: _, 0 => return #[]
    | "**" :: rest, depth + 1 =>
      -- ** 比對零層，或深入每個子目錄（檔案在 rest 為空時由零層分支涵蓋）
      let mut acc ← walk dir rest depth
      if ← dir.isDir then
        for entry in ← dir.iterdir do
          if ← entry.isDir then
            acc := acc ++ (← walk entry ("**" :: rest) depth)
          else if rest.isEmpty then
            acc := acc ++ #[entry]
      return acc
    | pat :: rest, depth + 1 =>
      if !(← dir.isDir) then return #[]
      let mut acc : Array Path := #[]
      for entry in ← dir.iterdir do
        if matchComponent pat entry.name then
          acc := acc ++ (← walk entry rest depth)
      return acc

/-- 遞迴 glob（同 Python `rglob`，等於 `glob ("**/" ++ pattern)`）。 -/
def rglob (p : Path) (pattern : String) : IO (Array Path) :=
  p.glob ("**/" ++ pattern)

/-- 暫存目錄基底：`$TMPDIR` 或 `/tmp`。 -/
def tempBase : IO Path := do
  match ← IO.getEnv "TMPDIR" with
  | some d => return ofString d
  | none => return ofString "/tmp"

/-- 建立唯一暫存檔（同 `tempfile.NamedTemporaryFile(delete=False)`），回傳路徑。 -/
def tempFile (pfx : String := "tmp") (suffix : String := "") : IO Path := do
  let base ← tempBase
  for attempt in List.range 100 do
    let stamp ← IO.monoNanosNow
    let candidate := base / s!"{pfx}{stamp}-{attempt}{suffix}"
    if !(← candidate.exists) then
      candidate.writeText ""
      return candidate
  throw (IO.userError "tempFile: 無法建立唯一暫存檔")

/-- 建立唯一暫存目錄（同 `tempfile.mkdtemp`），回傳路徑。 -/
def tempDir (pfx : String := "tmp") : IO Path := do
  let base ← tempBase
  for attempt in List.range 100 do
    let stamp ← IO.monoNanosNow
    let candidate := base / s!"{pfx}{stamp}-{attempt}"
    if !(← candidate.exists) then
      candidate.mkdir
      return candidate
  throw (IO.userError "tempDir: 無法建立唯一暫存目錄")

end Path
end Lib
