/-! # Data.Tokenizer：byte-level BPE tokenizer（roadmap7 #9）

GPT-2 式 byte-level BPE：基礎字彙是 256 個位元組，merge 逐步把常見的
位元組對合成新 token。因為運作在 UTF-8 位元組上，任意 Unicode 文字
（CJK、emoji、換行）都能精確 roundtrip，不需要 unk token。這也是之後
LLM 推論（roadmap7 #8）載入公開權重時需要的 tokenizer 形式。

## Pre-tokenization（與 GPT-2 的差異）

GPT-2 用 regex 切 chunk 再在 chunk 內做 BPE（merge 不跨 chunk 邊界）。
這裡手寫等價掃描器（尚無 regex 函式庫），規則：

- chunk = 可選的單一前導空格 `' '` + 同類字元的 maximal run，
  類別分 letter / digit / other（標點符號等）。
- 空白 run 自成 chunk；但若 run 以單一空格結尾且後面接非空白，
  該空格改歸下一個 chunk（即 `"a  b"` → `"a"`, `" "`, `" b"`，同 GPT-2）。
- 與 GPT-2 regex 的差異：不處理英文縮寫（`'s`、`'re` 等會切成
  `'` + `s` 兩類 run）；letter 類別用 ASCII 字母 + 常用 Unicode 區段
  （Latin Extended、Greek、Cyrillic、kana、CJK、Hangul）近似 `\p{L}`，
  其餘非空白字元（含 emoji）歸 other；digit 只認 ASCII `0-9`；
  空白只認 ASCII 空白字元。

## 訓練

先 pre-tokenize 全語料、統計 chunk 頻率（word-frequency），之後每輪
在「唯一 chunk × 頻率」上計數相鄰 pair，選頻率最高者 merge。
平手規則（deterministic）：頻率相同時取 `(a, b)` 字典序最小者。
pair 計數用 `vocabSize²` 的 Nat 陣列索引（`a * vocabSize + b`）加
touched 清單重置，避免每輪 HashMap 計數。`minFreq`（預設 2）以下
的 pair 不 merge，提早停止。

id 配置：`0..255` 位元組、`256..256+merges-1` merge token、
其後依序是 special tokens（如 `<|endoftext|>`）。

## 存檔格式

GPT-2 `merges.txt` 相容格式：第一行 `#version: 0.2`，之後每行
`tokenA tokenB`，token 以 GPT-2 的 bytes-to-unicode 對映寫成可列印
字串。special tokens 以 `#special: <|endoftext|>` 註解行記錄
（GPT-2 原格式沒有這行，是我們的擴充；載入時忽略其他 `#` 行）。
-/

namespace Data

/-- BPE tokenizer：merges 依學習順序，vocab[id] 是該 token 的位元組串，
specials 的 id 接在 vocab 之後。 -/
structure Tokenizer where
  merges : Array (Nat × Nat)
  vocab : Array ByteArray
  specials : Array String
  /-- (pairKey, rank) 依 pairKey 排序的表，供 encode 二分搜尋。
      pairKey = a * 2^32 + b。 -/
  rankTable : Array (Nat × Nat)
  deriving Inhabited

namespace Tokenizer

/-! ## 字元分類與 pre-tokenization -/

/-- letter 類別：ASCII 字母 + 常用 Unicode 字母區段（近似 `\p{L}`）。 -/
def isLetterC (c : Char) : Bool :=
  c.isAlpha ||
  (let n := c.toNat
   (0x00C0 ≤ n && n ≤ 0x024F) ||  -- Latin Extended
   (0x0370 ≤ n && n ≤ 0x03FF) ||  -- Greek
   (0x0400 ≤ n && n ≤ 0x04FF) ||  -- Cyrillic
   (0x3040 ≤ n && n ≤ 0x30FF) ||  -- Hiragana / Katakana
   (0x3400 ≤ n && n ≤ 0x9FFF) ||  -- CJK
   (0xAC00 ≤ n && n ≤ 0xD7AF))    -- Hangul

def isDigitC (c : Char) : Bool := '0' ≤ c && c ≤ '9'

