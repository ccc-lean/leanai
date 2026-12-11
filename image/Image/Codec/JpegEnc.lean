import Image.Image
import Image.Color
import Image.Codec.Jpeg
import Image.Codec.JpegTables
import Lib.Zlib
import Image.Codec.JpegArith

open Lib.Zlib

namespace ImgLib
namespace JpegEnc

open ImgLib.Jpeg

/-! ## 通用 JPEG 编码器（渐进式谱选择 + DC 逐次逼近、12 位精度、CMYK）
做法：先为每个扫描生成「符号标记流」，统计频率后建立最佳化霍夫曼表（长度上限 16），
再依标记流写出比特。渐进式使用 EOBRUN 与谱选择；DC 逐次逼近以原始位输出。 -/

/-- 符号标记：kind 0 = 霍夫曼符号（cls/tid/sym）后接 nb 个附加位；kind 1 = 仅原始位。 -/
structure Tok where
  kind : Nat
  cls : Nat
  tid : Nat
  sym : Nat
  nb : Nat
  v : Nat
deriving Inhabited

def hTok (cls tid sym nb v : Nat) : Tok :=
  { kind := 0, cls := cls, tid := tid, sym := sym, nb := nb, v := v }

def rTok (nb v : Nat) : Tok :=
  { kind := 1, cls := 0, tid := 0, sym := 0, nb := nb, v := v }

/-- 附加位（负数取补码形式）。 -/
def valBits (t : Int) (s : Nat) : Nat :=
  if t < 0 then (t + Int.ofNat (2 ^ s) - 1).toNat else t.toNat

/-- JPEG 规范霍夫曼码（码长上限 16，数组长度 17）。 -/
def jCanon (lens : Array Nat) : Array Nat := Id.run do
  let mut blCount := Array.replicate 17 0
  for l in lens do
    if l > 0 then blCount := blCount.setIfInBounds l (blCount[l]! + 1)
  let mut nextCode := Array.replicate 17 0
  let mut code := 0
  for bits in [1:17] do
    code := (code + blCount[bits - 1]!) * 2
    nextCode := nextCode.setIfInBounds bits code
  let mut codes := Array.replicate lens.size 0
  for n in [0:lens.size] do
    let l := lens[n]!
    if l != 0 then
      codes := codes.setIfInBounds n nextCode[l]!
      nextCode := nextCode.setIfInBounds l (nextCode[l]! + 1)
  return codes

/-- 输出 EOBRUN 符号（若有积压）。 -/
def flushEob (toks : Array Tok) (eobrun tid : Nat) : Array Tok :=
  if eobrun == 0 then toks
  else
    let r := nbitsNat eobrun - 1
    toks.push (hTok 1 tid (r * 16) r (eobrun - 2 ^ r))

/-- AC 频带（谱选择）编码：渐进式使用 EOBRUN；序列式逐块以 EOB 结束。 -/
def acBand (cf : Array Int) (base ss se tid : Nat) (prog : Bool) (toks0 : Array Tok) (eobrun0 : Nat) :
    Array Tok × Nat := Id.run do
  let mut toks := toks0
  let mut eobrun := eobrun0
  let mut r := 0
  for k in [ss:se + 1] do
    let v := cf[base + JpegTables.zigzag[k]!]!
    let a := v.natAbs
    if a == 0 then
      r := r + 1
    else
      if prog && eobrun > 0 then
        toks := flushEob toks eobrun tid
        eobrun := 0
      for _ in [0:16] do
        if r > 15 then
          toks := toks.push (hTok 1 tid 0xF0 0 0)
          r := r - 16
      let sz := nbitsNat a
      toks := toks.push (hTok 1 tid (r * 16 + sz) sz (valBits v sz))
      r := 0
  if prog then
    if r > 0 then
      eobrun := eobrun + 1
      if eobrun == 0x7FFF then
        toks := flushEob toks eobrun tid
        eobrun := 0
  else
    if r > 0 then
      toks := toks.push (hTok 1 tid 0 0 0)
  return (toks, eobrun)

