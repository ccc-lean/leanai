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

/-! ## v2：concat / fade / speed / overlayText -/

/-- 串接多段剪輯（各段指定起始秒與時長，重編碼對齊）；輸出不含音訊。 -/
def concat (clips : Array (String × Float × Float)) (outPath : String) :
    IO (Except String Unit) := do
  if clips.isEmpty then
    return .error "concat：至少需要一段剪輯"
  let mut args : Array String := #["-y", "-hide_banner"]
  let mut chain := ""
  for i in [0:clips.size] do
    let (p, s, d) := clips[i]!
    args := args ++ #["-ss", FFmpeg.formatTime s, "-t", FFmpeg.formatTime d, "-i", p]
    chain := chain ++ s!"[{i}:v]"
  let desc := s!"{chain}concat=n={clips.size}:v=1:a=0[v]"
  runOut (args ++ #["-filter_complex", desc, "-map", "[v]", "-an",
                   "-c:v", "libx264", "-pix_fmt", "yuv420p", outPath]) outPath

/-- 淡入淡出：前 `inSec` 秒淡入、末 `outSec` 秒淡出（音訊保留）。 -/
def fade (inPath outPath : String) (inSec outSec : Float) : IO (Except String Unit) := do
  match ← FFmpeg.probe inPath with
  | .error e => return .error e
  | .ok info =>
    let total := info.durationSec
    let outStart := max 0 (total - outSec)
    runOut #["-i", inPath, "-vf",
             s!"fade=t=in:st=0:d={inSec},fade=t=out:st={FFmpeg.formatTime outStart}:d={outSec}",
             "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "copy", outPath] outPath

/-- atempo 因子鏈：atempo 只接受 0.5~2，拆成多段乘積。 -/
private def atempoChain (f0 : Float) : String :=
  let parts : Array String := Id.run do
    let mut f := f0
    let mut acc : Array String := #[]
    let mut guard := 0
    while !(f >= 0.5 && f <= 2.0) && guard < 16 do
      if f > 2.0 then
        acc := acc.push "atempo=2.0"
        f := f / 2.0
      else
        acc := acc.push "atempo=0.5"
        f := f * 2.0
      guard := guard + 1
    acc.push s!"atempo={f}"
  parts.foldl (fun a s => if a == "" then s else a ++ "," ++ s) ""

/-- 變速（factor > 1 加快）：setpts + atempo。 -/
def speed (inPath outPath : String) (factor : Float) : IO (Except String Unit) := do
  if factor <= 0 then
    return .error "speed：factor 需 > 0"
  runOut #["-i", inPath,
           "-filter_complex", s!"[0:v]setpts=PTS/{factor}[v];[0:a]{atempoChain factor}[a]",
           "-map", "[v]", "-map", "[a]", "-c:v", "libx264", "-pix_fmt", "yuv420p",
           "-c:a", "aac", outPath] outPath

/-- 疊文字（drawtext；字型交由 fontconfig 選擇）。 -/
def overlayText (inPath outPath : String) (text : String)
    (fontSize : Nat := 32) : IO (Except String Unit) := do
  -- drawtext 的 text 需轉義：\ : ' %
  let esc := text.foldl (fun s c =>
    if c == '\\' || c == ':' || c == '\'' || c == '%' then s ++ "\\" ++ String.singleton c
    else s ++ String.singleton c) ""
  runOut #["-i", inPath, "-vf",
           s!"drawtext=text='{esc}':fontcolor=white:fontsize={fontSize}:x=10:y=10",
           "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "copy", outPath] outPath

end FFmpeg.Movie
