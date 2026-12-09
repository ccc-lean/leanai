import Image.Image

namespace ImgLib
namespace Inflate

/-! ## DEFLATE (RFC 1951) / zlib (RFC 1950) 解压
采用与 zlib 参考实现 puff 相同的规范霍夫曼解码算法。 -/

/-- 规范霍夫曼表：`counts[len]` 为码长 len 的符号数，`symbols` 按码长、符号值排序。 -/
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

/-- 读取一个比特（LSB 优先），返回 (比特, 新位置)。 -/
def getBit (bs : ByteArray) (bp : Nat) : Except String (Nat × Nat) :=
  if bp / 8 >= bs.size then throw "DEFLATE 数据不完整"
  else .ok (((bs.get! (bp / 8)).toNat >>> (bp % 8)) &&& 1, bp + 1)

/-- 读取 n 个比特（LSB 优先）。 -/
def getBits (bs : ByteArray) : Nat → Nat → Except String (Nat × Nat)
  | 0, bp => .ok (0, bp)
  | n + 1, bp => do
    let (b, bp1) ← getBit bs bp
    let (v, bp2) ← getBits bs n bp1
    return (b ||| (v <<< 1), bp2)

partial def decodeLoop (bs : ByteArray) (h : Huff) (len code first index bp : Nat) :
    Except String (Nat × Nat) := do
  if len > 15 then throw "无效的霍夫曼编码"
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

def fixedLit : Huff :=
  Huff.build ((Array.range 288).map fun i =>
    if i < 144 then 8 else if i < 256 then 9 else if i < 280 then 7 else 8)
def fixedDist : Huff := Huff.build (Array.replicate 30 5)

/-- 解码一个块中的符号直到 end-of-block(256)。 -/
partial def codesLoop (bs : ByteArray) (lit dist : Huff) (bp : Nat) (out : Array UInt8) :
    Except String (Nat × Array UInt8) := do
  let (sym, bp1) ← decodeSym bs lit bp
  if sym < 256 then
    codesLoop bs lit dist bp1 (out.push sym.toUInt8)
  else if sym == 256 then
    return (bp1, out)
  else do
    let li := sym - 257
    if li >= 29 then throw "无效的长度码"
    let (le, bp2) ← getBits bs lext[li]! bp1
    let len := lbase[li]! + le
    let (ds, bp3) ← decodeSym bs dist bp2
    if ds >= 30 then throw "无效的距离码"
    let (de, bp4) ← getBits bs dext[ds]! bp3
    let d := dbase[ds]! + de
    if d > out.size then throw "距离超出已解压范围"
    let mut o := out
    for _ in [0:len] do
      o := o.push o[o.size - d]!
    codesLoop bs lit dist bp4 o

/-- 动态霍夫曼表。 -/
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
  if lens.size != total then throw "代码长度表溢出"
  return (Huff.build (lens.extract 0 hlit), Huff.build (lens.extract hlit total), bp)

/-- 未压缩块（类型 0）。 -/
def storedBlock (bs : ByteArray) (bp : Nat) (out : Array UInt8) : Except String (Nat × Array UInt8) := do
  let pos := (bp + 7) / 8
  if pos + 4 > bs.size then throw "stored 块头部不完整"
  let len := (bs.get! pos).toNat + (bs.get! (pos + 1)).toNat * 256
  if pos + 4 + len > bs.size then throw "stored 块数据不完整"
  let mut o := out
  for i in [0:len] do
    o := o.push (bs.get! (pos + 4 + i))
  return ((pos + 4 + len) * 8, o)

partial def inflateLoop (bs : ByteArray) (bp : Nat) (out : Array UInt8) : Except String (Array UInt8) := do
  let (final, b1) ← getBit bs bp
  let (typ, b2) ← getBits bs 2 b1
  let (bp', out') ←
    if typ == 0 then storedBlock bs b2 out
    else if typ == 1 then codesLoop bs fixedLit fixedDist b2 out
    else if typ == 2 then do
      let (lit, dist, b3) ← readDynamic bs b2
      codesLoop bs lit dist b3 out
    else throw "无效的 DEFLATE 块类型"
  if final == 1 then return out' else inflateLoop bs bp' out'

/-- 解压 zlib 数据流（含 2 字节头部，忽略尾部 Adler-32）。 -/
def zlibDecompress (bs : ByteArray) : Except String ByteArray := do
  if bs.size < 2 then throw "zlib 数据太短"
  let cmf := (bs.get! 0).toNat
  let flg := (bs.get! 1).toNat
  if (cmf &&& 15) != 8 then throw "不支持的压缩方法"
  if (cmf * 256 + flg) % 31 != 0 then throw "zlib 头部校验失败"
  if (flg &&& 32) != 0 then throw "不支持预设字典"
  let out ← inflateLoop (bs.extract 2 bs.size) 0 #[]
  return ByteArray.mk out

end Inflate
end ImgLib
