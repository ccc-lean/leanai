import Image.Image
import Image.Codec.PNM
import Image.Codec.BMP
import Image.Codec.PNG
import Image.Codec.Jpeg
import Image.Codec.JpegEnc

namespace ImgLib

def extOf (path : System.FilePath) : String :=
  (path.extension.getD "").toLower

/-- 根据扩展名读取影像文件。 -/
def loadImage (path : System.FilePath) : IO Image := do
  let bs ← IO.FS.readBinFile path
  match extOf path with
  | "bmp" => IO.ofExcept (decodeBMP bs)
  | "ppm" | "pgm" | "pnm" => IO.ofExcept (decodePNM bs)
  | "png" => IO.ofExcept (decodePNG bs)
  | "jpg" | "jpeg" => IO.ofExcept (decodeJPEG bs)
  | e => throw (IO.userError s!"不支持的输入格式: .{e}")

/-- 根据扩展名写入影像文件。 -/
def saveImage (path : System.FilePath) (img : Image) : IO Unit := do
  let bytes ← match extOf path with
    | "bmp" => pure (encodeBMP img)
    | "ppm" | "pgm" | "pnm" => pure (encodePNM img)
    | "png" => pure (encodePNG img)
    | "jpg" | "jpeg" => pure (encodeJPEG img)
    | e => throw (IO.userError s!"不支持的输出格式: .{e}")
  IO.FS.writeBinFile path bytes

end ImgLib

namespace ImgLib

/-- 是否为 JPEG 输出路径。 -/
def isJpegPath (path : System.FilePath) : Bool :=
  extOf path == "jpg" || extOf path == "jpeg"

/-- 以指定选项写出 JPEG。 -/
def saveJpegOpts (path : System.FilePath) (img : Image) (opts : JpegEnc.Opts) : IO Unit :=
  IO.FS.writeBinFile path (JpegEnc.encodeAny img opts)

end ImgLib
