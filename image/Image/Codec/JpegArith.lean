import Image.Codec.JpegArithTables
import Image.Codec.JpegTables

namespace ImgLib
namespace JpegArith

/-! ## 算术编码（QM 编码器，ITU-T T.81 附录 D/F，序列式 SOF9）
本模块依 libjpeg-turbo 的 jdarith.c / jcarith.c 移植。
- 统计区：DC 为 tbl*64+上下文，AC 为 256+tbl*256+索引，固定概率 bin 位于 1280（状态 113）。
- 默认条件参数：DC L=0、U=1；AC K=5。 -/

/-- 解码器状态。 -/
structure ArD where
  data : ByteArray
  pos : Nat
  c : Int
  a : Int
  ct : Int
  st : Array Nat
  dcCtx : Array Nat
  lastDC : Array Int
  dacL : Array Nat
  dacU : Array Nat
  dacK : Array Nat

def ArD.init (data : ByteArray) (dacL dacU dacK : Array Nat) : ArD :=
  { data := data, pos := 0, c := 0, a := 0, ct := -16,
    st := (Array.replicate 1281 0).setIfInBounds 1280 113,
    dcCtx := Array.replicate 4 0, lastDC := Array.replicate 4 0,
    dacL := dacL, dacU := dacU, dacK := dacK }

/-- 解码一个二元决策（libjpeg arith_decode）。返回 (比特, 新状态)。 -/
def arDec (s : ArD) (idx : Nat) : Nat × ArD := Id.run do
  let mut a := s.a
  let mut c := s.c
  let mut ct := s.ct
  let mut pos := s.pos
  for _ in [0:24] do
    if a >= 0x8000 then break
    ct := ct - 1
    if ct < 0 then
      let d : Int := if pos < s.data.size then Int.ofNat (s.data.get! pos).toNat else 0
      pos := pos + 1
      c := c * 256 + d
      ct := ct + 8
      if ct < 0 then
        ct := ct + 1
        if ct == 0 then a := 0x8000
    a := a * 2
  let sv := s.st[idx]!
  let qe : Int := Int.ofNat (JpegArith.arQE[sv &&& 0x7F]!)
  let nl := JpegArith.arNL[sv &&& 0x7F]!
  let nm := JpegArith.arNM[sv &&& 0x7F]!
  let temp := a - qe
  a := temp
  let sh : Int := Int.ofNat (2 ^ ct.toNat)
  let t2 := temp * sh
  let mut stv := s.st
  let mut sv2 := sv
  if c >= t2 then
    c := c - t2
    if a < qe then
      a := qe
      stv := stv.setIfInBounds idx ((sv &&& 0x80) ^^^ nm)
    else
      a := qe
      stv := stv.setIfInBounds idx ((sv &&& 0x80) ^^^ nl)
      sv2 := sv ^^^ 0x80
  else if a < 0x8000 then
    if a < qe then
      stv := stv.setIfInBounds idx ((sv &&& 0x80) ^^^ nl)
      sv2 := sv ^^^ 0x80
    else
      stv := stv.setIfInBounds idx ((sv &&& 0x80) ^^^ nm)
  return (sv2 >>> 7, { s with pos := pos, c := c, a := a, ct := ct, st := stv })

