import Image.Image
import Image.Color
import Image.Codec.JpegTables
import Image.Codec.JpegArith

namespace ImgLib
namespace Jpeg

/-! ## JPEG 编解码（ITU-T T.81 基线顺序模式，8 位精度）
编码：
- 彩色影像转 YCbCr（JFIF 公式），色度做 4:2:0 下采样，MCU 为 16×16；灰阶 MCU 为 8×8。
- 量化表依 IJG 的质量缩放（quality 1..100）；霍夫曼使用标准表（附录 K）。
解码：
- 支持灰阶（1 分量）与 YCbCr（3 分量，任意 1..4 的采样因子），支持重启间隔（DRI）。
- 不支持渐进式（SOF2）、算术编码、12 位精度与多次扫描。 -/

def piF : Float := 3.14159265358979

/-- 正交 DCT 基：B[u*8+x] = C(u)/2 · cos((2x+1)uπ/16)。 -/
def dctBasis : Array Float := Id.run do
  let mut b : Array Float := Array.replicate 64 0.0
  for u in [0:8] do
    for x in [0:8] do
      let cu := if u == 0 then 1.0 / Float.sqrt 2.0 else 1.0
      let v := cu / 2.0 * Float.cos ((2.0 * x.toFloat + 1.0) * u.toFloat * piF / 16.0)
      b := b.setIfInBounds (u * 8 + x) v
  return b

/-- 8×8 正向 DCT（可分离），输入为已减去 128 的样本，输出为自然顺序系数。 -/
def fdct8 (s : Array Float) : Array Float := Id.run do
  let mut tmp : Array Float := Array.replicate 64 0.0
  for y in [0:8] do
    for u in [0:8] do
      let mut acc := 0.0
      for x in [0:8] do
        acc := acc + dctBasis[u * 8 + x]! * s[y * 8 + x]!
      tmp := tmp.setIfInBounds (y * 8 + u) acc
  let mut out : Array Float := Array.replicate 64 0.0
  for v in [0:8] do
    for u in [0:8] do
      let mut acc := 0.0
      for y in [0:8] do
        acc := acc + dctBasis[v * 8 + y]! * tmp[y * 8 + u]!
      out := out.setIfInBounds (v * 8 + u) acc
  return out

/-- 8×8 反向 DCT，输入为自然顺序（已反量化）系数。 -/
def idct8 (f : Array Float) : Array Float := Id.run do
  let mut tmp : Array Float := Array.replicate 64 0.0
  for v in [0:8] do
    for x in [0:8] do
      let mut acc := 0.0
      for u in [0:8] do
        acc := acc + dctBasis[u * 8 + x]! * f[v * 8 + u]!
      tmp := tmp.setIfInBounds (v * 8 + x) acc
  let mut out : Array Float := Array.replicate 64 0.0
  for y in [0:8] do
    for x in [0:8] do
      let mut acc := 0.0
      for v in [0:8] do
        acc := acc + dctBasis[v * 8 + y]! * tmp[v * 8 + x]!
      out := out.setIfInBounds (y * 8 + x) acc
  return out

/-- 四舍五入到整数（保留符号）。 -/
def roundToInt (f : Float) : Int :=
  if f < 0.0 then 0 - Int.ofNat (Float.round (0.0 - f)).toUInt64.toNat
  else Int.ofNat (Float.round f).toUInt64.toNat

/-- IJG 质量缩放量化表（自然顺序）。 -/
def scaleQuant (base : Array Nat) (quality : Nat) : Array Nat :=
  let q := min 100 (max 1 quality)
  let scale := if q < 50 then 5000 / q else 200 - 2 * q
  base.map fun b => min 255 (max 1 ((b * scale + 50) / 100))

/-- 位数（bit length）。 -/
def nbitsNat (n : Nat) : Nat := Id.run do
  let mut c := 0
  let mut v := n
  for _ in [0:16] do
    if v > 0 then
      c := c + 1
      v := v / 2
  return c

def nbitsInt (v : Int) : Nat := nbitsNat v.natAbs

/-- 霍夫曼编码表：symbol → (码值, 码长)。 -/
structure HEnc where
  codes : Array Nat
  sizes : Array Nat
deriving Inhabited

def buildEnc (bits vals : Array Nat) : HEnc := Id.run do
  let mut codes : Array Nat := Array.replicate 256 0
  let mut sizes : Array Nat := Array.replicate 256 0
  let mut code := 0
  let mut k := 0
  for len in [0:16] do
    for _ in [0:bits[len]!] do
      let sym := vals[k]!
      codes := codes.setIfInBounds sym code
      sizes := sizes.setIfInBounds sym (len + 1)
      code := code + 1
      k := k + 1
    code := code * 2
  return { codes := codes, sizes := sizes }

/-- MSB 优先写入 n 位，并处理 0xFF 字节填充（0x00）。状态以参数传递。 -/
def putMSB (acc nb : Nat) (out : Array UInt8) (v n : Nat) : Nat × Nat × Array UInt8 := Id.run do
  let mut a := (acc <<< n) ||| (v &&& ((1 <<< n) - 1))
  let mut b := nb + n
  let mut o := out
  for _ in [0:4] do
    if b >= 8 then
      let byte := (a >>> (b - 8)) &&& 0xFF
      o := o.push byte.toUInt8
      if byte == 0xFF then o := o.push 0
      b := b - 8
      a := a &&& ((1 <<< b) - 1)
  return (a, b, o)

