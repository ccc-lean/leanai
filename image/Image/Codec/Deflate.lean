import Image.Image
import Image.Codec.Inflate

namespace ImgLib

/-! ## DEFLATE 压缩端（RFC 1951）与 zlib 封装（RFC 1950）
- LZ77：哈希链查找重复字串（窗口 32 KiB，匹配长度 3..258，每个位置最多检查 8 个候选）。
- 霍夫曼：固定霍夫曼（块类型 01）与动态霍夫曼（块类型 10，码长受限于 15 位）两者取较小者。 -/

def adler32 (bytes : Array UInt8) : Nat := Id.run do
  let mut a := 1
  let mut b := 0
  for x in bytes do
    a := (a + x.toNat) % 65521
    b := (b + a) % 65521
  return b * 65536 + a

/-- 三字节哈希（15 位）。要求 `i + 2 < data.size`。 -/
def hash3 (data : Array UInt8) (i : Nat) : Nat :=
  ((data[i]!.toNat <<< 10) ^^^ (data[i + 1]!.toNat <<< 5) ^^^ data[i + 2]!.toNat) &&& 0x7FFF

/-- LZ77 分析：输出 token 序列；字面量为 (0, 字节值)，匹配为 (长度, 距离)。
哈希链的插入直接在循环内原地完成，避免元组返回造成数组复制。 -/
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

/-- 写入 n 个比特（LSB 优先）。状态以参数传递，避免输出数组被复制。 -/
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

/-- 霍夫曼码需要 MSB 优先写入，因此先做位反转。 -/
def revBits (code len : Nat) : Nat := Id.run do
  let mut r := 0
  let mut c := code
  for _ in [0:len] do
    r := r * 2 + (c &&& 1)
    c := c >>> 1
  return r

/-- 固定霍夫曼的文字/长度码：(码值, 码长)。 -/
def fixedLit (sym : Nat) : Nat × Nat :=
  if sym < 144 then (0x30 + sym, 8)
  else if sym < 256 then (0x190 + (sym - 144), 9)
  else if sym < 280 then (sym - 256, 7)
  else (0xC0 + (sym - 280), 8)

/-- 长度所在的长度码索引（0..28）。 -/
def lenCode (len : Nat) : Nat := Id.run do
  let mut li := 0
  for k in [0:29] do
    if Inflate.lbase[k]! ≤ len then li := k
  return li

/-- 距离所在的距离码索引（0..29）。 -/
def distCode (d : Nat) : Nat := Id.run do
  let mut ds := 0
  for k in [0:30] do
    if Inflate.dbase[k]! ≤ d then ds := k
  return ds

/-- 以单一固定霍夫曼块输出 token 序列。 -/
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
      let (x2, y2, z2) := putBits x1 y1 z1 (a - Inflate.lbase[li]!) Inflate.lext[li]!
      let ds := distCode b
      let (x3, y3, z3) := putBits x2 y2 z2 (revBits ds 5) 5
      let (x4, y4, z4) := putBits x3 y3 z3 (b - Inflate.dbase[ds]!) Inflate.dext[ds]!
      acc := x4; nb := y4; out := z4
  let (c, l) := fixedLit 256
  let (x, y, z) := putBits acc nb out (revBits c l) l
  acc := x; nb := y; out := z
  if nb > 0 then
    out := out.push (UInt8.ofNat acc)
  return out

/-- 霍夫曼建树：返回每个符号的码长（未做长度限制）。 -/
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

/-- 长度受限的霍夫曼码长：若最长码超过 limit，则压平频率后重试。 -/
def huffLengths (f : Array Nat) (limit : Nat) : Array Nat := Id.run do
  let mut g := f
  for _ in [0:24] do
    let lens := buildLens g
    if lens.foldl max 0 <= limit then return lens
    g := g.map fun x => if x > 0 then x / 2 + 1 else 0
  return buildLens g

/-- 由码长生成规范霍夫曼码（RFC 1951 第 3.2.2 节）。 -/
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

/-- 以单一动态霍夫曼块输出 token 序列（块类型 10）。 -/
def emitDynamic (toks : Array (Nat × Nat)) : Array UInt8 := Id.run do
  -- 1. 统计频率（EOB 与符号 0、距离符号 0 各加一，确保至少两个码）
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
  -- 2. 码长（文字/长度 ≤15，距离 ≤15）
  let litLens := huffLengths lf 15
  let distLens := huffLengths df 15
  let numLit := max 257 (lastNz litLens + 1)
  let numDist := max 1 (lastNz distLens + 1)
  let seq : Array Nat := (litLens.extract 0 numLit) ++ (distLens.extract 0 numDist)
  -- 3. 码长本身用霍夫曼编码（代码长度字母表，码长 ≤7），不做游程编码
  let mut clF := Array.replicate 19 0
  for l in seq do
    clF := clF.setIfInBounds l (clF[l]! + 1)
  let clLens := huffLengths clF 7
  let clOrder : Array Nat := #[16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
  let mut hclen := 4
  for i in [0:19] do
    if clLens[clOrder[i]!]! != 0 then hclen := max hclen (i + 1)
  let clCodes := canonCodes clLens
  let litCodes := canonCodes litLens
  let distCodes := canonCodes distLens
  -- 4. 写出
  let mut acc := 0
  let mut nb := 0
  let mut out : Array UInt8 := Array.mkEmpty (toks.size + 64)
  let (a0, b0, o0) := putBits acc nb out 1 1          -- BFINAL = 1
  let (a1, b1, o1) := putBits a0 b0 o0 2 2            -- BTYPE = 10 (动态)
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
      let (x2, y2, z2) := putBits x1 y1 z1 (a - Inflate.lbase[li]!) Inflate.lext[li]!
      let ds := distCode b
      let (x3, y3, z3) := putBits x2 y2 z2 (revBits distCodes[ds]! distLens[ds]!) distLens[ds]!
      let (x4, y4, z4) := putBits x3 y3 z3 (b - Inflate.dbase[ds]!) Inflate.dext[ds]!
      acc := x4; nb := y4; out := z4
  let (x, y, z) := putBits acc nb out (revBits litCodes[256]! litLens[256]!) litLens[256]!
  acc := x; nb := y; out := z
  if nb > 0 then
    out := out.push (UInt8.ofNat acc)
  return out

/-- zlib 压缩：CMF/FLG 头部 + DEFLATE 数据（固定与动态霍夫曼取较小者）+ Adler-32。 -/
def zlibCompress (data : Array UInt8) : Array UInt8 :=
  let a := adler32 data
  let toks := lz77 data
  let fixedBody := emitFixed toks
  let dynBody := emitDynamic toks
  let body := if dynBody.size < fixedBody.size then dynBody else fixedBody
  #[0x78, 0x9C] ++ body ++
    #[UInt8.ofNat (a / 16777216 % 256), UInt8.ofNat (a / 65536 % 256),
      UInt8.ofNat (a / 256 % 256), UInt8.ofNat (a % 256)]

end ImgLib