/-- DC 差分解码（Al = 0）。返回 (新的 DC 值, 新状态)。 -/
def arDecDC (s : ArD) (tbl ci : Nat) : Int × ArD := Id.run do
  let base := tbl * 64
  let st0 := base + s.dcCtx[ci]!
  let (b0, s1) := arDec s st0
  if b0 == 0 then
    return (s1.lastDC[ci]!, { s1 with dcCtx := s1.dcCtx.setIfInBounds ci 0 })
  let (sign, s2) := arDec s1 (st0 + 1)
  let mut st := st0 + 2 + sign
  let (m1, s3) := arDec s2 st
  let mut m := m1
  let mut sx := s3
  if m != 0 then
    st := base + 20
    let mut go := true
    for _ in [0:16] do
      if !go then break
      let (bit, s4) := arDec sx st
      sx := s4
      if bit == 1 then
        m := m * 2
        st := st + 1
      else
        go := false
  let L := sx.dacL[tbl]!
  let U := sx.dacU[tbl]!
  let t1 := (2 ^ L) / 2
  let t2 := (2 ^ U) / 2
  let ctx := if m < t1 then 0 else if m > t2 then 12 + sign * 4 else 4 + sign * 4
  sx := { sx with dcCtx := sx.dcCtx.setIfInBounds ci ctx }
  st := st + 14
  let mut v := m
  let mut mm := m
  for _ in [0:16] do
    mm := mm / 2
    if mm == 0 then break
    let (bit, s5) := arDec sx st
    sx := s5
    if bit == 1 then v := v ||| mm
  let mag : Int := Int.ofNat (v + 1)
  let dv : Int := if sign == 1 then 0 - mag else mag
  let newDC := sx.lastDC[ci]! + dv
  return (newDC, { sx with lastDC := sx.lastDC.setIfInBounds ci newDC })

/-- AC 解码（Ss = 1, Se = 63, Al = 0），系数写入 coef[base..]（自然顺序）。 -/
def arDecAC (s : ArD) (tbl K : Nat) (coef : Array Int) (base : Nat) :
    Except String (Array Int × ArD) := do
  let acB := 256 + tbl * 256
  let mut sx := s
  let mut cf := coef
  let mut k := 1
  for _ in [0:64] do
    if k > 63 then break
    let mut st := acB + 3 * (k - 1)
    let (eob, s1) := arDec sx st
    sx := s1
    if eob == 1 then break
    let mut more := true
    for _ in [0:64] do
      if !more then break
      let (bit, s2) := arDec sx (st + 1)
      sx := s2
      if bit == 0 then
        st := st + 3
        k := k + 1
        if k > 63 then throw "算术编码 AC 索引越界"
      else
        more := false
    let (sg, s3) := arDec sx 1280
    sx := s3
    st := st + 2
    let (m0, s4) := arDec sx st
    sx := s4
    let mut m := m0
    if m != 0 then
      let (bit2, s5) := arDec sx st
      sx := s5
      if bit2 == 1 then
        m := m * 2
        st := acB + (if k <= K then 189 else 217)
        let mut go := true
        for _ in [0:16] do
          if !go then break
          let (bit3, s6) := arDec sx st
          sx := s6
          if bit3 == 1 then
            m := m * 2
            if m == 0x8000 then throw "算术编码 AC 幅值过大"
            st := st + 1
          else
            go := false
    let mut v := m
    st := st + 14
    let mut mm := m
    for _ in [0:16] do
      mm := mm / 2
      if mm == 0 then break
      let (bit4, s7) := arDec sx st
      sx := s7
      if bit4 == 1 then v := v ||| mm
    let mag := v + 1
    let sval : Int := if sg == 1 then 0 - Int.ofNat mag else Int.ofNat mag
    cf := cf.setIfInBounds (base + JpegTables.zigzag[k]!) sval
    k := k + 1
  return (cf, sx)

/-! ## 编码器 -/

structure ArE where
  a : Int
  c : Int
  ct : Int
  buffer : Int
  sc : Nat
  zc : Nat
  out : Array UInt8
  st : Array Nat
  dcCtx : Array Nat
  lastDC : Array Int
  dacL : Array Nat
  dacU : Array Nat
  dacK : Array Nat

def ArE.init (dacL dacU dacK : Array Nat) : ArE :=
  { a := 0x10000, c := 0, ct := 11, buffer := -1, sc := 0, zc := 0, out := #[],
    st := (Array.replicate 1281 0).setIfInBounds 1280 113,
    dcCtx := Array.replicate 4 0, lastDC := Array.replicate 4 0,
    dacL := dacL, dacU := dacU, dacK := dacK }

/-- 连续输出 n 个零字节。 -/
def emitZeros (out : Array UInt8) (n : Nat) : Array UInt8 := Id.run do
  let mut o := out
  for _ in [0:n] do
    o := o.push 0
  return o

