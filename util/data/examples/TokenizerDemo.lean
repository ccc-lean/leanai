import Data.Tokenizer

/-! Tokenizer demo：在 data/corpus/lean-pretrain.txt 上訓練 vocab 2048
的 byte-level BPE，報告訓練時間與壓縮率。
執行（leanai 根目錄）：先編譯 Data.Tokenizer 至 olean 並加入 LEAN_PATH，
再 `lean --run util/data/examples/TokenizerDemo.lean`（見 TokenizerCheck 檔頭）。
merges 存到 /tmp/leanai_merges.txt（不進 repo）。 -/

open Data

def main : IO Unit := do
  let corpus ← IO.FS.readFile "data/corpus/lean-pretrain.txt"
  let nBytes := corpus.toUTF8.size
  let nChars := corpus.toList.length
  IO.println s!"語料：{nBytes} bytes，{nChars} chars"

  let t0 ← IO.monoMsNow
  let tok := Tokenizer.train #[corpus] 2048
  let t1 ← IO.monoMsNow
  IO.println s!"訓練 vocab 2048：merges {tok.merges.size} 個，耗時 {t1 - t0} ms"

  let ids := tok.encode corpus
  IO.println s!"encode 全語料：{ids.size} tokens"
  IO.println s!"壓縮率：{nBytes.toFloat / ids.size.toFloat} bytes/token，\
    {nChars.toFloat / ids.size.toFloat} chars/token"
  IO.println s!"對照 char-level：{nChars} tokens（1 char/token）；\
    byte-level 無 merge：{nBytes} tokens"
  IO.println s!"roundtrip 全語料：{tok.decode ids == corpus}"

  let sample := "theorem add_comm (a b : Nat) : a + b = b + a := by omega"
  let sids := tok.encode sample
  IO.println s!"範例：{sample}"
  IO.println s!"ids：{sids}"
  IO.println s!"tokens：{sids.map fun id => tok.decode #[id]}"
  IO.println s!"decode 回來：{tok.decode sids}"

  let zh := "你好世界，這是中文測試。"
  IO.println s!"中文範例 ids：{tok.encode zh}（roundtrip {tok.decode (tok.encode zh) == zh}）"

  tok.saveMerges "/tmp/leanai_merges.txt"
  let saved ← IO.FS.readFile "/tmp/leanai_merges.txt"
  IO.println s!"merges 已存 /tmp/leanai_merges.txt（{saved.toUTF8.size} bytes）"
  let tok2 ← Tokenizer.loadMerges "/tmp/leanai_merges.txt"
  IO.println s!"載入後 encode 一致：{tok2.encode sample == sids}"

  IO.println s!"詞頻 top 10：{(Tokenizer.wordFreq corpus).extract 0 10}"
