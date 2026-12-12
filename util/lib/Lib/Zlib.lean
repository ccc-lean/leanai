/-! # Zlib：DEFLATE (RFC 1951) / zlib (RFC 1950) 解壓與壓縮

- 解壓採用與 zlib 參考實作 puff 相同的規範霍夫曼解碼演算法。
- 壓縮：LZ77（雜湊鏈查找重複字串，視窗 32 KiB，匹配長度 3..258，每個位置最多檢查 8 個候選）；
  霍夫曼採固定（塊類型 01）與動態（塊類型 10，碼長受限於 15 位）兩者取較小者。 -/

namespace Lib.Zlib

/-! ## 解壓端 -/

/-- 規範霍夫曼表：`counts[len]` 為碼長 len 的符號數，`symbols` 按碼長、符號值排序。 -/
structure Huff where
  counts  : Array Nat
  symbols : Array Nat

def Huff.build (lengths : Array Nat) : Huff := Id.run do
  let mut counts := Array.replicate 16 0
  for l in lengths do
    counts := counts.modify l (· + 1)
  let mut offs := Array.replicate 16 0
  for len in [1:15] do
    offs := offs.setIfInBounds (len + 1) (offs[len]! + counts[len]!)
  let total := lengths.foldl (fun a l => if l != 0 then a + 1 else a) 0
  let mut symbols := Array.replicate total 0
  for sym in [0:lengths.size] do
    let l := lengths[sym]!
    if l != 0 then
      symbols := symbols.setIfInBounds offs[l]! sym
      offs := offs.setIfInBounds l (offs[l]! + 1)
  return { counts := counts, symbols := symbols }

/-- 讀取一個位元（LSB 優先），返回 (位元, 新位置)。 -/
def getBit (bs : ByteArray) (bp : Nat) : Except String (Nat × Nat) :=
  if bp / 8 >= bs.size then throw "DEFLATE 資料不完整"
  else .ok (((bs.get! (bp / 8)).toNat >>> (bp % 8)) &&& 1, bp + 1)

/-- 讀取 n 個位元（LSB 優先）。 -/
def getBits (bs : ByteArray) : Nat → Nat → Except String (Nat × Nat)
  | 0, bp => .ok (0, bp)
  | n + 1, bp => do
    let (b, bp1) ← getBit bs bp
    let (v, bp2) ← getBits bs n bp1
    return (b ||| (v <<< 1), bp2)