/-- 编码一个 8×8 量化块（自然顺序）。返回新的位写入状态与新的 DC 预测值。 -/
def encodeCoefBlock (acc nb : Nat) (out : Array UInt8) (qc : Array Int) (pred : Int)
    (dc ac : HEnc) : Nat × Nat × Array UInt8 × Int := Id.run do
  let mut a := acc
  let mut b := nb
  let mut o := out
  -- DC：差分的类别码 + 附加位
  let diff := qc[0]! - pred
  let s := nbitsInt diff
  let (a1, b1, o1) := putMSB a b o dc.codes[s]! dc.sizes[s]!
  a := a1; b := b1; o := o1
  if s > 0 then
    let v : Int := if diff < 0 then diff + (Int.ofNat (1 <<< s)) - 1 else diff
    let (a2, b2, o2) := putMSB a b o v.toNat s
    a := a2; b := b2; o := o2
  -- AC：(游程, 类别) 符号 + 附加位
  let mut run := 0
  for k in [1:64] do
    let v := qc[JpegTables.zigzag[k]!]!
    if v == 0 then
      run := run + 1
    else
      for _ in [0:4] do
        if run > 15 then
          let (a3, b3, o3) := putMSB a b o ac.codes[0xF0]! ac.sizes[0xF0]!
          a := a3; b := b3; o := o3
          run := run - 16
      let sz := nbitsInt v
      let rs := run * 16 + sz
      let (a4, b4, o4) := putMSB a b o ac.codes[rs]! ac.sizes[rs]!
      a := a4; b := b4; o := o4
      let bits : Int := if v < 0 then v + (Int.ofNat (1 <<< sz)) - 1 else v
      let (a5, b5, o5) := putMSB a b o bits.toNat sz
      a := a5; b := b5; o := o5
      run := 0
  if run > 0 then
    let (a6, b6, o6) := putMSB a b o ac.codes[0]! ac.sizes[0]!
    a := a6; b := b6; o := o6
  return (a, b, o, qc[0]!)

def u16be (v : Nat) : Array UInt8 :=
  #[UInt8.ofNat (v / 256 % 256), UInt8.ofNat (v % 256)]

def segment (marker : Nat) (payload : Array UInt8) : Array UInt8 :=
  #[0xFF, UInt8.ofNat marker] ++ u16be (payload.size + 2) ++ payload

/-- 取出 8×8 样本块（减去 128）。 -/
def getBlock (p : Array Float) (stride bx byy : Nat) : Array Float := Id.run do
  let mut out : Array Float := Array.mkEmpty 64
  for y in [0:8] do
    for x in [0:8] do
      out := out.push (p[(byy * 8 + y) * stride + bx * 8 + x]! - 128.0)
  return out

def quantBlock (s : Array Float) (q : Array Nat) : Array Int := Id.run do
  let f := fdct8 s
  let mut out : Array Int := Array.mkEmpty 64
  for i in [0:64] do
    out := out.push (roundToInt (f[i]! / q[i]!.toFloat))
  return out

/-- 4:2:0 下采样：2×2 平均。 -/
def subsample2 (p : Array Float) (pw ph : Nat) : Array Float := Id.run do
  let mut out : Array Float := Array.mkEmpty ((pw / 2) * (ph / 2))
  for y in [0:ph / 2] do
    for x in [0:pw / 2] do
      let s := p[(2 * y) * pw + 2 * x]! + p[(2 * y) * pw + 2 * x + 1]!
                + p[(2 * y + 1) * pw + 2 * x]! + p[(2 * y + 1) * pw + 2 * x + 1]!
      out := out.push (s / 4.0)
  return out

