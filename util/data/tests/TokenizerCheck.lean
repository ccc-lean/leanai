import Data.Tokenizer

/-! Tokenizer 測試：`lake env lean --run util/data/tests/TokenizerCheck.lean`
（需先編譯 Data.Tokenizer 至 util/data/Data/Tokenizer.olean 並把 util/data/
加入 LEAN_PATH；重構後由 Data lib 正式接線。）

期望值來源：toy merges 手算驗證；mixed corpus 的 merges 與 encodings
由同演算法 Python 參考實作（/tmp/bpe_ref.py，規格逐項鏡像）產生並
逐項核對一致。 -/

open Data

def check (name : String) (cond : Bool) : IO Bool := do
  IO.println s!"{if cond then "PASS" else "FAIL"} {name}"
  return cond

def main : IO UInt32 := do
  let mut rs : Array Bool := #[]

  -- 1. pre-tokenization（期望值與 Python 參考一致）
  rs := rs.push (← check "pretok hello world"
    (Tokenizer.pretokenize "hello world" == #["hello", " world"]))
  rs := rs.push (← check "pretok double space"
    (Tokenizer.pretokenize "a  b" == #["a", " ", " b"]))
  rs := rs.push (← check "pretok lean code"
    (Tokenizer.pretokenize "theorem add_zero (n : Nat) : n + 0 = n" ==
      #["theorem", " add", "_", "zero", " (", "n", " :", " Nat", ")",
        " :", " n", " +", " 0", " =", " n"]))
  rs := rs.push (← check "pretok cjk"
    (Tokenizer.pretokenize "你好，世界！hello" ==
      #["你好", "，", "世界", "！", "hello"]))
  rs := rs.push (← check "pretok indent"
    (Tokenizer.pretokenize "  indent\n\tnext line" ==
      #[" ", " indent", "\n\t", "next", " line"]))
  rs := rs.push (← check "pretok contraction split (documented deviation)"
    (Tokenizer.pretokenize "don't stop" == #["don", "'", "t", " stop"]))
  rs := rs.push (← check "pretok alnum split"
    (Tokenizer.pretokenize "abc123def" == #["abc", "123", "def"]))
  rs := rs.push (← check "pretok empty"
    (Tokenizer.pretokenize "" == #[]))

  -- 2. toy corpus 手算 merges："aaabdaaabac"（a=97 b=98 c=99 d=100）
  --    (97,97)×4 → (97,98)×2（與 (256,97) 平手取字典序小）→
  --    (256,257)×2 → (97,99)（全 count 1 取字典序小）
  let toy := Tokenizer.train #["aaabdaaabac"] (256 + 4 + 1) (minFreq := 1)
  rs := rs.push (← check "toy merges hand-computed"
    (toy.merges == #[(97, 97), (97, 98), (256, 257), (97, 99)]))
  rs := rs.push (← check "toy encode"
    (toy.encode "aaabdaaabac" == #[258, 100, 258, 259]))
  rs := rs.push (← check "toy encode aaa (left-to-right merge)"
    (toy.encode "aaa" == #[256, 97]))
  rs := rs.push (← check "toy vocab size incl special" (toy.vocabSize == 261))
  rs := rs.push (← check "toy special id"
    (toy.specialId "<|endoftext|>" == some 260))

  -- 3. mixed corpus：merges 與 encodings 對照 Python 參考實作
  let corpus := #[
    "the quick brown fox jumps over the lazy dog. the dog barks.",
    "theorem add_zero (n : Nat) : n + 0 = n := by simp",
    "theorem zero_add (n : Nat) : 0 + n = n := by simp",
    "你好世界，這是中文測試。中文中文中文。",
    "hello hello hello world world"]
  let tok := Tokenizer.train corpus (256 + 60 + 1) (minFreq := 2)
  rs := rs.push (← check "mixed merges count (minFreq stop)"
    (tok.merges.size == 47))
  rs := rs.push (← check "mixed merges == python reference"
    (tok.merges == #[
      (104, 101), (32, 58), (116, 256), (228, 184), (32, 98), (32, 110),
      (111, 114), (150, 135), (173, 230), (259, 264), (265, 263),
      (101, 114), (108, 108), (109, 112), (256, 268), (270, 111),
      (32, 40), (32, 43), (32, 48), (32, 61), (32, 78), (32, 100),
      (32, 115), (32, 119), (32, 258), (32, 271), (97, 100), (97, 116),
      (101, 109), (105, 269), (108, 100), (111, 103), (122, 267),
      (128, 130), (227, 289), (257, 61), (258, 262), (260, 121),
      (262, 286), (266, 266), (276, 283), (277, 287), (278, 285),
      (279, 294), (282, 100), (288, 111), (292, 284)]))
  rs := rs.push (← check "mixed encode the lazy dog"
    (tok.encode "the lazy dog" == #[258, 32, 108, 97, 122, 121, 297]))
  rs := rs.push (← check "mixed encode theorem"
    (tok.encode "theorem add_zero" == #[302, 32, 300, 95, 301]))
  rs := rs.push (← check "mixed encode cjk"
    (tok.encode "你好世界" ==
      #[228, 189, 160, 229, 165, 189, 259, 150, 231, 149, 140]))
  rs := rs.push (← check "mixed encode hello world"
    (tok.encode "hello world" == #[271, 299]))
  rs := rs.push (← check "mixed encode with special"
    (tok.encode "the<|endoftext|>dog" == #[258, 303, 100, 287]))

  -- 4. roundtrip：任意 Unicode
  let samples := #[
    "", "hello world", "你好，世界！這是中文。", "emoji 🎉🚀✨ test",
    "line1\nline2\r\n\ttabbed", "theorem foo (n : Nat) : n = n := rfl",
    "§ ∀ ∃ λ → ℕ ℤ ℝ", "mixed 中文 English 123 !@#$%",
    "<|endoftext|>", "a<|endoftext|>b<|endoftext|>c",
    "trailing space ", "  leading spaces", "日本語テスト한국어"]
  for s in samples do
    rs := rs.push (← check s!"roundtrip {repr s}"
      (tok.decode (tok.encode s) == s))
  -- 未訓練 tokenizer（只有位元組）也要 roundtrip
  let raw := Tokenizer.ofMerges #[] #[]
  rs := rs.push (← check "roundtrip byte-only tokenizer"
    (raw.decode (raw.encode "中文🎉abc") == "中文🎉abc" &&
     (raw.encode "abc") == #[97, 98, 99]))

  -- 5. special tokens
  rs := rs.push (← check "special decode"
    (tok.decode #[303] == "<|endoftext|>"))
  rs := rs.push (← check "special not split by merges"
    ((tok.encode "<|endoftext|>").size == 1))
  let tok2 := Tokenizer.train corpus (256 + 10 + 2)
    (specials := #["<|endoftext|>", "<|pad|>"])
  rs := rs.push (← check "two specials ids"
    (tok2.specialId "<|endoftext|>" == some 266 &&
     tok2.specialId "<|pad|>" == some 267 &&
     tok2.decode (tok2.encode "x<|pad|>y") == "x<|pad|>y"))

  -- 6. merges 存檔 / 載入 roundtrip（字串與檔案）
  let saved := tok.toMergesString
  match Tokenizer.ofMergesString saved with
  | .error e => rs := rs.push (← check s!"merges parse ({e})" false)
  | .ok tok' =>
    rs := rs.push (← check "merges string roundtrip"
      (tok'.merges == tok.merges && tok'.specials == tok.specials &&
       tok'.encode "theorem add_zero 你好" == tok.encode "theorem add_zero 你好"))
  rs := rs.push (← check "merges header"
    (saved.startsWith "#version: 0.2\n#special: <|endoftext|>\n"))
  let tmpPath : System.FilePath := "/tmp/leanai_tokenizer_merges.txt"
  tok.saveMerges tmpPath
  let tokFile ← Tokenizer.loadMerges tmpPath
  rs := rs.push (← check "merges file roundtrip"
    (tokFile.merges == tok.merges &&
     tokFile.decode (tokFile.encode "hello 世界") == "hello 世界"))
  rs := rs.push (← check "merges parse error on garbage"
    (match Tokenizer.ofMergesString "onlyoneword\n" with
     | .error _ => true | .ok _ => false))

  -- 7. bytes-to-unicode 對映（GPT-2 已知值：' '→'Ġ'(288)，'\n'→'Ċ'(266)）
  rs := rs.push (← check "byteToUnicode space/newline"
    (Tokenizer.byteToUnicode[32]! == 288 &&
     Tokenizer.byteToUnicode[10]! == 266 &&
     Tokenizer.byteToUnicode[97]! == 97))
  rs := rs.push (← check "token string roundtrip"
    (Tokenizer.stringToToken (Tokenizer.tokenToString " hello\n".toUTF8) ==
      some " hello\n".toUTF8))

  -- 8. NLP 工具
  rs := rs.push (← check "wordFreq"
    (Tokenizer.wordFreq "the cat the dog the" ==
      #[("the", 3), ("cat", 1), ("dog", 1)]))
  rs := rs.push (← check "filterStopwords en"
    (Tokenizer.filterStopwords #["the", "cat", "is", "happy"]
      Tokenizer.stopwordsEn == #["cat", "happy"]))
  rs := rs.push (← check "filterStopwords zh"
    (Tokenizer.filterStopwords #["我", "喜歡", "的", "中文"]
      Tokenizer.stopwordsZh == #["喜歡", "中文"]))

  let passed := (rs.filter id).size
  IO.println s!"{passed}/{rs.size} checks passed"
  return if passed == rs.size then 0 else 1
