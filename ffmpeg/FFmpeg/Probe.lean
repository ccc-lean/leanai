import FFmpeg.Cli
import Lean.Data.Json

/-! # 媒體探測：ffprobe JSON → `MediaInfo` -/

namespace FFmpeg
open Lean

private def getStr (j : Json) (k : String) : String :=
  match j.getObjVal? k with
  | .ok v => match v.getStr? with
    | .ok s => s
    | .error _ => toString v
  | .error _ => ""

private def getNat (j : Json) (k : String) : Nat :=
  (getStr j k).toNat?.getD 0

private def getFloat (j : Json) (k : String) : Float :=
  strToFloat (getStr j k)

private def getStream (j : Json) : Except String StreamInfo := do
  let idx ← match j.getObjVal? "index" with
    | .ok v => match v.getInt? with
      | .ok i => pure i.toNat
      | .error _ => pure 0
    | .error _ => pure 0
  return {
    index := idx
    codecType := getStr j "codec_type"
    codecName := getStr j "codec_name"
    width := getNat j "width"
    height := getNat j "height"
    rFrameRate := getStr j "r_frame_rate"
    durationSec := getFloat j "duration"
    sampleRate := getNat j "sample_rate"
    channels := getNat j "channels"
  }

/-- 解析 ffprobe 的 JSON 輸出。 -/
def MediaInfo.fromJson (j : Json) : Except String MediaInfo := do
  let fmt ← j.getObjVal? "format"
  let streams ← do
    match fmt.getObjVal? "streams" with
    | .ok v => v.getArr?
    | .error _ =>
      match j.getObjVal? "streams" with
      | .ok v => v.getArr?
      | .error e => throw e
  let ss ← streams.mapM getStream
  return {
    formatName := getStr fmt "format_name"
    durationSec := getFloat fmt "duration"
    bitRate := getNat fmt "bit_rate"
    streams := ss
  }

/-- 探測媒體檔案：時長、串流、編碼、幀率、解析度。 -/
def probe (path : String) : IO (Except String MediaInfo) := do
  match ← Cli.run "ffprobe"
      #["-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", path] with
  | .error e => return .error e
  | .ok out =>
    match Json.parse out with
    | .error e => return .error s!"ffprobe 輸出解析失敗：{e}"
    | .ok j => return MediaInfo.fromJson j

end FFmpeg