/-- DC 首次（以 Al 右移）的差分编码。 -/
def dcFirst (cf : Array Int) (base al tid : Nat) (pred : Int) (toks : Array Tok) : Array Tok × Int :=
  let m := Int.fdiv (cf[base]!) (Int.ofNat (2 ^ al))
  let diff := m - pred
  let s := nbitsInt diff
  (toks.push (hTok 0 tid s s (valBits diff s)), m)

/-- 扫描规格。 -/
structure ScanSpec where
  comps : Array Nat
  ss : Nat
  se : Nat
  ah : Nat
  al : Nat
deriving Inhabited

/-- 色彩分量几何。 -/
structure CompGeo where
  h : Nat
  v : Nat
  tq : Nat
  tid : Nat
deriving Inhabited

structure Opts where
  quality : Nat := 90
  sub444 : Bool := false
  prog : Bool := false
  prec12 : Bool := false
  cmyk : Bool := false
  arith : Bool := false

/-- 扫描的块顺序：(分量索引, 块索引)。 -/
def scanOrder (sc : ScanSpec) (geo : Array CompGeo) (w hgt hmax vmax mcusX mcusY : Nat) :
    Array (Nat × Nat) := Id.run do
  let mut out : Array (Nat × Nat) := #[]
  if sc.comps.size == 1 then
    let ci := sc.comps[0]!
    let c := geo[ci]!
    let cw := (w * c.h + hmax - 1) / hmax
    let ch := (hgt * c.v + vmax - 1) / vmax
    let cntX := (cw + 7) / 8
    let cntY := (ch + 7) / 8
    let bplc := mcusX * c.h
    for by_ in [0:cntY] do
      for bx in [0:cntX] do
        out := out.push (ci, by_ * bplc + bx)
  else
    for mcu in [0:mcusX * mcusY] do
      let mx := mcu % mcusX
      let my := mcu / mcusX
      for ci in sc.comps do
        let c := geo[ci]!
        let bplc := mcusX * c.h
        for vv in [0:c.v] do
          for hh in [0:c.h] do
            out := out.push (ci, (my * c.v + vv) * bplc + (mx * c.h + hh))
  return out

/-- 依扫描生成符号标记流。 -/
def genScanTokens (sc : ScanSpec) (order : Array (Nat × Nat)) (coefs : Array (Array Int))
    (geo : Array CompGeo) (prog : Bool) : Array Tok := Id.run do
  let mut toks : Array Tok := #[]
  let mut preds : Array Int := Array.replicate geo.size 0
  let mut eobrun := 0
  for (ci, bi) in order do
    let cf := coefs[ci]!
    let base := bi * 64
    let tid := geo[ci]!.tid
    if sc.ss == 0 then
      if sc.ah == 0 then
        let (t1, m) := dcFirst cf base sc.al tid preds[ci]! toks
        toks := t1
        preds := preds.setIfInBounds ci m
        if sc.se > 0 then
          let (t2, e2) := acBand cf base 1 sc.se tid prog toks eobrun
          toks := t2
          eobrun := e2
      else
        let bit := (Int.emod (Int.fdiv (cf[base]!) (Int.ofNat (2 ^ sc.al))) 2).toNat
        toks := toks.push (rTok 1 bit)
    else
      let (t3, e3) := acBand cf base sc.ss sc.se tid prog toks eobrun
      toks := t3
      eobrun := e3
  if prog then
    -- 扫描结束时输出尚未输出的 EOBRUN
    let lastTid := if sc.comps.size > 0 then geo[sc.comps[0]!]!.tid else 0
    toks := flushEob toks eobrun lastTid
  return toks

