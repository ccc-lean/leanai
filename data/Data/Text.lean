/-! # Data.Text：字元級字彙表與語料工具（原 NN.Text / IRNN.Text 統一抽出） -/

namespace Data

/-- 字元級字彙表：id 即陣列索引。 -/
structure Vocab where
  chars : Array Char
  deriving Inhabited

namespace Vocab

def size (v : Vocab) : Nat := v.chars.size

def encode (v : Vocab) (s : String) : Array Nat :=
  (s.toList.map fun c => (v.chars.findIdx? (· == c)).getD 0).toArray

/-- 句子結束符號（EOS）的 id，即換行字元 '\n'。 -/
def eos (v : Vocab) : Nat := (v.chars.findIdx? (· == '\n')).getD 0

def decode (v : Vocab) (ids : Array Nat) : String :=
  String.join (ids.toList.map fun i => (v.chars.getD i '?').toString)

end Vocab

/-- 由所有行的字元建立字彙表（依首次出現順序去重），並保證包含 EOS 字元 '\n'。 -/
def buildVocab (lines : List String) : Vocab :=
  ⟨(('\n' :: lines.foldl (fun acc l => acc ++ l.toList) ([] : List Char)).eraseDups).toArray⟩

/-- 去除首尾空白（不依賴 `String.trim`，以便跨 Lean 版本使用）。 -/
def trimWs (s : String) : String :=
  let cs := s.toList.dropWhile Char.isWhitespace
  String.join ((cs.reverse.dropWhile Char.isWhitespace).reverse.map Char.toString)

/-- 切行、去除首尾空白與空行。 -/
def loadLines (text : String) : List String :=
  ((text.splitOn "\n").map trimWs).filter (fun l => !l.isEmpty)

end Data
