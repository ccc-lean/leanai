import Lean.Data.Json

/-! # HF tokenizer.json BPE 載入（roadmap7 #8）

SmolLM2 的 tokenizer 規格（tokenizer.json 實查）：
- pre_tokenizer = Sequence [Digits(individual), ByteLevel(use_regex)]
  即先把每個 ASCII 數字切成獨立 piece，其餘段落再跑 GPT-2 regex：
  `'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+`
- model = BPE，vocab 49152、merges 48900，byte-level（bytes_to_unicode）
- added_tokens 17 個 special（<|endoftext|>=0、<|im_start|>=1、<|im_end|>=2 …）
- post_processor = null（不加 bos/eos）

字母/空白分類重用 `Data.Tokenizer.isLetterC/isWsC`（\p{L} 近似區段表）。 -/

namespace LLM

/-- letter 類別（同 Data.Tokenizer.isLetterC，\p{L} 近似區段表；
為獨立連結而內嵌，不 import Data）。 -/
def isLetterC (c : Char) : Bool :=
  c.isAlpha ||
  (let n := c.toNat
   (0x00C0 ≤ n && n ≤ 0x024F) || (0x0370 ≤ n && n ≤ 0x03FF) ||
   (0x0400 ≤ n && n ≤ 0x04FF) || (0x3040 ≤ n && n ≤ 0x30FF) ||
   (0x3400 ≤ n && n ≤ 0x9FFF) || (0xAC00 ≤ n && n ≤ 0xD7AF))