def isWsC (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\x0b' || c == '\x0c'

/-- 0 = letter，1 = digit，2 = other，3 = whitespace。 -/
def classOf (c : Char) : Nat :=
  if isLetterC c then 0
  else if isDigitC c then 1
  else if isWsC c then 3
  else 2

private def charsToString (cs : Array Char) : String :=
  cs.foldl (fun s c => s.push c) ""

/-- 從 `i` 起同類 run 的結束位置（exclusive）。 -/
private def runEnd (cs : Array Char) (i : Nat) (cls : Nat) : Nat := Id.run do
  let mut j := i
  while j < cs.size && classOf cs[j]! == cls do
    j := j + 1
  return j

/-- GPT-2 式 pre-tokenization：切成 chunk 陣列（見檔頭規則說明）。 -/
def pretokenize (text : String) : Array String := Id.run do
  let cs := text.toList.toArray
  let n := cs.size
  let mut out : Array String := #[]
  let mut i := 0
  while i < n do
    let c := cs[i]!
    if c == ' ' && i + 1 < n && classOf cs[i + 1]! != 3 then
      -- 單一前導空格 + 同類 run
      let j := runEnd cs (i + 1) (classOf cs[i + 1]!)
      out := out.push (charsToString (cs.extract i j))
      i := j
    else if classOf c == 3 then
      let j := runEnd cs i 3
      if j < n && cs[j - 1]! == ' ' && j - 1 > i then
        -- 空白 run 的尾隨空格歸下一個 chunk
        out := out.push (charsToString (cs.extract i (j - 1)))
        i := j - 1
      else
        out := out.push (charsToString (cs.extract i j))
        i := j
    else
      let j := runEnd cs i (classOf c)
      out := out.push (charsToString (cs.extract i j))
      i := j
  return out

/-! ## 基礎字彙與建構 -/

/-- 256 個位元組的基礎 vocab。 -/
def baseVocab : Array ByteArray :=
  (Array.range 256).map fun b => ByteArray.mk #[b.toUInt8]

private def pairKey (a b : Nat) : Nat := a * 4294967296 + b

private def mkRankTable (merges : Array (Nat × Nat)) : Array (Nat × Nat) :=
  (merges.mapIdx fun r p => (pairKey p.1 p.2, r)).qsort (fun x y => x.1 < y.1)

/-- 由 merges + specials 組裝 tokenizer（重建 vocab 與 rank 表）。 -/
def ofMerges (merges : Array (Nat × Nat)) (specials : Array String) : Tokenizer :=
  let vocab := merges.foldl
    (fun v p => v.push ((v.getD p.1 ByteArray.empty) ++ (v.getD p.2 ByteArray.empty)))
    baseVocab
  { merges, vocab, specials, rankTable := mkRankTable merges }

/-- 總字彙大小（含 special tokens）。 -/
def vocabSize (tok : Tokenizer) : Nat := tok.vocab.size + tok.specials.size

/-- special token 的 id（若存在）。 -/
def specialId (tok : Tokenizer) (s : String) : Option Nat :=
  tok.specials.findIdx? (· == s) |>.map (· + tok.vocab.size)

/-! ## 訓練 -/

/-- 把 chunk 序列中所有 (a, b) 相鄰對換成 newId（左至右、不重疊）。 -/
private def applyMerge (ids : Array Nat) (a b newId : Nat) : Array Nat := Id.run do
  let mut out : Array Nat := #[]
  let mut i := 0
  while i < ids.size do
    if i + 1 < ids.size && ids[i]! == a && ids[i + 1]! == b then
      out := out.push newId
      i := i + 2
    else
      out := out.push ids[i]!
      i := i + 1
  return out

/-- 語料 → 唯一 chunk（位元組 id 序列）× 頻率。 -/
private def chunkFreqs (texts : Array String) : Array (Array Nat × Nat) :=
  let chunks := texts.foldl (fun acc t => acc ++ pretokenize t) #[]
  let sorted := chunks.qsort (· < ·)
  let grouped := sorted.foldl (fun (acc : Array (String × Nat)) c =>
    match acc.back? with
    | some (s, n) => if s == c then acc.pop.push (s, n + 1) else acc.push (c, 1)
    | none => acc.push (c, 1)) #[]
  grouped.map fun (s, n) => (s.toUTF8.data.map UInt8.toNat, n)

/-- 訓練 byte-level BPE。
`vocabSize` 是含 256 位元組與 specials 的總目標；實際可能較小
（pair 頻率低於 `minFreq` 時提早停止）。 -/
def train (texts : Array String) (vocabSize : Nat)
    (specials : Array String := #["<|endoftext|>"]) (minFreq : Nat := 2) : Tokenizer :=
  let targetMerges := vocabSize - 256 - specials.size
  let maxV := 256 + targetMerges
  let chunks0 := chunkFreqs texts
  -- counts 陣列重用：每輪只重置 touched 的格子
  let rec loop : Nat → Array (Array Nat × Nat) → Array (Nat × Nat) → Array Nat → Tokenizer
    | 0, _, merges, _ => ofMerges merges specials
    | fuel + 1, chunks, merges, counts =>
      -- 計數所有相鄰 pair（加權頻率）
      let (counts, touched) := chunks.foldl (fun (st : Array Nat × Array Nat) cf =>
        let (ids, freq) := cf
        (Array.range (ids.size - 1)).foldl (fun st k =>
          let key := ids[k]! * maxV + ids[k + 1]!
          let old := st.1.getD key 0
          (st.1.set! key (old + freq), if old == 0 then st.2.push key else st.2)) st)
        (counts, #[])
      -- 選最佳 pair：頻率最高，平手取 (a, b) 字典序最小
      let best := touched.foldl (fun (best : Option (Nat × Nat × Nat)) key =>
        let cnt := counts.getD key 0
        let a := key / maxV
        let b := key % maxV
        match best with
        | none => some (cnt, a, b)
        | some (bc, ba, bb) =>
          if cnt > bc || (cnt == bc && (a < ba || (a == ba && b < bb)))
          then some (cnt, a, b) else best) none
      let counts := touched.foldl (fun c key => c.set! key 0) counts
      match best with
      | none => ofMerges merges specials
      | some (cnt, a, b) =>
        if cnt < minFreq then ofMerges merges specials
        else
          let newId := 256 + merges.size
          let chunks := chunks.map fun cf =>
            if cf.1.size < 2 then cf else (applyMerge cf.1 a b newId, cf.2)
          loop fuel chunks (merges.push (a, b)) counts
  loop targetMerges chunks0 #[] (Array.replicate (maxV * maxV) 0)

/-! ## Encode / decode -/

/-- 查 pair 的 merge rank（越小越先 merge），無 merge 則 none。 -/
def rankOf (tok : Tokenizer) (a b : Nat) : Option Nat :=
  let key := pairKey a b
  let table := tok.rankTable
  let rec go : Nat → Nat → Option Nat
    | lo, hi =>
      if lo >= hi then none
      else
        let mid := (lo + hi) / 2
        let (k, r) := table[mid]!
        if k == key then some r
        else if k < key then go (mid + 1) hi
        else go lo mid
  termination_by lo hi => hi - lo
  go 0 table.size

/-- 對單一 chunk 的位元組 id 序列套用 merges（依 rank 由小到大）。 -/
def encodeChunkIds (tok : Tokenizer) (ids0 : Array Nat) : Array Nat :=
  let rec loop : Nat → Array Nat → Array Nat
    | 0, ids => ids
    | fuel + 1, ids =>
      if ids.size < 2 then ids
      else
        -- 找 rank 最小的相鄰 pair
        let best := (Array.range (ids.size - 1)).foldl
          (fun (best : Option (Nat × Nat × Nat)) k =>
            match tok.rankOf ids[k]! ids[k + 1]! with
            | none => best
            | some r =>
              match best with
              | none => some (r, ids[k]!, ids[k + 1]!)
              | some (br, _, _) => if r < br then some (r, ids[k]!, ids[k + 1]!) else best)
          none
        match best with
        | none => ids
        | some (_, a, b) => loop fuel (applyMerge ids a b (256 + (tok.rankOf a b).getD 0))
  loop ids0.size ids0

/-- encode 一段不含 special token 的文字。 -/
def encodePlain (tok : Tokenizer) (text : String) : Array Nat :=
  (pretokenize text).foldl (fun acc chunk =>
    acc ++ tok.encodeChunkIds (chunk.toUTF8.data.map UInt8.toNat)) #[]

/-- 在 chars 中從 `from` 起找 pattern 的首次出現位置。 -/
private def findSub (cs pat : Array Char) (start : Nat) : Option Nat := Id.run do
  if pat.isEmpty || pat.size > cs.size then return none
  let mut i := start
  while i + pat.size ≤ cs.size do
    let mut ok := true
    let mut k := 0
    while k < pat.size && ok do
      if cs[i + k]! != pat[k]! then ok := false
      k := k + 1
    if ok then return some i
    i := i + 1
  return none

/-- encode：special token 字串先切出（最早出現者優先，平手取最長），
其餘片段走一般 BPE。 -/
def encode (tok : Tokenizer) (text : String) : Array Nat :=
  if tok.specials.isEmpty then tok.encodePlain text
  else
    let cs := text.toList.toArray
    let pats := tok.specials.mapIdx fun i s => (s.toList.toArray, tok.vocab.size + i)
    let rec loop : Nat → Nat → Array Nat → Array Nat
      | 0, pos, acc =>
        acc ++ tok.encodePlain (charsToString (cs.extract pos cs.size))
      | fuel + 1, pos, acc =>
        -- 找最早出現的 special（平手取最長 pattern）
        let hit := pats.foldl (fun (best : Option (Nat × Nat × Nat)) (pat, id) =>
          match findSub cs pat pos with
          | none => best
          | some posn =>
            match best with
            | none => some (posn, pat.size, id)
            | some (bat, blen, _) =>
              if posn < bat || (posn == bat && pat.size > blen)
              then some (posn, pat.size, id) else best) none
        match hit with
        | none => acc ++ tok.encodePlain (charsToString (cs.extract pos cs.size))
        | some (posn, len, id) =>
          let acc := acc ++ tok.encodePlain (charsToString (cs.extract pos posn))
          loop fuel (posn + len) (acc.push id)
    loop (cs.size + 1) 0 #[]

/-- decode 成位元組（id 超界的 token 視為空位元組串）。 -/
def decodeBytes (tok : Tokenizer) (ids : Array Nat) : ByteArray :=
  ids.foldl (fun acc id =>
    if id < tok.vocab.size then acc ++ tok.vocab[id]!
    else match tok.specials[id - tok.vocab.size]? with
      | some s => acc ++ s.toUTF8
      | none => acc) ByteArray.empty

/-- decode 成文字；位元組串不是合法 UTF-8 時回傳 none
（由 encode 產生的 id 序列必為合法）。 -/
def decode? (tok : Tokenizer) (ids : Array Nat) : Option String :=
  String.fromUTF8? (tok.decodeBytes ids)

/-- decode 成文字；非法 UTF-8 時回傳空字串（見 `decode?`）。 -/
def decode (tok : Tokenizer) (ids : Array Nat) : String :=
  (tok.decode? ids).getD ""

/-! ## GPT-2 bytes-to-unicode 對映與 merges 存檔 -/

/-- GPT-2 的 bytes_to_unicode：byte → 可列印 Char 的碼點表。 -/
def byteToUnicode : Array Nat := Id.run do
  let mut bs : Array Nat := #[]
  for loHi in [(33, 126), (161, 172), (174, 255)] do
    for b in [loHi.1 : loHi.2 + 1] do
      bs := bs.push b
  let mut table := Array.replicate 256 0
  for b in bs do
    table := table.set! b b
  let mut n := 0
  for b in [0 : 256] do
    if !(bs.contains b) then
      table := table.set! b (256 + n)
      n := n + 1
  return table

/-- 反向表：unicode 碼點 → byte（不在表內者為 256 哨兵）。 -/
def unicodeToByte : Array Nat := Id.run do
  let mut table := Array.replicate 512 256
  for b in [0 : 256] do
    table := table.set! byteToUnicode[b]! b
  return table

/-- token 位元組串 → GPT-2 merges.txt 的字串表示。 -/
def tokenToString (bytes : ByteArray) : String :=
  bytes.data.foldl (fun s b => s.push (Char.ofNat byteToUnicode[b.toNat]!)) ""

/-- merges.txt 字串表示 → 位元組串；含非法字元時 none。 -/
def stringToToken (s : String) : Option ByteArray :=
  s.toList.foldl (fun (acc : Option ByteArray) c =>
    match acc with
    | none => none
    | some bytes =>
      let b := unicodeToByte.getD c.toNat 256
      if b < 256 then some (bytes.push b.toUInt8) else none) (some ByteArray.empty)

/-- 序列化成 merges.txt 格式（見檔頭）。 -/
def toMergesString (tok : Tokenizer) : String :=
  let header := "#version: 0.2\n" ++
    tok.specials.foldl (fun s sp => s ++ "#special: " ++ sp ++ "\n") ""
  header ++ tok.merges.foldl (fun s p =>
    s ++ tokenToString (tok.vocab.getD p.1 ByteArray.empty) ++ " " ++
      tokenToString (tok.vocab.getD p.2 ByteArray.empty) ++ "\n") ""

/-- 解析 merges.txt 格式。 -/
def ofMergesString (content : String) : Except String Tokenizer := do
  let mut specials : Array String := #[]
  let mut merges : Array (Nat × Nat) := #[]
  let mut vocab := baseVocab
  for line in content.splitOn "\n" do
    if line.isEmpty then
      continue
    else if line.startsWith "#special: " then
      specials := specials.push (line.drop 10).toString
    else if line.startsWith "#" then
      continue
    else
      match line.splitOn " " with
      | [sa, sb] =>
        let some ba := stringToToken sa | throw s!"非法 token 字串：{sa}"
        let some bb := stringToToken sb | throw s!"非法 token 字串：{sb}"
        let some a := vocab.findIdx? (· == ba) | throw s!"未知 token：{sa}"
        let some b := vocab.findIdx? (· == bb) | throw s!"未知 token：{sb}"
        merges := merges.push (a, b)
        vocab := vocab.push (ba ++ bb)
      | _ => throw s!"merges 行格式錯誤：{line}"
  return { merges, vocab, specials, rankTable := mkRankTable merges }

def saveMerges (tok : Tokenizer) (path : System.FilePath) : IO Unit :=
  IO.FS.writeFile path tok.toMergesString

def loadMerges (path : System.FilePath) : IO Tokenizer := do
  let content ← IO.FS.readFile path
  match ofMergesString content with
  | .ok tok => return tok
  | .error e => throw (IO.userError e)

/-! ## 簡單 NLP 工具 -/

/-- 英文停用詞（小表）。 -/
def stopwordsEn : Array String :=
  #["the", "a", "an", "and", "or", "of", "to", "in", "is", "it", "for",
    "on", "as", "are", "was", "with", "by", "at", "be", "this", "that",
    "from", "not", "but", "have", "has", "will", "can", "all", "if"]

/-- 中文停用詞（小表）。 -/
def stopwordsZh : Array String :=
  #["的", "了", "是", "在", "和", "與", "或", "也", "都", "就", "而",
    "及", "之", "中", "為", "以", "對", "上", "下", "個", "這", "那",
    "有", "不", "我", "你", "他", "她", "們", "被", "把", "讓", "給"]

private def trimLeadingSpace (s : String) : String :=
  if s.startsWith " " then (s.drop 1).toString else s

/-- 詞頻統計：pre-tokenize 後去前導空格、ASCII 小寫化，
只計含 letter/digit 的 chunk，依頻率降序（平手依詞升序）。 -/
def wordFreq (text : String) : Array (String × Nat) :=
  let words := (pretokenize text).filterMap fun chunk =>
    let w := trimLeadingSpace chunk
    if w.toList.any (fun c => isLetterC c || isDigitC c) then
      some (charsToString (w.toList.toArray.map Char.toLower))
    else none
  let sorted := words.qsort (· < ·)
  let grouped := sorted.foldl (fun (acc : Array (String × Nat)) w =>
    match acc.back? with
    | some (s, n) => if s == w then acc.pop.push (s, n + 1) else acc.push (w, 1)
    | none => acc.push (w, 1)) #[]
  grouped.qsort (fun x y => x.2 > y.2 || (x.2 == y.2 && x.1 < y.1))

/-- 移除停用詞（詞表先小寫化比對）。 -/
def filterStopwords (words : Array String) (stop : Array String) : Array String :=
  words.filter fun w =>
    !(stop.contains (charsToString (w.toList.toArray.map Char.toLower)))

end Tokenizer
end Data
