import FFmpeg.Probe

/-! # FFmpeg.Movie v1：以 CLI 實現的常用剪輯操作（moviepy 風格）

所有操作回傳 `IO (Except String Unit)`；成功時輸出檔存在且非空。
`-y` 一律覆寫輸出檔。 -/

namespace FFmpeg.Movie

/-- 輸出檔基本檢查：存在且大於 0 位元組。 -/
def outOk (outPath : String) : IO Bool := do
  try
    let md ← (outPath : System.FilePath).metadata
    return md.byteSize > 0
  catch _ =>
    return false

/-- 執行 ffmpeg；成功且輸出非空 → ok。 -/
def runOut (args : Array String) (outPath : String) : IO (Except String Unit) := do
  match ← Cli.run "ffmpeg" (#["-y", "-hide_banner"] ++ args) with
  | .error e => return .error e
  | .ok _ =>
    if ← outOk outPath then
      return .ok ()
    else
      return .error s!"ffmpeg 成功結束但輸出檔不存在或為空：{outPath}"

/-- 檔案是否存在。 -/
def fileExists (path : String) : IO Bool := do
  try
    let _ ← (path : System.FilePath).metadata
    return true
  catch _ => return false

/-- 精準剪輯（重編碼，切點可落在任意畫格）：取 [startSec, startSec + durSec)。 -/
def cut (inPath outPath : String) (startSec durSec : Float) : IO (Except String Unit) :=
  runOut #["-ss", FFmpeg.formatTime startSec, "-i", inPath,
           "-t", FFmpeg.formatTime durSec,
           "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", outPath] outPath

/-- 快速剪輯（串流複製，不重編碼）：切點受關鍵畫格限制。 -/
def cutCopy (inPath outPath : String) (startSec durSec : Float) : IO (Except String Unit) :=
  runOut #["-ss", FFmpeg.formatTime startSec, "-i", inPath,
           "-t", FFmpeg.formatTime durSec,
           "-c", "copy", "-avoid_negative_ts", "make_zero", outPath] outPath

/-- 抽出音訊為 WAV（16-bit PCM）。 -/
def extractAudio (inPath outPath : String) : IO (Except String Unit) :=
  runOut #["-i", inPath, "-vn", "-acodec", "pcm_s16le", outPath] outPath

/-- 移除音訊軌（視訊串流複製）。 -/
def stripAudio (inPath outPath : String) : IO (Except String Unit) :=
  runOut #["-i", inPath, "-an", "-c:v", "copy", outPath] outPath

/-- 縮放視訊（保持音訊）。 -/
def scaleVideo (inPath outPath : String) (w h : Nat) : IO (Except String Unit) :=
  runOut #["-i", inPath, "-vf", s!"scale={w}:{h}", "-c:a", "copy", outPath] outPath

/-- 取出第 `sec` 秒的單幀為 PNG。 -/
def thumbnail (inPath outPath : String) (sec : Float) : IO (Except String Unit) :=
  runOut #["-ss", FFmpeg.formatTime sec, "-i", inPath, "-frames:v", "1", outPath] outPath

/-- 轉 GIF（兩段式：palettegen + paletteuse，顏色品質較佳）。
    取 [startSec, startSec + durSec)，幀率 `fps`。 -/
def gif (inPath outPath : String) (startSec durSec : Float) (fps : Nat) :
    IO (Except String Unit) := do
  let pal := outPath ++ ".palette.png"
  let pass1 ← Cli.run "ffmpeg"
    (#["-y", "-hide_banner", "-ss", FFmpeg.formatTime startSec,
       "-t", FFmpeg.formatTime durSec, "-i", inPath,
       "-vf", s!"fps={fps},palettegen", pal])
  match pass1 with
  | .error e => return .error e
  | .ok _ =>
    let r ← runOut #["-ss", FFmpeg.formatTime startSec, "-t", FFmpeg.formatTime durSec,
                     "-i", inPath, "-i", pal,
                     "-lavfi", s!"fps={fps}[x];[x][1:v]paletteuse", outPath] outPath
    try
      IO.FS.removeFile pal
    catch _ => pure ()
    return r

end FFmpeg.Movie