/-- 编码一个二元决策（libjpeg arith_encode）。 -/
def arEnc (s : ArE) (idx bit : Nat) : ArE := Id.run do
  let sv := s.st[idx]!
  let qe : Int := Int.ofNat (JpegArith.arQE[sv &&& 0x7F]!)
  let nl := JpegArith.arNL[sv &&& 0x7F]!
  let nm := JpegArith.arNM[sv &&& 0x7F]!
  let mut a := s.a - qe
  let mut c := s.c
  let mut ct := s.ct
  let mut buf := s.buffer
  let mut sc := s.sc
  let mut zc := s.zc
  let mut out := s.out
  let mut st := s.st
  let mpsBit := sv >>> 7
  let mut skip := false
  if bit != mpsBit then
    if a >= qe then
      c := c + a
      a := qe
    st := st.setIfInBounds idx ((sv &&& 0x80) ^^^ nl)
  else
    if a >= 0x8000 then
      skip := true
    else
      if a < qe then
        c := c + a
        a := qe
      st := st.setIfInBounds idx ((sv &&& 0x80) ^^^ nm)
  if !skip then
    for _ in [0:24] do
      a := a * 2
      c := c * 2
      ct := ct - 1
      if ct == 0 then
        let temp : Int := c / 524288
        if temp > 0xFF then
          if buf >= 0 then
            out := emitZeros out zc
            zc := 0
            out := out.push (UInt8.ofNat ((buf + 1).toNat % 256))
            if buf + 1 == 0xFF then out := out.push 0
          zc := zc + sc
          sc := 0
          buf := temp % 256
        else if temp == 0xFF then
          sc := sc + 1
        else
          if buf == 0 then
            zc := zc + 1
          else if buf >= 0 then
            out := emitZeros out zc
            zc := 0
            out := out.push (UInt8.ofNat buf.toNat)
          if sc > 0 then
            out := emitZeros out zc
            zc := 0
            for _ in [0:sc] do
              out := out.push 0xFF
              out := out.push 0
            sc := 0
          buf := temp % 256
        c := c % 524288
        ct := ct + 8
      if a >= 0x8000 then break
  return { s with a := a, c := c, ct := ct, buffer := buf, sc := sc, zc := zc, out := out, st := st }

/-- 编码 DC 差分（Al = 0）。 -/
def arEncDC (s : ArE) (tbl ci : Nat) (m : Int) : ArE := Id.run do
  let mut sx := s
  let v0 := m - sx.lastDC[ci]!
  if v0 == 0 then
    sx := arEnc sx (tbl * 64 + sx.dcCtx[ci]!) 0
    sx := { sx with dcCtx := sx.dcCtx.setIfInBounds ci 0 }
    return sx
  sx := { sx with lastDC := sx.lastDC.setIfInBounds ci m }
  let mut st := tbl * 64 + sx.dcCtx[ci]!
  sx := arEnc sx st 1
  let mut v : Int := v0
  if v > 0 then
    sx := arEnc sx (st + 1) 0
    st := st + 2
    sx := { sx with dcCtx := sx.dcCtx.setIfInBounds ci 4 }
  else
    v := 0 - v
    sx := arEnc sx (st + 1) 1
    st := st + 3
    sx := { sx with dcCtx := sx.dcCtx.setIfInBounds ci 8 }
  let mut mm : Nat := 0
  let mut vn : Nat := 0
  v := v - 1
  if v != 0 then
    vn := v.toNat
    sx := arEnc sx st 1
    mm := 1
    let mut v2 := vn / 2
    st := tbl * 64 + 20
    for _ in [0:32] do
      if v2 == 0 then break
      sx := arEnc sx st 1
      mm := mm * 2
      st := st + 1
      v2 := v2 / 2
  else
    vn := 0
  sx := arEnc sx st 0
  let L := sx.dacL[tbl]!
  let U := sx.dacU[tbl]!
  if mm < (2 ^ L) / 2 then
    sx := { sx with dcCtx := sx.dcCtx.setIfInBounds ci 0 }
  else if mm > (2 ^ U) / 2 then
    sx := { sx with dcCtx := sx.dcCtx.setIfInBounds ci (sx.dcCtx[ci]! + 8) }
  st := st + 14
  let mut mb := mm
  for _ in [0:16] do
    mb := mb / 2
    if mb == 0 then break
    let bit := if (mb &&& vn) != 0 then 1 else 0
    sx := arEnc sx st bit
  return sx