partial def decodeLoop (bs : ByteArray) (h : Huff) (len code first index bp : Nat) :
    Except String (Nat × Nat) := do
  if len > 15 then throw "無效的霍夫曼編碼"
  let (bit, bp') ← getBit bs bp
  let code' := code ||| bit
  let count := h.counts[len]!
  if (code' : Int) - (count : Int) < (first : Int) then
    return (h.symbols[index + (code' - first)]!, bp')
  else
    decodeLoop bs h (len + 1) (code' * 2) ((first + count) * 2) (index + count) bp'

def decodeSym (bs : ByteArray) (h : Huff) (bp : Nat) : Except String (Nat × Nat) :=
  decodeLoop bs h 1 0 0 0 bp

def lbase : Array Nat := #[3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
def lext : Array Nat := #[0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
def dbase : Array Nat := #[1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
def dext : Array Nat := #[0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
def clOrder : Array Nat := #[16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

def fixedHuff : Huff :=
  Huff.build ((Array.range 288).map fun i =>
    if i < 144 then 8 else if i < 256 then 9 else if i < 280 then 7 else 8)
def fixedDist : Huff := Huff.build (Array.replicate 30 5)

/-- 解碼一個塊中的符號直到 end-of-block(256)。 -/
partial def codesLoop (bs : ByteArray) (lit dist : Huff) (bp : Nat) (out : Array UInt8) :
    Except String (Nat × Array UInt8) := do
  let (sym, bp1) ← decodeSym bs lit bp
  if sym < 256 then
    codesLoop bs lit dist bp1 (out.push sym.toUInt8)
  else if sym == 256 then
    return (bp1, out)
  else do
    let li := sym - 257
    if li >= 29 then throw "無效的長度碼"
    let (le, bp2) ← getBits bs lext[li]! bp1
    let len := lbase[li]! + le
    let (ds, bp3) ← decodeSym bs dist bp2
    if ds >= 30 then throw "無效的距離碼"
    let (de, bp4) ← getBits bs dext[ds]! bp3
    let d := dbase[ds]! + de
    if d > out.size then throw "距離超出已解壓範圍"
    let mut o := out
    for _ in [0:len] do
      o := o.push o[o.size - d]!
    codesLoop bs lit dist bp4 o

/-- 動態霍夫曼表。 -/
def readDynamic (bs : ByteArray) (bp0 : Nat) : Except String (Huff × Huff × Nat) := do
  let (hlit0, b1) ← getBits bs 5 bp0
  let (hdist0, b2) ← getBits bs 5 b1
  let (hclen0, b3) ← getBits bs 4 b2
  let hlit := hlit0 + 257
  let hdist := hdist0 + 1
  let hclen := hclen0 + 4
  let mut bp := b3
  let mut clLens : Array Nat := Array.replicate 19 0
  for i in [0:hclen] do
    let (v, nb) ← getBits bs 3 bp
    bp := nb
    clLens := clLens.setIfInBounds clOrder[i]! v
  let clHuff := Huff.build clLens
  let total := hlit + hdist
  let mut lens : Array Nat := Array.mkEmpty total
  for _ in [0:total] do
    if lens.size >= total then break
    let (sym, nb) ← decodeSym bs clHuff bp
    bp := nb
    if sym < 16 then
      lens := lens.push sym
    else if sym == 16 then
      let (r, nb2) ← getBits bs 2 bp
      bp := nb2
      let prev := if lens.size > 0 then lens[lens.size - 1]! else 0
      for _ in [0:r + 3] do
        lens := lens.push prev
    else if sym == 17 then
      let (r, nb2) ← getBits bs 3 bp
      bp := nb2
      for _ in [0:r + 3] do
        lens := lens.push 0
    else
      let (r, nb2) ← getBits bs 7 bp
      bp := nb2
      for _ in [0:r + 11] do
        lens := lens.push 0
  if lens.size != total then throw "代碼長度表溢出"
  return (Huff.build (lens.extract 0 hlit), Huff.build (lens.extract hlit total), bp)

/-- 未壓縮塊（類型 0）。 -/
def storedBlock (bs : ByteArray) (bp : Nat) (out : Array UInt8) : Except String (Nat × Array UInt8) := do
  let pos := (bp + 7) / 8
  if pos + 4 > bs.size then throw "stored 塊頭部不完整"
  let len := (bs.get! pos).toNat + (bs.get! (pos + 1)).toNat * 256
  if pos + 4 + len > bs.size then throw "stored 塊資料不完整"
  let mut o := out
  for i in [0:len] do
    o := o.push (bs.get! (pos + 4 + i))
  return ((pos + 4 + len) * 8, o)

partial def inflateLoop (bs : ByteArray) (bp : Nat) (out : Array UInt8) : Except String (Array UInt8) := do
  let (final, b1) ← getBit bs bp
  let (typ, b2) ← getBits bs 2 b1
  let (bp', out') ←
    if typ == 0 then storedBlock bs b2 out
    else if typ == 1 then codesLoop bs fixedHuff fixedDist b2 out
    else if typ == 2 then do
      let (lit, dist, b3) ← readDynamic bs b2
      codesLoop bs lit dist b3 out
    else throw "無效的 DEFLATE 塊類型"
  if final == 1 then return out' else inflateLoop bs bp' out'

/-- 解壓 zlib 資料流（含 2 位元組頭部，忽略尾部 Adler-32）。 -/
def zlibDecompress (bs : ByteArray) : Except String ByteArray := do
  if bs.size < 2 then throw "zlib 資料太短"
  let cmf := (bs.get! 0).toNat
  let flg := (bs.get! 1).toNat
  if (cmf &&& 15) != 8 then throw "不支援的壓縮方法"
  if (cmf * 256 + flg) % 31 != 0 then throw "zlib 頭部校驗失敗"
  if (flg &&& 32) != 0 then throw "不支援預設字典"
  let out ← inflateLoop (bs.extract 2 bs.size) 0 #[]
  return ByteArray.mk out

/-! ## 壓縮端 -/

def adler32 (bytes : Array UInt8) : Nat := Id.run do
  let mut a := 1
  let mut b := 0
  for x in bytes do
    a := (a + x.toNat) % 65521
    b := (b + a) % 65521
  return b * 65536 + a

/-- 三位元組雜湊（15 位）。要求 `i + 2 < data.size`。 -/
def hash3 (data : Array UInt8) (i : Nat) : Nat :=
  ((data[i]!.toNat <<< 10) ^^^ (data[i + 1]!.toNat <<< 5) ^^^ data[i + 2]!.toNat) &&& 0x7FFF

/-- LZ77 分析：輸出 token 序列；字面量為 (0, 位元組值)，匹配為 (長度, 距離)。
雜湊鏈的插入直接在循環內原地完成，避免元組返回造成陣列複製。 -/
def lz77 (data : Array UInt8) : Array (Nat × Nat) := Id.run do
  let n := data.size
  let mut head : Array Nat := Array.replicate 32768 0
  let mut prev : Array Nat := Array.replicate n 0
  let mut toks : Array (Nat × Nat) := Array.mkEmpty n
  let mut i := 0
  for _ in [0:n] do
    if i >= n then break
    let mut bestLen := 0
    let mut bestDist := 0
    if i + 2 < n then
      let mut cand := head[hash3 data i]!
      for _ in [0:8] do
        if cand == 0 then break
        let p := cand - 1
        if i - p > 32768 then break
        let mut l := 0
        for _ in [0:258] do
          if i + l >= n then break
          if data[p + l]! != data[i + l]! then break
          l := l + 1
        if l > bestLen then
          bestLen := l
          bestDist := i - p
        cand := prev[p]!
    let step := if bestLen >= 3 then bestLen else 1
    if bestLen >= 3 then
      toks := toks.push (bestLen, bestDist)
    else
      toks := toks.push (0, data[i]!.toNat)
    for k in [0:step] do
      let pos := i + k
      if pos + 2 < n then
        let h := hash3 data pos
        prev := prev.setIfInBounds pos head[h]!
        head := head.setIfInBounds h (pos + 1)
    i := i + step
  return toks

/-- 寫入 n 個位元（LSB 優先）。狀態以參數傳遞，避免輸出陣列被複製。 -/
def putBits (acc nb : Nat) (out : Array UInt8) (v n : Nat) : Nat × Nat × Array UInt8 := Id.run do
  let mut a := acc ||| (v <<< nb)
  let mut b := nb + n
  let mut o := out
  for _ in [0:4] do
    if b >= 8 then
      o := o.push (UInt8.ofNat (a % 256))
      a := a / 256
      b := b - 8
  return (a, b, o)

/-- 霍夫曼碼需要 MSB 優先寫入，因此先做位元反轉。 -/
def revBits (code len : Nat) : Nat := Id.run do
  let mut r := 0
  let mut c := code
  for _ in [0:len] do
    r := r * 2 + (c &&& 1)
    c := c >>> 1
  return r

/-- 固定霍夫曼的文字/長度碼：(碼值, 碼長)。 -/
def fixedLit (sym : Nat) : Nat × Nat :=
  if sym < 144 then (0x30 + sym, 8)
  else if sym < 256 then (0x190 + (sym - 144), 9)
  else if sym < 280 then (sym - 256, 7)
  else (0xC0 + (sym - 280), 8)

/-- 長度所在的長度碼索引（0..28）。 -/
def lenCode (len : Nat) : Nat := Id.run do
  let mut li := 0
  for k in [0:29] do
    if lbase[k]! ≤ len then li := k
  return li

/-- 距離所在的距離碼索引（0..29）。 -/
def distCode (d : Nat) : Nat := Id.run do
  let mut ds := 0
  for k in [0:30] do
    if dbase[k]! ≤ d then ds := k
  return ds

/-- 以單一固定霍夫曼塊輸出 token 序列。 -/
def emitFixed (toks : Array (Nat × Nat)) : Array UInt8 := Id.run do
  let mut acc := 0
  let mut nb := 0
  let mut out : Array UInt8 := Array.mkEmpty (toks.size * 2 + 16)
  -- BFINAL = 1, BTYPE = 01 (固定霍夫曼)
  let (a0, b0, o0) := putBits acc nb out 1 1
  let (a1, b1, o1) := putBits a0 b0 o0 1 2
  acc := a1; nb := b1; out := o1
  for t in toks do
    let a := t.1
    let b := t.2
    if a == 0 then
      let (c, l) := fixedLit b
      let (x, y, z) := putBits acc nb out (revBits c l) l
      acc := x; nb := y; out := z
    else
      let li := lenCode a
      let (c, l) := fixedLit (257 + li)
      let (x1, y1, z1) := putBits acc nb out (revBits c l) l
      let (x2, y2, z2) := putBits x1 y1 z1 (a - lbase[li]!) lext[li]!
      let ds := distCode b
      let (x3, y3, z3) := putBits x2 y2 z2 (revBits ds 5) 5
      let (x4, y4, z4) := putBits x3 y3 z3 (b - dbase[ds]!) dext[ds]!
      acc := x4; nb := y4; out := z4
  let (c, l) := fixedLit 256
  let (x, y, z) := putBits acc nb out (revBits c l) l
  acc := x; nb := y; out := z
  if nb > 0 then
    out := out.push (UInt8.ofNat acc)
  return out

/-- 霍夫曼建樹：返回每個符號的碼長（未做長度限制）。 -/
def buildLens (f : Array Nat) : Array Nat := Id.run do
  let mut lens := Array.replicate f.size 0
  let mut nodes : Array (Nat × Array Nat) := #[]
  for i in [0:f.size] do
    if f[i]! > 0 then nodes := nodes.push (f[i]!, #[i])
  if nodes.size == 1 then
    lens := lens.setIfInBounds nodes[0]!.2[0]! 1
  for _ in [0:f.size] do
    if nodes.size <= 1 then break
    let mut i1 := 0
    for j in [1:nodes.size] do
      if nodes[j]!.1 < nodes[i1]!.1 then i1 := j
    let mut i2 := if i1 == 0 then 1 else 0
    for j in [0:nodes.size] do
      if j != i1 && nodes[j]!.1 < nodes[i2]!.1 then i2 := j
    let a := nodes[i1]!
    let b := nodes[i2]!
    for sym in a.2 do lens := lens.setIfInBounds sym (lens[sym]! + 1)
    for sym in b.2 do lens := lens.setIfInBounds sym (lens[sym]! + 1)
    let mut rest : Array (Nat × Array Nat) := #[]
    for j in [0:nodes.size] do
      if j != i1 && j != i2 then rest := rest.push nodes[j]!
    nodes := rest.push (a.1 + b.1, a.2 ++ b.2)
  return lens

/-- 長度受限的霍夫曼碼長：若最長碼超過 limit，則壓平頻率後重試。 -/
def huffLengths (f : Array Nat) (limit : Nat) : Array Nat := Id.run do
  let mut g := f
  for _ in [0:24] do
    let lens := buildLens g
    if lens.foldl max 0 <= limit then return lens
    g := g.map fun x => if x > 0 then x / 2 + 1 else 0
  return buildLens g

/-- 由碼長生成規範霍夫曼碼（RFC 1951 第 3.2.2 節）。 -/
def canonCodes (lens : Array Nat) : Array Nat := Id.run do
  let mut blCount := Array.replicate 16 0
  for l in lens do
    if l > 0 then blCount := blCount.setIfInBounds l (blCount[l]! + 1)
  let mut nextCode := Array.replicate 16 0
  let mut code := 0
  for bits in [1:16] do
    code := (code + blCount[bits - 1]!) * 2
    nextCode := nextCode.setIfInBounds bits code
  let mut codes := Array.replicate lens.size 0
  for n in [0:lens.size] do
    let l := lens[n]!
    if l != 0 then
      codes := codes.setIfInBounds n nextCode[l]!
      nextCode := nextCode.setIfInBounds l (nextCode[l]! + 1)
  return codes

def lastNz (a : Array Nat) : Nat :=
  (Array.range a.size).foldl (fun acc i => if a[i]! != 0 then i else acc) 0

/-- 以單一動態霍夫曼塊輸出 token 序列（塊類型 10）。 -/
def emitDynamic (toks : Array (Nat × Nat)) : Array UInt8 := Id.run do
  -- 1. 統計頻率（EOB 與符號 0、距離符號 0 各加一，確保至少兩個碼）
  let mut lf := Array.replicate 286 0
  let mut df := Array.replicate 30 0
  lf := lf.setIfInBounds 0 (lf[0]! + 1)
  lf := lf.setIfInBounds 256 (lf[256]! + 1)
  df := df.setIfInBounds 0 (df[0]! + 1)
  for t in toks do
    if t.1 == 0 then
      lf := lf.setIfInBounds t.2 (lf[t.2]! + 1)
    else
      let li := lenCode t.1
      let ds := distCode t.2
      lf := lf.setIfInBounds (257 + li) (lf[257 + li]! + 1)
      df := df.setIfInBounds ds (df[ds]! + 1)
  -- 2. 碼長（文字/長度 ≤15，距離 ≤15）
  let litLens := huffLengths lf 15
  let distLens := huffLengths df 15
  let numLit := max 257 (lastNz litLens + 1)
  let numDist := max 1 (lastNz distLens + 1)
  let seq : Array Nat := (litLens.extract 0 numLit) ++ (distLens.extract 0 numDist)
  -- 3. 碼長本身用霍夫曼編碼（代碼長度字母表，碼長 ≤7），不做游程編碼
  let mut clF := Array.replicate 19 0
  for l in seq do
    clF := clF.setIfInBounds l (clF[l]! + 1)
  let clLens := huffLengths clF 7
  let mut hclen := 4
  for i in [0:19] do
    if clLens[clOrder[i]!]! != 0 then hclen := max hclen (i + 1)
  let clCodes := canonCodes clLens
  let litCodes := canonCodes litLens
  let distCodes := canonCodes distLens
  -- 4. 寫出
  let mut acc := 0
  let mut nb := 0
  let mut out : Array UInt8 := Array.mkEmpty (toks.size + 64)
  let (a0, b0, o0) := putBits acc nb out 1 1          -- BFINAL = 1
  let (a1, b1, o1) := putBits a0 b0 o0 2 2            -- BTYPE = 10 (動態)
  let (a2, b2, o2) := putBits a1 b1 o1 (numLit - 257) 5
  let (a3, b3, o3) := putBits a2 b2 o2 (numDist - 1) 5
  let (a4, b4, o4) := putBits a3 b3 o3 (hclen - 4) 4
  acc := a4; nb := b4; out := o4
  for i in [0:hclen] do
    let (x, y, z) := putBits acc nb out clLens[clOrder[i]!]! 3
    acc := x; nb := y; out := z
  for l in seq do
    let (x, y, z) := putBits acc nb out (revBits clCodes[l]! clLens[l]!) clLens[l]!
    acc := x; nb := y; out := z
  for t in toks do
    let a := t.1
    let b := t.2
    if a == 0 then
      let (x, y, z) := putBits acc nb out (revBits litCodes[b]! litLens[b]!) litLens[b]!
      acc := x; nb := y; out := z
    else
      let li := lenCode a
      let sym := 257 + li
      let (x1, y1, z1) := putBits acc nb out (revBits litCodes[sym]! litLens[sym]!) litLens[sym]!
      let (x2, y2, z2) := putBits x1 y1 z1 (a - lbase[li]!) lext[li]!
      let ds := distCode b
      let (x3, y3, z3) := putBits x2 y2 z2 (revBits distCodes[ds]! distLens[ds]!) distLens[ds]!
      let (x4, y4, z4) := putBits x3 y3 z3 (b - dbase[ds]!) dext[ds]!
      acc := x4; nb := y4; out := z4
  let (x, y, z) := putBits acc nb out (revBits litCodes[256]! litLens[256]!) litLens[256]!
  acc := x; nb := y; out := z
  if nb > 0 then
    out := out.push (UInt8.ofNat acc)
  return out

/-- zlib 壓縮：CMF/FLG 頭部 + DEFLATE 資料（固定與動態霍夫曼取較小者）+ Adler-32。 -/
def zlibCompress (data : Array UInt8) : Array UInt8 :=
  let a := adler32 data
  let toks := lz77 data
  let fixedBody := emitFixed toks
  let dynBody := emitDynamic toks
  let body := if dynBody.size < fixedBody.size then dynBody else fixedBody
  #[0x78, 0x9C] ++ body ++
    #[UInt8.ofNat (a / 16777216 % 256), UInt8.ofNat (a / 65536 % 256),
      UInt8.ofNat (a / 256 % 256), UInt8.ofNat (a % 256)]

end Lib.Zlib
