import FFmpeg.Probe
import FFmpeg.Frame
import FFmpeg.Encode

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

/-- 本機 ffmpeg 是否編入指定濾鏡（如 "drawtext"、"subtitles"）。 -/
def hasFilter (name : String) : IO Bool := do
  match ← Cli.run "ffmpeg" #["-hide_banner", "-filters"] with
  | .ok out => return out.contains s!" {name} "
  | .error _ => return false

/-- 濾鏡參數值的跳脫：反斜線、冒號、單引號、百分號。 -/
def escFilterValue (s : String) : String :=
  s.foldl (fun acc c =>
    if c == '\\' || c == ':' || c == '\'' || c == '%' then acc ++ "\\" ++ String.singleton c
    else acc ++ String.singleton c) ""

/-- 疊文字（drawtext；字型交由 fontconfig 選擇）。需要 ffmpeg 編有 drawtext（freetype）。 -/
def overlayText (inPath outPath : String) (text : String)
    (fontSize : Nat := 32) : IO (Except String Unit) := do
  if !(← hasFilter "drawtext") then
    return .error "overlayText：本機 ffmpeg 未編入 drawtext（需 freetype），請安裝含 freetype 的 ffmpeg"
  runOut #["-i", inPath, "-vf",
           s!"drawtext=text='{escFilterValue text}':fontcolor=white:fontsize={fontSize}:x=10:y=10",
           "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "copy", outPath] outPath

/-! ## v3：字幕燒錄、逐畫格處理（pull/push，純 Lean） -/

/-- 字幕燒錄：把字幕檔（.srt／.ass）的文字永久畫進畫面，音訊保留。
    需要 ffmpeg 編有 libass（`subtitles` 濾鏡）。 -/
def burnSubtitles (inPath subPath outPath : String) : IO (Except String Unit) := do
  if !(← hasFilter "subtitles") then
    return .error "burnSubtitles：本機 ffmpeg 未編入 subtitles 濾鏡（需 libass），請安裝含 libass 的 ffmpeg"
  runOut #["-i", inPath, "-vf", s!"subtitles='{escFilterValue subPath}'",
           "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "copy", outPath] outPath

/-- 逐畫格處理：來源每格（RGBA）交給 `f`，回傳的 RGBA 寫入新影片。
    純 Lean 迴圈：`Frame.next` → `f` → `Encode.writeFrame`，不需要 C 端呼叫 Lean。
    約定：`f` 必須回傳與輸入同尺寸的 RGBA（w·h·4 bytes）；輸出僅含視訊，幀率為來源四捨五入後的整數。 -/
def mapFrames (inPath outPath : String) (f : Frame → IO ByteArray) : IO (Except String Unit) := do
  match ← probe inPath with
  | .error e => return .error e
  | .ok info =>
    match info.videoStream with
    | none => return .error "mapFrames：來源沒有視訊串流"
    | some v =>
      let fps0 := (parseRatio v.rFrameRate).round.toUInt64.toNat
      let fps := if fps0 == 0 then 30 else fps0
      match ← Frame.openVideo inPath with
      | .error e => return .error e
      | .ok h =>
        let mut enc : Option UInt64 := none
        let mut err : Option String := none
        let mut more := true
        let mut count := 0
        while more do
          match ← Frame.next h .rgba 0 0 with
          | .error e =>
            err := some e
            more := false
          | .ok none => more := false
          | .ok (some fr) =>
            let out ← f fr
            if out.size != fr.width * fr.height * 4 then
              err := some s!"mapFrames：回傳大小需為 {fr.width}×{fr.height} RGBA（{fr.width * fr.height * 4} bytes），得 {out.size}"
              more := false
            else
              if enc.isNone then
                match ← Encode.openVideo outPath fr.width fr.height fps with
                | .error e =>
                  err := some e
                  more := false
                | .ok eh => enc := some eh
              if let some eh := enc then
                match ← Encode.writeFrame eh out with
                | .error e =>
                  err := some e
                  more := false
                | .ok _ => count := count + 1
        Frame.close h
        let closed ← match enc with
          | some eh => Encode.close eh
          | none => pure (.ok ())
        if let some e := err then return .error e
        if let .error e := closed then return .error e
        if count == 0 then return .error "mapFrames：來源沒有可解碼的畫格"
        return .ok ()

end FFmpeg.Movie