def isWsC (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\x0b' || c == '\x0c' 

structure HFTokenizer where
  vocab : Std.HashMap String Nat
  idToToken : Array String
  ranks : Std.HashMap (String × String) Nat
  added : Array (String × Nat)  -- special token content → id
deriving Inhabited

namespace HFTokenizer

def vocabSize (t : HFTokenizer) : Nat := t.idToToken.size

/-- GPT-2 bytes_to_unicode：byte → 對應 unicode codepoint。 -/
def byteToUnicode : Array Nat := Id.run do
  let mut bs : Array Nat := #[]
  for i in [33:127] do bs := bs.push i
  for i in [161:173] do bs := bs.push i
  for i in [174:256] do bs := bs.push i
  let mut table : Array Nat := Array.replicate 256 0
  for b in bs do table := table.set! b b
  let mut n := 0
  for b in [:256] do
    if table[b]! == 0 then
      table := table.set! b (256 + n)
      n := n + 1
  return table

def unicodeToByte : Array Nat := Id.run do
  let mut table : Array Nat := Array.replicate 512 0
  for b in [:256] do
    table := table.set! byteToUnicode[b]! b
  return table

/-- 載入 tokenizer.json。 -/
def load (path : System.FilePath) : IO HFTokenizer := do
  let content ← IO.FS.readFile path
  let json ← match Lean.Json.parse content with
    | .ok j => pure j
    | .error e => throw (IO.userError s!"tokenizer.json parse: {e}")
  let model ← match json.getObjVal? "model" with
    | .ok m => pure m
    | .error e => throw (IO.userError e)
  let vocabJson ← match model.getObjVal? "vocab" with
    | .ok v => pure v
    | .error e => throw (IO.userError e)
  let vocabObj ← match vocabJson.getObj? with
    | .ok o => pure o
    | .error e => throw (IO.userError e)
  let mut vocab : Std.HashMap String Nat := {}
  let mut maxId := 0
  for (tok, idJson) in vocabObj.toArray do
    match idJson.getNat? with
    | .ok id =>
      vocab := vocab.insert tok id
      if id > maxId then maxId := id
    | .error _ => pure ()
  let mergesJson ← match model.getObjVal? "merges" with
    | .ok m => pure m
    | .error e => throw (IO.userError e)
  let mergesArr ← match mergesJson.getArr? with
    | .ok a => pure a
    | .error e => throw (IO.userError e)
  let mut ranks : Std.HashMap (String × String) Nat := {}
  for i in [:mergesArr.size] do
    match mergesArr[i]!.getStr? with
    | .ok s =>
      -- "A B" 形式（token 內無字面空格，byte 已映射）
      match s.splitOn " " with
      | [a, b] => ranks := ranks.insert (a, b) i
      | _ => pure ()
    | .error _ =>
      -- 新版格式可能是 ["A","B"] 陣列
      match mergesArr[i]!.getArr? with
      | .ok pair =>
        if pair.size == 2 then
          match pair[0]!.getStr?, pair[1]!.getStr? with
          | .ok a, .ok b => ranks := ranks.insert (a, b) i
          | _, _ => pure ()
      | .error _ => pure ()
  let mut added : Array (String × Nat) := #[]
  match json.getObjVal? "added_tokens" with
  | .ok atJson =>
    match atJson.getArr? with
    | .ok arr =>
      for item in arr do
        match item.getObjVal? "content", item.getObjVal? "id" with
        | .ok c, .ok i =>
          match c.getStr?, i.getNat? with
          | .ok content, .ok id =>
            added := added.push (content, id)
            if id > maxId then maxId := id
          | _, _ => pure ()
        | _, _ => pure ()
    | .error _ => pure ()
  | .error _ => pure ()
  let mut idToToken : Array String := Array.replicate (maxId + 1) ""
  for (tok, id) in vocab.toArray do
    idToToken := idToToken.set! id tok
  for (content, id) in added do
    idToToken := idToToken.set! id content
  return ⟨vocab, idToToken, ranks, added⟩

/-! ## Pre-tokenization -/

private def isDigit (c : Char) : Bool := '0' ≤ c && c ≤ '9'

/-- GPT-2 regex 掃描（對單一非數字段落）。回傳 piece 陣列（原始字串）。 -/
private def byteLevelSplit (cs : Array Char) : Array String := Id.run do
  let n := cs.size
  let mut pieces : Array String := #[]
  let mut i := 0
  let contractions : Array String := #["'s", "'t", "'re", "'ve", "'m", "'ll", "'d"]
  while i < n do
    let c := cs[i]!
    -- 1. contractions
    let mut matched := false
    if c == '\'' then
      for pat in contractions do
        let pc := pat.toList.toArray
        if i + pc.size ≤ n && (Array.range pc.size).all (fun k => cs[i+k]! == pc[k]!) then
          pieces := pieces.push pat
          i := i + pc.size
          matched := true
          break
    if matched then continue
    -- 2/3/4. optional space + run of letter / digit / other
    let start := i
    let j0 := if c == ' ' && i + 1 < n then i + 1 else i
    if j0 < n && !isWsC cs[j0]! then
      let cls := if isLetterC cs[j0]! then 0 else if isDigit cs[j0]! then 1 else 2
      let mut j := j0
      while j < n do
        let cj := cs[j]!
        let clsj := if isLetterC cj then 0 else if isDigit cj then 1 else if isWsC cj then 3 else 2
        if clsj != cls then break
        j := j + 1
      pieces := pieces.push (String.ofList (cs.extract start j).toList)
      i := j
      continue
    -- 5. \s+(?!\S)：空白 run，後面不是非空白（或回退一格）
    -- 6. \s+
    if isWsC c then
      let mut j := i
      while j < n && isWsC cs[j]! do j := j + 1
      if j == n then
        pieces := pieces.push (String.ofList (cs.extract i j).toList)
        i := j
      else if j - i ≥ 2 then
        -- 回退：留最後一個空白給下一個 piece（通常是 " word"）
        pieces := pieces.push (String.ofList (cs.extract i (j-1)).toList)
        i := j - 1
      else
        pieces := pieces.push (String.ofList (cs.extract i j).toList)
        i := j
      continue
    -- fallback（不應發生）
    pieces := pieces.push (String.ofList [c])
    i := i + 1
  return pieces

/-- 完整 pre-tokenization：Digits 切分 → ByteLevel regex。 -/
def pretokenize (text : String) : Array String := Id.run do
  let cs := text.toList.toArray
  let mut pieces : Array String := #[]
  let mut i := 0
  while i < cs.size do
    if isDigit cs[i]! then
      pieces := pieces.push (String.ofList [cs[i]!])
      i := i + 1
    else
      let start := i
      while i < cs.size && !isDigit cs[i]! do i := i + 1
      pieces := pieces ++ byteLevelSplit (cs.extract start i)
  return pieces

/-! ## BPE encode / decode -/

private def bpePiece (t : HFTokenizer) (piece : String) : Array Nat := Id.run do
  -- bytes → unicode 字元字串符號
  let bytes := piece.toUTF8
  let mut syms : Array String := bytes.toList.toArray.map
    (fun b => String.ofList [Char.ofNat byteToUnicode[b.toNat]!])
  if syms.size == 0 then return #[]
  -- 依 rank 由小到大反覆合併
  let mut done := false
  while !done && syms.size > 1 do
    let mut bestRank : Option Nat := none
    let mut bestPair : Option (String × String) := none
    for k in [:syms.size - 1] do
      match t.ranks.get? (syms[k]!, syms[k+1]!) with
      | some r =>
        match bestRank with
        | none => bestRank := some r; bestPair := some (syms[k]!, syms[k+1]!)
        | some br => if r < br then bestRank := some r; bestPair := some (syms[k]!, syms[k+1]!)
      | none => pure ()
    match bestPair with
    | none => done := true
    | some (a, b) =>
      let mut next : Array String := #[]
      let mut k := 0
      while k < syms.size do
        if k + 1 < syms.size && syms[k]! == a && syms[k+1]! == b then
          next := next.push (a ++ b)
          k := k + 2
        else
          next := next.push syms[k]!
          k := k + 1
      syms := next
  return syms.map (fun s => t.vocab.getD s 0)

/-- 編碼：先切 special tokens，其餘 pretokenize + BPE。 -/
def encode (t : HFTokenizer) (text : String) : Array Nat := Id.run do
  -- 找最早出現的 special（同位置取最長）
  let mut segments : Array (Bool × String) := #[(false, text)]
  for (content, _) in t.added do
    let mut next : Array (Bool × String) := #[]
    for (isSpecial, seg) in segments do
      if isSpecial then
        next := next.push (isSpecial, seg)
      else
        let parts := (seg.splitOn content).toArray
        for idx in [:parts.size] do
          if idx > 0 then next := next.push (true, content)
          if parts[idx]!.length > 0 then next := next.push (false, parts[idx]!)
    segments := next
  let mut ids : Array Nat := #[]
  for (isSpecial, seg) in segments do
    if isSpecial then
      match t.added.find? (·.1 == seg) with
      | some (_, id) => ids := ids.push id
      | none => pure ()
    else
      for piece in pretokenize seg do
        ids := ids ++ bpePiece t piece
  return ids

/-- 解碼單一 token 為位元組（special 回傳其字面 UTF-8）。 -/
def tokenBytes (t : HFTokenizer) (id : Nat) : ByteArray := Id.run do
  if id ≥ t.idToToken.size then return ByteArray.empty
  let tok := t.idToToken[id]!
  if t.added.any (·.2 == id) then return tok.toUTF8
  let mut bytes : ByteArray := ByteArray.empty
  for c in tok.toList do
    let n := c.toNat
    if n < unicodeToByte.size then
      bytes := bytes.push (unicodeToByte[n]!.toUInt8)
  return bytes

def decode (t : HFTokenizer) (ids : Array Nat) : String := Id.run do
  let mut bytes : ByteArray := ByteArray.empty
  for id in ids do
    bytes := bytes ++ t.tokenBytes id
  return String.fromUTF8! bytes

end HFTokenizer

end LLM