/-- 由标记流统计频率并建表。返回 8 个编码表（索引 cls*4+tid）与 DHT 条目。 -/
def buildTables (toks : Array Tok) : Array HEnc × Array (Nat × Nat × Array Nat × Array Nat) := Id.run do
  let mut freq : Array (Array Nat) := Array.replicate 8 (Array.replicate 257 0)
  let mut used : Array Bool := Array.replicate 8 false
  for t in toks do
    if t.kind == 0 then
      let idx := t.cls * 4 + t.tid
      let row := freq[idx]!
      freq := freq.setIfInBounds idx (row.setIfInBounds t.sym (row[t.sym]! + 1))
      used := used.setIfInBounds idx true
  let mut encs : Array HEnc := Array.replicate 8 { codes := Array.replicate 256 0, sizes := Array.replicate 256 0 }
  let mut dhts : Array (Nat × Nat × Array Nat × Array Nat) := #[]
  for idx in [0:8] do
    if used[idx]! then
      -- 保留码：dummy（索引 256）权重 1 且唯一最小，霍夫曼建树后位于最深层且索引最大，
      -- 因而取得全 1 码字（JPEG 禁止全 1 码字）。真实符号权重乘 2 以保持严格小于 dummy 的关系。
      let row := ((freq[idx]!).map fun x => if x > 0 then 2 * x else 0).setIfInBounds 256 1
      let lens := huffLengths row 16
      let codes := jCanon lens
      encs := encs.setIfInBounds idx { codes := codes.extract 0 256, sizes := lens.extract 0 256 }
      let mut bits : Array Nat := Array.replicate 16 0
      let mut vals : Array Nat := #[]
      for l in [1:17] do
        for sym in [0:256] do
          if lens[sym]! == l then
            bits := bits.setIfInBounds (l - 1) (bits[l - 1]! + 1)
            vals := vals.push sym
      dhts := dhts.push (idx / 4, idx % 4, bits, vals)
  return (encs, dhts)

/-- 写出一个扫描的熵编码数据（字节填充 0x00，末尾以 1 补齐）。 -/
def emitScan (toks : Array Tok) (encs : Array HEnc) (out0 : Array UInt8) : Array UInt8 := Id.run do
  let mut acc := 0
  let mut nb := 0
  let mut out := out0
  for t in toks do
    if t.kind == 0 then
      let e := encs[t.cls * 4 + t.tid]!
      let (a1, b1, o1) := putMSB acc nb out e.codes[t.sym]! e.sizes[t.sym]!
      acc := a1; nb := b1; out := o1
    if t.nb > 0 then
      let (a2, b2, o2) := putMSB acc nb out t.v t.nb
      acc := a2; nb := b2; out := o2
  if nb > 0 then
    let pad := 8 - nb
    let (a3, b3, o3) := putMSB acc nb out ((1 <<< pad) - 1) pad
    acc := a3; nb := b3; out := o3
  return out

