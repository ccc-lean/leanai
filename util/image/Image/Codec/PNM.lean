import Image.Image

namespace ImgLib

/-! ## PNM 编解码：支持 P5（灰阶）与 P6（RGB），maxval 必须为 255 -/

private def isWs (b : UInt8) : Bool := b == 32 || b == 9 || b == 10 || b == 13

partial def skipLine (bs : ByteArray) (i : Nat) : Nat :=
  if i < bs.size && bs.get! i != 10 then skipLine bs (i + 1) else i + 1

/-- 跳过空白与 `#` 注释。 -/
partial def skipWs (bs : ByteArray) (i : Nat) : Nat :=
  if i < bs.size then
    let b := bs.get! i
    if b == 35 then skipWs bs (skipLine bs i)
    else if isWs b then skipWs bs (i + 1)
    else i
  else i

/-- 读取一个由非空白字节组成的记号。 -/
partial def readTok (bs : ByteArray) (i : Nat) (acc : String) : String × Nat :=
  if i < bs.size && !isWs (bs.get! i) then
    readTok bs (i + 1) (acc.push (Char.ofNat (bs.get! i).toNat))
  else (acc, i)

def parseNat (s : String) : Except String Nat :=
  match s.toNat? with
  | some n => .ok n
  | none => .error s!"无效的整数: {s}"

def decodePNM (bs : ByteArray) : Except String Image := do
  let (magic, i1) := readTok bs (skipWs bs 0) ""
  let (ws, i3) := readTok bs (skipWs bs i1) ""
  let (hs, i5) := readTok bs (skipWs bs i3) ""
  let (ms, i7) := readTok bs (skipWs bs i5) ""
  let w ← parseNat ws
  let h ← parseNat hs
  let maxv ← parseNat ms
  let ch : Nat ← match magic with
    | "P5" => pure 1
    | "P6" => pure 3
    | _ => throw s!"不支持的格式 {magic}（仅支持 P5 / P6）"
  if maxv != 255 then throw "仅支持 maxval = 255"
  let start := i7 + 1
  let need := w * h * ch
  if start + need > bs.size then throw "文件数据不足"
  return { width := w, height := h, channels := ch, data := bs.extract start (start + need) }

def encodePNM (img : Image) : ByteArray :=
  let magic := if img.channels == 1 then "P5" else "P6"
  let hdr := s!"{magic}\n{img.width} {img.height}\n255\n".toUTF8
  hdr ++ img.data

end ImgLib