def encodeJPEG (img : Image) (quality : Nat := 90) (s444 : Bool := false) : ByteArray := Id.run do
  let nc := if img.channels == 1 then 1 else 3
  let W := img.width
  let H := img.height
  let sub := if nc == 3 && !s444 then 2 else 1
  let mcuS := if nc == 3 then 8 * sub else 8
  let mcusX := (W + mcuS - 1) / mcuS
  let mcusY := (H + mcuS - 1) / mcuS
  let pw := mcusX * mcuS
  let ph := mcusY * mcuS
  -- 1. 取得（填充后的）分量平面
  let mut yP : Array Float := Array.replicate (pw * ph) 0.0
  let mut cbP : Array Float := Array.mkEmpty 0
  let mut crP : Array Float := Array.mkEmpty 0
  if nc == 1 then
    for y in [0:ph] do
      for x in [0:pw] do
        let sx := min x (W - 1)
        let sy := min y (H - 1)
        yP := yP.setIfInBounds (y * pw + x) (img.get sx sy 0).toNat.toFloat
  else
    cbP := Array.replicate (pw * ph) 0.0
    crP := Array.replicate (pw * ph) 0.0
    for y in [0:ph] do
      for x in [0:pw] do
        let sx := min x (W - 1)
        let sy := min y (H - 1)
        let r := (img.get sx sy 0).toNat.toFloat
        let g := (img.get sx sy 1).toNat.toFloat
        let b := (img.get sx sy 2).toNat.toFloat
        let yy := 0.299 * r + 0.587 * g + 0.114 * b
        let cb := 0.0 - 0.168736 * r - 0.331264 * g + 0.5 * b + 128.0
        let cr := 0.5 * r - 0.418688 * g - 0.081312 * b + 128.0
        yP := yP.setIfInBounds (y * pw + x) yy
        cbP := cbP.setIfInBounds (y * pw + x) cb
        crP := crP.setIfInBounds (y * pw + x) cr
  let cbS := if nc == 3 then (if sub == 2 then subsample2 cbP pw ph else cbP) else #[]
  let crS := if nc == 3 then (if sub == 2 then subsample2 crP pw ph else crP) else #[]
  let cst := if sub == 2 then pw / 2 else pw
  -- 2. 量化表与霍夫曼表
  let qL := scaleQuant JpegTables.stdLumQuant quality
  let qC := scaleQuant JpegTables.stdChrQuant quality
  let dcL := buildEnc JpegTables.bits_dc_luminance JpegTables.vals_dc_luminance
  let acL := buildEnc JpegTables.bits_ac_luminance JpegTables.vals_ac_luminance
  let dcC := buildEnc JpegTables.bits_dc_chrominance JpegTables.vals_dc_chrominance
  let acC := buildEnc JpegTables.bits_ac_chrominance JpegTables.vals_ac_chrominance
  -- 3. 头部
  let zzBytes (q : Array Nat) : Array UInt8 :=
    (Array.range 64).map fun k => UInt8.ofNat (q[JpegTables.zigzag[k]!]!)
  let mut hdr : Array UInt8 := #[0xFF, 0xD8]
  hdr := hdr ++ segment 0xE0 (#[0x4A, 0x46, 0x49, 0x46, 0x00, 1, 1, 0, 0, 1, 0, 1, 0, 0])
  hdr := hdr ++ segment 0xDB (#[0] ++ zzBytes qL)
  if nc == 3 then
    hdr := hdr ++ segment 0xDB (#[1] ++ zzBytes qC)
  let sofComps : Array UInt8 :=
    if nc == 1 then #[1, 0x11, 0]
    else if s444 then #[1, 0x11, 0, 2, 0x11, 1, 3, 0x11, 1]
    else #[1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1]
  hdr := hdr ++ segment 0xC0 (#[8] ++ u16be H ++ u16be W ++ #[UInt8.ofNat nc] ++ sofComps)
  let tbl (cls id : Nat) (bits vals : Array Nat) : Array UInt8 :=
    #[UInt8.ofNat (cls * 16 + id)] ++ bits.map UInt8.ofNat ++ vals.map UInt8.ofNat
  let mut dht : Array UInt8 := tbl 0 0 JpegTables.bits_dc_luminance JpegTables.vals_dc_luminance
    ++ tbl 1 0 JpegTables.bits_ac_luminance JpegTables.vals_ac_luminance
  if nc == 3 then
    dht := dht ++ tbl 0 1 JpegTables.bits_dc_chrominance JpegTables.vals_dc_chrominance
      ++ tbl 1 1 JpegTables.bits_ac_chrominance JpegTables.vals_ac_chrominance
  hdr := hdr ++ segment 0xC4 dht
  let sosComps : Array UInt8 :=
    if nc == 1 then #[1, 0x00] else #[1, 0x00, 2, 0x11, 3, 0x11]
  hdr := hdr ++ segment 0xDA (#[UInt8.ofNat nc] ++ sosComps ++ #[0, 63, 0])
  -- 4. 熵编码数据（按 MCU 交错）
  let mut acc := 0
  let mut nb := 0
  let mut out : Array UInt8 := Array.mkEmpty (W * H)
  let mut pY : Int := 0
  let mut pCb : Int := 0
  let mut pCr : Int := 0
  for my in [0:mcusY] do
    for mx in [0:mcusX] do
      if nc == 1 then
        let qc := quantBlock (getBlock yP pw mx my) qL
        let (a1, b1, o1, d1) := encodeCoefBlock acc nb out qc pY dcL acL
        acc := a1; nb := b1; out := o1; pY := d1
      else if sub == 1 then
        let qcy := quantBlock (getBlock yP pw mx my) qL
        let (a1, b1, o1, d1) := encodeCoefBlock acc nb out qcy pY dcL acL
        acc := a1; nb := b1; out := o1; pY := d1
        let qcb := quantBlock (getBlock cbS cst mx my) qC
        let (a2, b2, o2, d2) := encodeCoefBlock acc nb out qcb pCb dcC acC
        acc := a2; nb := b2; out := o2; pCb := d2
        let qcr := quantBlock (getBlock crS cst mx my) qC
        let (a3, b3, o3, d3) := encodeCoefBlock acc nb out qcr pCr dcC acC
        acc := a3; nb := b3; out := o3; pCr := d3
      else
        for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] do
          let qc := quantBlock (getBlock yP pw (2 * mx + i) (2 * my + j)) qL
          let (a1, b1, o1, d1) := encodeCoefBlock acc nb out qc pY dcL acL
          acc := a1; nb := b1; out := o1; pY := d1
        let qcb := quantBlock (getBlock cbS cst mx my) qC
        let (a2, b2, o2, d2) := encodeCoefBlock acc nb out qcb pCb dcC acC
        acc := a2; nb := b2; out := o2; pCb := d2
        let qcr := quantBlock (getBlock crS cst mx my) qC
        let (a3, b3, o3, d3) := encodeCoefBlock acc nb out qcr pCr dcC acC
        acc := a3; nb := b3; out := o3; pCr := d3
  -- 5. 补齐最后一个字节（填 1）
  if nb > 0 then
    let pad := 8 - nb
    let (a4, b4, o4) := putMSB acc nb out ((1 <<< pad) - 1) pad
    acc := a4; nb := b4; out := o4
  return ByteArray.mk (hdr ++ out ++ #[0xFF, 0xD9])

/-! ## 解码 -/

/-- 解码用霍夫曼表：counts[len] 为码长 len 的符号数（1..16），syms 按码值顺序排列。 -/
structure JHuff where
  counts : Array Nat
  syms : Array Nat
deriving Inhabited

def emptyJHuff : JHuff := { counts := Array.replicate 17 0, syms := #[] }

def JHuff.make (bits vals : Array Nat) : JHuff :=
  { counts := #[0] ++ bits, syms := vals }

/-- 去除字节填充与 RST 标记；返回去填充后的数据与扫描结束位置（下一个标记处）。 -/
def unstuffScan (bs : ByteArray) (start : Nat) : ByteArray × Nat := Id.run do
  let mut out : Array UInt8 := Array.mkEmpty (bs.size - start)
  let mut i := start
  for _ in [0:bs.size] do
    if i >= bs.size then break
    let b := bs.get! i
    if b == 0xFF then
      if i + 1 >= bs.size then break
      let nxt := (bs.get! (i + 1)).toNat
      if nxt == 0 then
        out := out.push 0xFF
        i := i + 2
      else if nxt == 0xFF then
        i := i + 1
      else if nxt >= 0xD0 && nxt <= 0xD7 then
        i := i + 2
      else break
    else
      out := out.push b
      i := i + 1
  return (ByteArray.mk out, i)

def getBitM (ent : ByteArray) (bp : Nat) : Except String Nat :=
  if bp / 8 >= ent.size then throw "JPEG 熵编码数据不完整"
  else .ok (((ent.get! (bp / 8)).toNat >>> (7 - bp % 8)) &&& 1)

/-- MSB 优先读取 n 位。 -/
def getBitsM (ent : ByteArray) : Nat → Nat → Except String (Nat × Nat)
  | 0, bp => .ok (0, bp)
  | n + 1, bp => do
    let b ← getBitM ent bp
    let (v, bp2) ← getBitsM ent n (bp + 1)
    return ((b <<< n) ||| v, bp2)

/-- 霍夫曼解码（规范码，逐位累加，与 puff 相同的算法）。 -/
def decodeHuff (ent : ByteArray) (h : JHuff) (bp : Nat) : Except String (Nat × Nat) := do
  let mut code := 0
  let mut first := 0
  let mut index := 0
  let mut bpc := bp
  for len in [1:17] do
    let b ← getBitM ent bpc
    bpc := bpc + 1
    code := code ||| b
    let count := h.counts[len]!
    if code < first + count then
      return (h.syms[index + code - first]!, bpc)
    index := index + count
    first := (first + count) * 2
    code := code * 2
  throw "无效的霍夫曼码"

/-- 附加位扩展：把 s 位的 v 转换为有符号值。 -/
def extendV (v s : Nat) : Int :=
  if s == 0 then 0
  else if v < 2 ^ (s - 1) then Int.ofNat v - Int.ofNat (2 ^ s) + 1
  else Int.ofNat v

/-- 解码一个块，系数写入 coef[base..base+63]（自然顺序）。 -/
def decodeBlock (ent : ByteArray) (bp : Nat) (dcT acT : JHuff) (pred : Int)
    (coef : Array Int) (base : Nat) : Except String (Nat × Int × Array Int) := do
  let (t, bp1) ← decodeHuff ent dcT bp
  let (vb, bp2) ← getBitsM ent t bp1
  let dc := pred + extendV vb t
  let mut cf := coef.setIfInBounds base dc
  let mut bpm := bp2
  let mut k := 1
  let mut eob := false
  for _ in [0:64] do
    if k >= 64 || eob then break
    let (rs, bpa) ← decodeHuff ent acT bpm
    bpm := bpa
    let r := rs >>> 4
    let s := rs &&& 15
    if s == 0 then
      if r == 15 then
        k := k + 16
      else
        eob := true
    else
      k := k + r
      if k >= 64 then throw "AC 系数索引越界"
      let (v, bpb) ← getBitsM ent s bpm
      bpm := bpb
      cf := cf.setIfInBounds (base + JpegTables.zigzag[k]!) (extendV v s)
      k := k + 1
  return (bpm, dc, cf)

structure JComp where
  id : Nat
  h : Nat
  v : Nat
  tq : Nat
  td : Nat := 0
  ta : Nat := 0
deriving Inhabited

/-- 帧级状态：系数在所有扫描之间累积（渐进式需要），最后统一重建。 -/
structure JFrame where
  arith : Bool := false
  prec : Nat := 8
  w : Nat
  hgt : Nat
  comps : Array JComp
  hmax : Nat
  vmax : Nat
  mcusX : Nat
  mcusY : Nat
  offs : Array Nat
  coef : Array Int
deriving Inhabited

def JFrame.make (w hgt : Nat) (comps : Array JComp) (prec : Nat := 8) : JFrame := Id.run do
  let hmax := comps.foldl (fun a c => max a c.h) 1
  let vmax := comps.foldl (fun a c => max a c.v) 1
  let mcusX := (w + 8 * hmax - 1) / (8 * hmax)
  let mcusY := (hgt + 8 * vmax - 1) / (8 * vmax)
  let mut offs : Array Nat := #[]
  let mut total := 0
  for c in comps do
    offs := offs.push total
    total := total + mcusX * c.h * mcusY * c.v * 64
  return { prec := prec, w := w, hgt := hgt, comps := comps, hmax := hmax, vmax := vmax,
           mcusX := mcusX, mcusY := mcusY, offs := offs, coef := Array.replicate total 0 }

/-- DC 首次扫描：差分解码，并左移 Al 位。 -/
def opDCFirst (ent : ByteArray) (bp : Nat) (dcT : JHuff) (al : Nat) (pred : Int)
    (coef : Array Int) (base : Nat) : Except String (Nat × Int × Array Int) := do
  let (t, bp1) ← decodeHuff ent dcT bp
  let (vb, bp2) ← getBitsM ent t bp1
  let p := pred + extendV vb t
  return (bp2, p, coef.setIfInBounds base (p * Int.ofNat (1 <<< al)))

/-- DC 修正扫描：读取一位并加到第 Al 位。 -/
def opDCRefine (ent : ByteArray) (bp : Nat) (al : Nat) (coef : Array Int) (base : Nat) :
    Except String (Nat × Array Int) := do
  let (bit, bp1) ← getBitsM ent 1 bp
  if bit == 1 then
    return (bp1, coef.setIfInBounds base (coef[base]! + Int.ofNat (1 <<< al)))
  else
    return (bp1, coef)

/-- AC 首次扫描（含 EOBRUN）。返回 (位位置, 剩余 EOBRUN, 系数)。 -/
def opACFirst (ent : ByteArray) (bp : Nat) (acT : JHuff) (ss se al : Nat) (eob : Nat)
    (coef : Array Int) (base : Nat) : Except String (Nat × Nat × Array Int) := do
  if eob > 0 then return (bp, eob - 1, coef)
  let mut k := ss
  let mut bpm := bp
  let mut eobOut := 0
  let mut cf := coef
  for _ in [0:64] do
    if k > se then break
    let (rs, b1) ← decodeHuff ent acT bpm
    bpm := b1
    let r := rs >>> 4
    let s := rs &&& 15
    if s != 0 then
      k := k + r
      if k > 63 then throw "AC 系数索引越界"
      let (v, b2) ← getBitsM ent s bpm
      bpm := b2
      cf := cf.setIfInBounds (base + JpegTables.zigzag[k]!) (extendV v s * Int.ofNat (1 <<< al))
      k := k + 1
    else if r == 15 then
      k := k + 16
    else
      let mut e := 1 <<< r
      if r > 0 then
        let (bits, b3) ← getBitsM ent r bpm
        bpm := b3
        e := e + bits
      eobOut := e - 1
      break
  return (bpm, eobOut, cf)

/-- AC 修正扫描（libjpeg 的 decode_mcu_AC_refine 逻辑）。 -/
def opACRefine (ent : ByteArray) (bp : Nat) (acT : JHuff) (ss se al : Nat) (eob : Nat)
    (coef : Array Int) (base : Nat) : Except String (Nat × Nat × Array Int) := do
  let p1 : Int := Int.ofNat (1 <<< al)
  let m1 : Int := 0 - p1
  let mask := 1 <<< al
  let mut k := ss
  let mut bpm := bp
  let mut eobOut := eob
  let mut cf := coef
  if eob == 0 then
    let mut stop := false
    for _ in [0:64] do
      if stop || k > se then break
      let (rs, b1) ← decodeHuff ent acT bpm
      bpm := b1
      let r0 := rs >>> 4
      let s := rs &&& 15
      let mut val : Int := 0
      let mut doLoop := true
      if s != 0 then
        let (bit, b2) ← getBitsM ent 1 bpm
        bpm := b2
        val := if bit == 1 then p1 else m1
      else if r0 != 15 then
        let mut e := 1 <<< r0
        if r0 > 0 then
          let (bits, b3) ← getBitsM ent r0 bpm
          bpm := b3
          e := e + bits
        eobOut := e
        doLoop := false
        stop := true
      if doLoop then
        let mut rr : Int := Int.ofNat r0
        let mut fin := false
        for _ in [0:64] do
          if fin || k > se then break
          let idx := base + JpegTables.zigzag[k]!
          let tc := cf[idx]!
          if tc != 0 then
            let (bit2, b4) ← getBitsM ent 1 bpm
            bpm := b4
            if bit2 == 1 && (tc.natAbs &&& mask) == 0 then
              cf := cf.setIfInBounds idx (if tc >= 0 then tc + p1 else tc + m1)
          else
            rr := rr - 1
            if rr < 0 then fin := true
          if !fin then k := k + 1
        if s != 0 && k <= se then
          cf := cf.setIfInBounds (base + JpegTables.zigzag[k]!) val
        k := k + 1
  if eobOut > 0 then
    for kk in [k:se + 1] do
      let idx := base + JpegTables.zigzag[kk]!
      let tc := cf[idx]!
      if tc != 0 then
        let (bit3, b5) ← getBitsM ent 1 bpm
        bpm := b5
        if bit3 == 1 && (tc.natAbs &&& mask) == 0 then
          cf := cf.setIfInBounds idx (if tc >= 0 then tc + p1 else tc + m1)
    eobOut := eobOut - 1
  return (bpm, eobOut, cf)

/-- 单个块的扫描操作：基线（DC+AC 同一扫描）、渐进式 DC/AC 首次与修正。 -/
def blockOp (ent : ByteArray) (bp : Nat) (c : JComp) (dcT acT : Array JHuff)
    (ss se ah al : Nat) (pred : Int) (eob : Nat) (coef : Array Int) (base : Nat) :
    Except String (Nat × Int × Nat × Array Int) := do
  if ss == 0 then
    let (bp1, pr, cf1) ←
      if ah == 0 then opDCFirst ent bp dcT[c.td]! al pred coef base
      else do
        let (b, cf) ← opDCRefine ent bp al coef base
        pure (b, pred, cf)
    if se > 0 then
      let (bp2, e2, cf2) ← opACFirst ent bp1 acT[c.ta]! 1 se al eob cf1 base
      return (bp2, pr, e2, cf2)
    else
      return (bp1, pr, eob, cf1)
  else
    if ah == 0 then
      let (bp2, e2, cf2) ← opACFirst ent bp acT[c.ta]! ss se al eob coef base
      return (bp2, pred, e2, cf2)
    else
      let (bp2, e2, cf2) ← opACRefine ent bp acT[c.ta]! ss se al eob coef base
      return (bp2, pred, e2, cf2)

/-- 上采样到全分辨率：2×2 时使用与 libjpeg 相同的三角形（fancy）滤波，其余用最近邻。 -/
def upsampleComp (plane : Array Nat) (pw : Nat) (c : JComp) (hmax vmax w hgt : Nat) : Array Nat := Id.run do
  let cw := (w * c.h + hmax - 1) / hmax
  let ch := (hgt * c.v + vmax - 1) / vmax
  let fancy := c.h * 2 == hmax && c.v * 2 == vmax
  let mut out : Array Nat := Array.mkEmpty (w * hgt)
  for y in [0:hgt] do
    for x in [0:w] do
      if fancy then
        let cx := x / 2
        let cy := y / 2
        let ny := if y % 2 == 0 then (if cy > 0 then cy - 1 else 0) else min (cy + 1) (ch - 1)
        let vert (col : Nat) : Nat := 3 * plane[cy * pw + col]! + plane[ny * pw + col]!
        let v :=
          if x % 2 == 0 then
            let left := if cx > 0 then cx - 1 else 0
            (3 * vert cx + vert left + 8) / 16
          else
            let right := min (cx + 1) (cw - 1)
            (3 * vert cx + vert right + 7) / 16
        out := out.push v
      else
        let sx := x * c.h / hmax
        let sy := y * c.v / vmax
        out := out.push plane[sy * pw + sx]!
  return out

/-- 解码一次扫描（基线为一次完整扫描，渐进式为多次）。系数累积到 JFrame 中。 -/
def decodeScanProg (ent : ByteArray) (fr : JFrame) (sc : Array Nat) (ss se ah al ri : Nat)
    (dcT acT : Array JHuff) : Except String JFrame := do
  let nc := fr.comps.size
  let single := sc.size == 1
  let cntX := if single then
      let c := fr.comps[sc[0]!]!
      ((fr.w * c.h + fr.hmax - 1) / fr.hmax + 7) / 8
    else fr.mcusX
  let cntY := if single then
      let c := fr.comps[sc[0]!]!
      ((fr.hgt * c.v + fr.vmax - 1) / fr.vmax + 7) / 8
    else fr.mcusY
  let mut coef := fr.coef
  let mut bp := 0
  let mut preds : Array Int := Array.replicate nc 0
  let mut eob := 0
  for u in [0:cntX * cntY] do
    if ri > 0 && u > 0 && u % ri == 0 then
      bp := (bp + 7) / 8 * 8
      preds := Array.replicate nc 0
      eob := 0
    if single then
      let ci := sc[0]!
      let c := fr.comps[ci]!
      let bplc := fr.mcusX * c.h
      let bx := u % cntX
      let by_ := u / cntX
      let base := fr.offs[ci]! + (by_ * bplc + bx) * 64
      let (bp2, pr, e2, cf) ← blockOp ent bp c dcT acT ss se ah al preds[ci]! eob coef base
      bp := bp2
      preds := preds.setIfInBounds ci pr
      eob := e2
      coef := cf
    else
      let mx := u % fr.mcusX
      let my := u / fr.mcusX
      for ci in sc do
        let c := fr.comps[ci]!
        let bplc := fr.mcusX * c.h
        for vv in [0:c.v] do
          for hh in [0:c.h] do
            let bx := mx * c.h + hh
            let by_ := my * c.v + vv
            let base := fr.offs[ci]! + (by_ * bplc + bx) * 64
            let (bp2, pr, e2, cf) ← blockOp ent bp c dcT acT ss se ah al preds[ci]! eob coef base
            bp := bp2
            preds := preds.setIfInBounds ci pr
            eob := e2
            coef := cf
  return { fr with coef := coef }

/-- 算术编码（序列式 SOF9）的扫描解码：DC 差分 + AC，系数写入帧缓冲。 -/
def decodeArithScan (ent : ByteArray) (fr : JFrame) (sc : Array Nat)
    (dacL dacU dacK : Array Nat) : Except String JFrame := do
  let single := sc.size == 1
  let cntX := if single then
      let c := fr.comps[sc[0]!]!
      ((fr.w * c.h + fr.hmax - 1) / fr.hmax + 7) / 8
    else fr.mcusX
  let cntY := if single then
      let c := fr.comps[sc[0]!]!
      ((fr.hgt * c.v + fr.vmax - 1) / fr.vmax + 7) / 8
    else fr.mcusY
  let mut coef := fr.coef
  let mut st := JpegArith.ArD.init ent dacL dacU dacK
  for u in [0:cntX * cntY] do
    if single then
      let ci := sc[0]!
      let c := fr.comps[ci]!
      let bplc := fr.mcusX * c.h
      let bx := u % cntX
      let by_ := u / cntX
      let base := fr.offs[ci]! + (by_ * bplc + bx) * 64
      let (dc, s1) := JpegArith.arDecDC st c.td ci
      st := s1
      coef := coef.setIfInBounds base dc
      let (cf, s2) ← JpegArith.arDecAC st c.ta dacK[c.ta]! coef base
      coef := cf
      st := s2
    else
      let mx := u % fr.mcusX
      let my := u / fr.mcusX
      for ci in sc do
        let c := fr.comps[ci]!
        let bplc := fr.mcusX * c.h
        for vv in [0:c.v] do
          for hh in [0:c.h] do
            let bx := mx * c.h + hh
            let by_ := my * c.v + vv
            let base := fr.offs[ci]! + (by_ * bplc + bx) * 64
            let (dc, s1) := JpegArith.arDecDC st c.td ci
            st := s1
            coef := coef.setIfInBounds base dc
            let (cf, s2) ← JpegArith.arDecAC st c.ta dacK[c.ta]! coef base
            coef := cf
            st := s2
  return { fr with coef := coef }

/-- 反量化 + IDCT，结果缩放为 8 位范围（12 位样本先除以 16 的比例）。 -/
def decodeComponentPlane (fr : JFrame) (qt : Array (Array Nat)) (ci : Nat) : Array Nat × Nat := Id.run do
  let c := fr.comps[ci]!
  let bplc := fr.mcusX * c.h
  let bpc := fr.mcusY * c.v
  let pw := bplc * 8
  let ph := bpc * 8
  let q := qt[c.tq]!
  let maxv := (2 ^ fr.prec) - 1
  let level := (2 ^ (fr.prec - 1) : Nat).toFloat
  let mut plane : Array Nat := Array.replicate (pw * ph) 0
  for by_ in [0:bpc] do
    for bx in [0:bplc] do
      let base := fr.offs[ci]! + (by_ * bplc + bx) * 64
      let mut f : Array Float := Array.mkEmpty 64
      for i in [0:64] do
        f := f.push (intToFloat fr.coef[base + i]! * q[i]!.toFloat)
      let sb := idct8 f
      for y in [0:8] do
        for x in [0:8] do
          let raw := sb[y * 8 + x]! + level
          let clamped := if raw < 0.0 then 0.0 else if raw > maxv.toFloat then maxv.toFloat else raw
          let v8 := (floatToU8 (clamped * 255.0 / maxv.toFloat)).toNat
          plane := plane.setIfInBounds ((by_ * 8 + y) * pw + bx * 8 + x) v8
  return (plane, pw)

/-- 反量化 + IDCT + 上采样 + 色彩转换，得到 RGB 或灰阶影像。
`adobe` 为 APP14 的 transform 旗标（若有），决定 3 分量是 YCbCr 或 RGB、4 分量是 CMYK 或 YCCK。 -/
def reconstructFrame (fr : JFrame) (qt : Array (Array Nat)) (adobe : Option Nat) : Image := Id.run do
  let nc := fr.comps.size
  let mut planes : Array (Array Nat) := #[]
  let mut pws : Array Nat := #[]
  for ci in [0:nc] do
    let (pl, pw) := decodeComponentPlane fr qt ci
    planes := planes.push pl
    pws := pws.push pw
  let w := fr.w
  let hgt := fr.hgt
  let mut full : Array (Array Nat) := #[]
  for ci in [0:nc] do
    full := full.push (upsampleComp (planes[ci]!) (pws[ci]!) fr.comps[ci]! fr.hmax fr.vmax w hgt)
  let rgbIds := nc == 3 && (fr.comps[0]!.id == 82 && fr.comps[1]!.id == 71 && fr.comps[2]!.id == 66)
  let outCh := if nc == 1 then 1 else 3
  let mut out : Array UInt8 := Array.mkEmpty (w * hgt * outCh)
  for i in [0:w * hgt] do
    if nc == 1 then
      out := out.push (full[0]!)[i]!.toUInt8
    else if nc == 3 then
      let c0 := (full[0]!)[i]!.toFloat
      let c1 := (full[1]!)[i]!.toFloat
      let c2 := (full[2]!)[i]!.toFloat
      if adobe == some 0 || rgbIds then
        out := out.push (floatToU8 c0)
        out := out.push (floatToU8 c1)
        out := out.push (floatToU8 c2)
      else
        out := out.push (floatToU8 (c0 + 1.402 * (c2 - 128.0)))
        out := out.push (floatToU8 (c0 - 0.344136 * (c1 - 128.0) - 0.714136 * (c2 - 128.0)))
        out := out.push (floatToU8 (c0 + 1.772 * (c1 - 128.0)))
    else
      -- 4 分量：Adobe 的 CMYK 样本为反相（255 = 无墨）；YCCK 先转为 RGB 再取补
      let v0 := (full[0]!)[i]!.toFloat
      let v1 := (full[1]!)[i]!.toFloat
      let v2 := (full[2]!)[i]!.toFloat
      let kk := (full[3]!)[i]!.toFloat
      let (ink0, ink1, ink2) :=
        if adobe == some 2 then
          let r := v0 + 1.402 * (v2 - 128.0)
          let g := v0 - 0.344136 * (v1 - 128.0) - 0.714136 * (v2 - 128.0)
          let b := v0 + 1.772 * (v1 - 128.0)
          (clamp01 (r / 255.0) * 255.0, clamp01 (g / 255.0) * 255.0, clamp01 (b / 255.0) * 255.0)
        else (v0, v1, v2)
      let inv := adobe.isSome
      let cI := if inv then 255.0 - ink0 else ink0
      let mI := if inv then 255.0 - ink1 else ink1
      let yI := if inv then 255.0 - ink2 else ink2
      let kI := if inv then 255.0 - kk else kk
      -- CMYK→RGB（与 libjpeg/Pillow 一致）：R = (255 - C)(255 - K) / 255
      out := out.push (floatToU8 ((255.0 - cI) * (255.0 - kI) / 255.0))
      out := out.push (floatToU8 ((255.0 - mI) * (255.0 - kI) / 255.0))
      out := out.push (floatToU8 ((255.0 - yI) * (255.0 - kI) / 255.0))
  return { width := w, height := hgt, channels := outCh, data := ByteArray.mk out }

def readBEp (bs : ByteArray) (off n : Nat) : Nat := Id.run do
  let mut v := 0
  for k in [0:n] do
    v := v * 256 + (bs.get! (off + k)).toNat
  return v

def decodeJPEG (bs : ByteArray) : Except String Image := do
  if bs.size < 4 || bs.get! 0 != 0xFF || bs.get! 1 != 0xD8 then
    throw "不是 JPEG 文件（缺少 SOI）"
  let mut pos := 2
  let mut qt : Array (Array Nat) := Array.replicate 4 (Array.replicate 64 1)
  let mut dcT : Array JHuff := Array.replicate 4 emptyJHuff
  let mut acT : Array JHuff := Array.replicate 4 emptyJHuff
  let mut frame : Option JFrame := none
  let mut ri := 0
  let mut scanned := false
  let mut adobe : Option Nat := none
  let mut dacL : Array Nat := Array.replicate 4 0
  let mut dacU : Array Nat := Array.replicate 4 1
  let mut dacK : Array Nat := Array.replicate 4 5
  for _ in [0:bs.size] do
    if pos + 2 > bs.size then throw "JPEG 缺少 EOI 或数据不完整"
    if bs.get! pos != 0xFF then throw s!"标记格式错误（位置 {pos}）"
    let mk := (bs.get! (pos + 1)).toNat
    if mk == 0xFF then
      pos := pos + 1
    else if mk == 0xD9 then
      break
    else if mk == 0xD8 || mk == 0x01 || (mk >= 0xD0 && mk <= 0xD7) then
      pos := pos + 2
    else
      if pos + 4 > bs.size then throw "JPEG 段头不完整"
      let len := readBEp bs (pos + 2) 2
      let p := pos + 4
      let segEnd := pos + 2 + len
      if segEnd > bs.size then throw "JPEG 段长度越界"
      let mut nextPos := segEnd
      if mk == 0xDB then
        let mut q := p
        while q < segEnd do
          let pqtq := (bs.get! q).toNat
          let pq := pqtq >>> 4
          let tq := pqtq &&& 15
          if tq > 3 then throw "量化表编号无效"
          let mut natural : Array Nat := Array.replicate 64 0
          for k in [0:64] do
            let val := if pq == 0 then (bs.get! (q + 1 + k)).toNat
                       else readBEp bs (q + 1 + 2 * k) 2
            natural := natural.setIfInBounds (JpegTables.zigzag[k]!) val
          qt := qt.setIfInBounds tq natural
          q := q + 1 + (if pq == 0 then 64 else 128)
      else if mk == 0xC4 then
        let mut q := p
        while q < segEnd do
          let tcth := (bs.get! q).toNat
          let tc := tcth >>> 4
          let th := tcth &&& 15
          if th > 3 then throw "霍夫曼表编号无效"
          let mut bits : Array Nat := Array.mkEmpty 16
          for k in [0:16] do
            bits := bits.push (bs.get! (q + 1 + k)).toNat
          let total := bits.foldl (· + ·) 0
          let mut vals : Array Nat := Array.mkEmpty total
          for k in [0:total] do
            vals := vals.push (bs.get! (q + 17 + k)).toNat
          let jh := JHuff.make bits vals
          if tc == 0 then dcT := dcT.setIfInBounds th jh else acT := acT.setIfInBounds th jh
          q := q + 17 + total
      else if mk == 0xEE then
        if len >= 12 && (bs.get! p).toNat == 0x41 && (bs.get! (p + 1)).toNat == 0x64
            && (bs.get! (p + 2)).toNat == 0x6F && (bs.get! (p + 3)).toNat == 0x62
            && (bs.get! (p + 4)).toNat == 0x65 then
          adobe := some (bs.get! (p + 11)).toNat
      else if mk == 0xCC then
        let mut q := p
        while q < segEnd do
          let tcTb := (bs.get! q).toNat
          let cs := (bs.get! (q + 1)).toNat
          let tc := tcTb >>> 4
          let tb := tcTb &&& 15
          if tb > 3 then throw "算术编码条件表编号无效"
          if tc == 0 then
            dacL := dacL.setIfInBounds tb (cs &&& 15)
            dacU := dacU.setIfInBounds tb (cs >>> 4)
          else
            dacK := dacK.setIfInBounds tb cs
          q := q + 2
      else if mk == 0xC0 || mk == 0xC1 || mk == 0xC2 || mk == 0xC9 then
        if frame.isSome then throw "JPEG 含有多个帧头"
        let prec := (bs.get! p).toNat
        if prec != 8 && prec != 12 then throw s!"不支持的样本精度 {prec}"
        if mk == 0xC0 && prec != 8 then throw "基线 JPEG（SOF0）必须为 8 位精度"
        let hgt := readBEp bs (p + 1) 2
        let wid := readBEp bs (p + 3) 2
        let nf := (bs.get! (p + 5)).toNat
        let mut cs : Array JComp := #[]
        for i in [0:nf] do
          let o := p + 6 + 3 * i
          let samp := (bs.get! (o + 1)).toNat
          cs := cs.push { id := (bs.get! o).toNat, h := samp >>> 4, v := samp &&& 15,
                          tq := (bs.get! (o + 2)).toNat }
        if hgt == 0 then throw "不支持 DNL 定义的高度"
        let fr0 := JFrame.make wid hgt cs prec
        frame := some { fr0 with arith := mk == 0xC9 }
      else if mk == 0xCA then
        throw "尚未支持渐进式算术编码（SOF10）"
      else if mk == 0xC3 || mk == 0xCB || mk == 0xCD || mk == 0xCE || mk == 0xCF
          || (mk >= 0xC5 && mk <= 0xC7) then
        throw s!"不支持的 JPEG 编码方式（标记 0x{mk})"
      else if mk == 0xDD then
        ri := readBEp bs p 2
      else if mk == 0xDA then
        match frame with
        | none => throw "SOS 出现在 SOF 之前"
        | some fr =>
          let ns := (bs.get! p).toNat
          let mut scanIds : Array (Nat × Nat × Nat) := #[]
          for i in [0:ns] do
            let o := p + 1 + 2 * i
            let tdta := (bs.get! (o + 1)).toNat
            scanIds := scanIds.push ((bs.get! o).toNat, tdta >>> 4, tdta &&& 15)
          let so := p + 1 + 2 * ns
          let ss := (bs.get! so).toNat
          let se := (bs.get! (so + 1)).toNat
          let ahal := (bs.get! (so + 2)).toNat
          let ah := ahal >>> 4
          let al := ahal &&& 15
          let mut comps := fr.comps
          let mut sc : Array Nat := #[]
          for (id, td, ta) in scanIds do
            match comps.findIdx? (fun c => c.id == id) with
            | some ci =>
              comps := comps.setIfInBounds ci { comps[ci]! with td := td, ta := ta }
              sc := sc.push ci
            | none => throw "扫描引用了未知的分量"
          let (ent, endPos) := unstuffScan bs segEnd
          let fr' ← if fr.arith then do
              if ri > 0 then throw "算术编码暂不支持重启间隔"
              decodeArithScan ent { fr with comps := comps } sc dacL dacU dacK
            else decodeScanProg ent { fr with comps := comps } sc ss se ah al ri dcT acT
          frame := some fr'
          scanned := true
          nextPos := endPos
      pos := nextPos
  if !scanned then throw "JPEG 缺少扫描数据"
  match frame with
  | some fr => return reconstructFrame fr qt adobe
  | none => throw "JPEG 缺少帧头"

end Jpeg

def encodeJPEG (img : Image) (quality : Nat := 90) (s444 : Bool := false) : ByteArray :=
  Jpeg.encodeJPEG img quality s444

def decodeJPEG (bs : ByteArray) : Except String Image := Jpeg.decodeJPEG bs

end ImgLib