/-- 扫描计划。 -/
def planScans (nc : Nat) (prog : Bool) : Array ScanSpec :=
  let all := (Array.range nc)
  if !prog then
    #[{ comps := all, ss := 0, se := 63, ah := 0, al := 0 }]
  else if nc == 1 then
    #[{ comps := #[0], ss := 0, se := 0, ah := 0, al := 1 },
      { comps := #[0], ss := 1, se := 5, ah := 0, al := 0 },
      { comps := #[0], ss := 6, se := 63, ah := 0, al := 0 },
      { comps := #[0], ss := 0, se := 0, ah := 1, al := 0 }]
  else
    let acScans := (Array.range (nc - 1)).map fun i =>
      ({ comps := #[i + 1], ss := 1, se := 63, ah := 0, al := 0 } : ScanSpec)
    #[{ comps := all, ss := 0, se := 0, ah := 0, al := 1 },
      { comps := #[0], ss := 1, se := 5, ah := 0, al := 0 },
      { comps := #[0], ss := 6, se := 63, ah := 0, al := 0 }]
    ++ acScans ++
    #[{ comps := all, ss := 0, se := 0, ah := 1, al := 0 }]

/-- 算术编码（序列式）的扫描数据：每块 DC 差分 + AC，结束时刷新。 -/
def encodeArithScan (order : Array (Nat × Nat)) (coefs : Array (Array Int)) (geo : Array CompGeo) :
    Array UInt8 := Id.run do
  let mut e := JpegArith.ArE.init (Array.replicate 4 0) (Array.replicate 4 1) (Array.replicate 4 5)
  for (ci, bi) in order do
    let cf := coefs[ci]!
    let base := bi * 64
    let tbl := geo[ci]!.tid
    e := JpegArith.arEncDC e tbl ci (cf[base]!)
    e := JpegArith.arEncAC e tbl 5 cf base
  return JpegArith.arFlush e

/-- 将样本平面切块并量化（自然顺序系数），返回每个分量的系数数组。 -/
def blockCoefs (plane : Array Float) (stride bplc bpc : Nat) (q : Array Nat) (level : Float) : Array Int := Id.run do
  let mut out : Array Int := Array.replicate (bplc * bpc * 64) 0
  for by_ in [0:bpc] do
    for bx in [0:bplc] do
      let mut s : Array Float := Array.mkEmpty 64
      for y in [0:8] do
        for x in [0:8] do
          s := s.push (plane[(by_ * 8 + y) * stride + bx * 8 + x]! - level)
      let blk := quantBlock s q
      let base := (by_ * bplc + bx) * 64
      for i in [0:64] do
        out := out.setIfInBounds (base + i) blk[i]!
  return out

/-- 通用编码入口。 -/
def encodeEx (img : Image) (opts : Opts) : ByteArray := Id.run do
  let nc := if opts.cmyk then 4 else if img.channels == 1 then 1 else 3
  let W := img.width
  let H := img.height
  let sub := if nc == 3 && !opts.sub444 then 2 else 1
  let mcuS := 8 * sub
  let mcusX := (W + mcuS - 1) / mcuS
  let mcusY := (H + mcuS - 1) / mcuS
  let pw := mcusX * mcuS
  let ph := mcusY * mcuS
  let sc : Float := if opts.prec12 then 16.0 else 1.0
  let level : Float := if opts.prec12 then 2048.0 else 128.0
  -- 1. 全分辨率平面（已乘上精度比例）
  let mut full : Array (Array Float) := Array.replicate nc (Array.replicate (pw * ph) 0.0)
  if nc == 1 then
    let mut g : Array Float := Array.mkEmpty (pw * ph)
    for y in [0:ph] do
      for x in [0:pw] do
        let sx := min x (W - 1)
        let sy := min y (H - 1)
        g := g.push ((img.get sx sy 0).toNat.toFloat * sc)
    full := #[g]
  else
    let mut p0 : Array Float := Array.mkEmpty (pw * ph)
    let mut p1 : Array Float := Array.mkEmpty (pw * ph)
    let mut p2 : Array Float := Array.mkEmpty (pw * ph)
    let mut p3 : Array Float := Array.mkEmpty (pw * ph)
    for y in [0:ph] do
      for x in [0:pw] do
        let sx := min x (W - 1)
        let sy := min y (H - 1)
        let r := (img.get sx sy 0).toNat.toFloat
        let g := (img.get sx sy 1).toNat.toFloat
        let b := (img.get sx sy 2).toNat.toFloat
        if opts.cmyk then
          -- Adobe 反相存储：K = 0 时 C/M/Y 的存储值即为 R/G/B
          p0 := p0.push (r * sc)
          p1 := p1.push (g * sc)
          p2 := p2.push (b * sc)
          p3 := p3.push (255.0 * sc)
        else
          p0 := p0.push ((0.299 * r + 0.587 * g + 0.114 * b) * sc)
          p1 := p1.push ((0.0 - 0.168736 * r - 0.331264 * g + 0.5 * b + 128.0) * sc)
          p2 := p2.push ((0.5 * r - 0.418688 * g - 0.081312 * b + 128.0) * sc)
    full := if opts.cmyk then #[p0, p1, p2, p3] else #[p0, p1, p2]
  -- 2. 分量几何与子采样
  let geo : Array CompGeo :=
    if nc == 1 then #[{ h := 1, v := 1, tq := 0, tid := 0 }]
    else if opts.cmyk then
      (Array.range 4).map fun i => { h := 1, v := 1, tq := if i == 0 then 0 else 1, tid := if i == 0 || i == 3 then 0 else 1 }
    else
      #[{ h := sub, v := sub, tq := 0, tid := 0 },
        { h := 1, v := 1, tq := 1, tid := 1 },
        { h := 1, v := 1, tq := 1, tid := 1 }]
  let hmax := geo.foldl (fun a c => max a c.h) 1
  let vmax := geo.foldl (fun a c => max a c.v) 1
  let planes : Array (Array Float) :=
    (Array.range nc).map fun ci =>
      if geo[ci]!.h == hmax then full[ci]! else subsample2 full[ci]! pw ph
  -- 3. 量化表与系数
  let qL := scaleQuant JpegTables.stdLumQuant opts.quality
  let qC := scaleQuant JpegTables.stdChrQuant opts.quality
  let mut coefs : Array (Array Int) := #[]
  for ci in [0:nc] do
    let c := geo[ci]!
    let bplc := mcusX * c.h
    let bpc := mcusY * c.v
    let stride := bplc * 8
    let q := if c.tq == 0 then qL else qC
    coefs := coefs.push (blockCoefs (planes[ci]!) stride bplc bpc q level)
  -- 4. 文件头
  let mut out : Array UInt8 := #[0xFF, 0xD8]
  if opts.cmyk then
    out := out ++ segment 0xEE #[0x41, 0x64, 0x6F, 0x62, 0x65, 0, 100, 0, 0, 0, 0, 0]
  else
    out := out ++ segment 0xE0 #[0x4A, 0x46, 0x49, 0x46, 0x00, 1, 1, 0, 0, 1, 0, 1, 0, 0]
  let zzBytes (q : Array Nat) : Array UInt8 :=
    (Array.range 64).map fun k => UInt8.ofNat (q[JpegTables.zigzag[k]!]!)
  out := out ++ segment 0xDB (#[0] ++ zzBytes qL)
  if nc > 1 then
    out := out ++ segment 0xDB (#[1] ++ zzBytes qC)
  let prec : UInt8 := if opts.prec12 then 12 else 8
  let marker : Nat := if opts.prog then 0xC2 else if opts.arith then 0xC9 else if opts.prec12 then 0xC1 else 0xC0
  let mut sofBody : Array UInt8 := #[prec] ++ u16be H ++ u16be W ++ #[UInt8.ofNat nc]
  for ci in [0:nc] do
    let c := geo[ci]!
    sofBody := sofBody ++ #[UInt8.ofNat (ci + 1), UInt8.ofNat (c.h * 16 + c.v), UInt8.ofNat c.tq]
  out := out ++ segment marker sofBody
  -- 5. 扫描
  let scans := planScans nc opts.prog
  for sc in scans do
    let order := scanOrder sc geo W H hmax vmax mcusX mcusY
    if opts.arith then
      let mut sosBody : Array UInt8 := #[UInt8.ofNat sc.comps.size]
      for ci in sc.comps do
        let t := geo[ci]!.tid
        sosBody := sosBody ++ #[UInt8.ofNat (ci + 1), UInt8.ofNat (t * 16 + t)]
      sosBody := sosBody ++ #[UInt8.ofNat sc.ss, UInt8.ofNat sc.se, UInt8.ofNat (sc.ah * 16 + sc.al)]
      out := out ++ segment 0xDA sosBody
      out := out ++ encodeArithScan order coefs geo
    else
      let toks := genScanTokens sc order coefs geo opts.prog
      let (encs, dhts) := buildTables toks
      for (cls, tid, bits, vals) in dhts do
        out := out ++ segment 0xC4 (#[UInt8.ofNat (cls * 16 + tid)] ++ bits.map UInt8.ofNat ++ vals.map UInt8.ofNat)
      let mut sosBody : Array UInt8 := #[UInt8.ofNat sc.comps.size]
      for ci in sc.comps do
        let t := geo[ci]!.tid
        sosBody := sosBody ++ #[UInt8.ofNat (ci + 1), UInt8.ofNat (t * 16 + t)]
      sosBody := sosBody ++ #[UInt8.ofNat sc.ss, UInt8.ofNat sc.se, UInt8.ofNat (sc.ah * 16 + sc.al)]
      out := out ++ segment 0xDA sosBody
      out := emitScan toks encs out
  out := out ++ #[0xFF, 0xD9]
  return ByteArray.mk out

/-- 依选项选择编码路径：默认 8 位基线使用原有快速路径，其余使用通用编码器。 -/
def encodeAny (img : Image) (opts : Opts) : ByteArray :=
  if !opts.prog && !opts.prec12 && !opts.cmyk && !opts.arith then
    ImgLib.Jpeg.encodeJPEG img opts.quality opts.sub444
  else encodeEx img opts

end JpegEnc
end ImgLib