/-- 编码 AC（Ss = 1, Se = 63, Al = 0）。 -/
def arEncAC (s : ArE) (tbl K : Nat) (coef : Array Int) (base : Nat) : ArE := Id.run do
  let acB := 256 + tbl * 256
  let mut ke := 0
  for kk in [1:64] do
    if coef[base + JpegTables.zigzag[kk]!]! != 0 then ke := kk
  let mut sx := s
  let mut k := 1
  for _ in [0:64] do
    if k > ke then break
    let mut st := acB + 3 * (k - 1)
    sx := arEnc sx st 0
    let mut mag : Nat := 0
    let mut neg := false
    let mut found := false
    for _ in [0:64] do
      if found then break
      let v := coef[base + JpegTables.zigzag[k]!]!
      if v == 0 then
        sx := arEnc sx (st + 1) 0
        st := st + 3
        k := k + 1
      else
        sx := arEnc sx (st + 1) 1
        mag := v.natAbs
        neg := v < 0
        sx := arEnc sx 1280 (if neg then 1 else 0)
        found := true
    st := st + 2
    let vm := mag - 1
    let mut mm : Nat := 0
    if vm != 0 then
      sx := arEnc sx st 1
      mm := 1
      let mut v2 := vm / 2
      if v2 != 0 then
        sx := arEnc sx st 1
        mm := mm * 2
        st := acB + (if k <= K then 189 else 217)
        -- 与 libjpeg 一致：if (v2 >>= 1) 已消耗一次右移，while 从下一次开始
        v2 := v2 / 2
        for _ in [0:32] do
          if v2 == 0 then break
          sx := arEnc sx st 1
          mm := mm * 2
          st := st + 1
          v2 := v2 / 2
    sx := arEnc sx st 0
    st := st + 14
    let mut mb := mm
    for _ in [0:16] do
      mb := mb / 2
      if mb == 0 then break
      let bit := if (mb &&& vm) != 0 then 1 else 0
      sx := arEnc sx st bit
    k := k + 1
  if k <= 63 then
    sx := arEnc sx (acB + 3 * (k - 1)) 1
  return sx

/-- 结束编码：输出剩余字节（libjpeg finish_pass）。 -/
def arFlush (s : ArE) : Array UInt8 := Id.run do
  let mut out := s.out
  let mut zc := s.zc
  let mut sc := s.sc
  let buf := s.buffer
  let tN := (s.a - 1 + s.c).toNat
  let temp := (tN / 65536) * 65536
  let cN := s.c.toNat
  let mut c : Nat := if temp < cN then temp + 0x8000 else temp
  c := c * (2 ^ s.ct.toNat)
  if (c / 134217728) % 32 != 0 then
    if buf >= 0 then
      out := emitZeros out zc
      zc := 0
      out := out.push (UInt8.ofNat ((buf + 1).toNat % 256))
      if buf + 1 == 0xFF then out := out.push 0
    zc := zc + sc
    sc := 0
  else
    if buf == 0 then
      zc := zc + 1
    else if buf >= 0 then
      out := emitZeros out zc
      zc := 0
      out := out.push (UInt8.ofNat buf.toNat)
    if sc > 0 then
      out := emitZeros out zc
      zc := 0
      for _ in [0:sc] do
        out := out.push 0xFF
        out := out.push 0
      sc := 0
  if (c &&& 0x7FFF800) != 0 then
    out := emitZeros out zc
    zc := 0
    let b1 := (c >>> 19) &&& 0xFF
    out := out.push (UInt8.ofNat b1)
    if b1 == 0xFF then out := out.push 0
    if (c &&& 0x7F800) != 0 then
      let b2 := (c >>> 11) &&& 0xFF
      out := out.push (UInt8.ofNat b2)
      if b2 == 0xFF then out := out.push 0
  return out

end JpegArith
end ImgLib
