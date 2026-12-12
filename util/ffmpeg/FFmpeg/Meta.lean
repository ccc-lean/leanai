/-! # FFmpeg 套件：資料結構與公用工具

定位類比：Python 的 `ffmpeg-python` + `PyAV` + `moviepy` 三合一。
libav 的解碼/編碼全關在 C shim 內；Lean 端只看到 ByteArray 與純值。 -/

namespace FFmpeg

/-- 單一串流（視訊或音訊）的資訊。 -/
structure StreamInfo where
  index : Nat
  codecType : String   -- "video" / "audio"
  codecName : String
  width : Nat          -- 視訊用
  height : Nat
  rFrameRate : String  -- 視訊用，如 "30000/1001"
  durationSec : Float
  sampleRate : Nat     -- 音訊用
  channels : Nat       -- 音訊用
  deriving Repr, Inhabited

/-- 媒體檔案的整體資訊。 -/
structure MediaInfo where
  formatName : String
  durationSec : Float
  bitRate : Nat
  streams : Array StreamInfo
  deriving Repr, Inhabited

namespace MediaInfo

/-- 第一個視訊串流。 -/
def videoStream (m : MediaInfo) : Option StreamInfo :=
  m.streams.find? (fun s => s.codecType == "video")

/-- 第一個音訊串流。 -/
def audioStream (m : MediaInfo) : Option StreamInfo :=
  m.streams.find? (fun s => s.codecType == "audio")

end MediaInfo

/-- 把十進位字串轉 Float（Lean 4.36 沒有 `String.toFloat?`）：
    "3.000000" → 3.0、"-1.5" → -1.5。 -/
def strToFloat (s : String) : Float :=
  let neg := s.startsWith "-"
  let body := if neg then (s.drop 1).toString else s
  let v := match body.splitOn "." with
    | [i] => Float.ofNat (i.toNat?.getD 0)
    | [i, f] =>
      let denom := Float.ofNat (10 ^ f.length)
      Float.ofNat (i.toNat?.getD 0) + Float.ofNat (f.toNat?.getD 0) / denom
    | _ => 0
  if neg then -v else v

/-- 解析 ffmpeg 的幀率字串："30/1" → 30、"30000/1001" → 29.97。 -/
def parseRatio (s : String) : Float :=
  match s.splitOn "/" with
  | [a] => strToFloat a
  | [a, b] =>
    let d := strToFloat b
    if d == 0 then 0 else strToFloat a / d
  | _ => 0

/-- 把秒數格式化為 ffmpeg 慣用的 "HH:MM:SS.mmm"。 -/
def formatTime (sec : Float) : String :=
  let ms := (sec * 1000).toUInt64.toNat
  let h := ms / 3600000
  let m := (ms % 3600000) / 60000
  let s := (ms % 60000) / 1000
  let r := ms % 1000
  s!"{h}:{m}:{s}.{r}"

/-! ## 小端讀取（C shim 的二進位欄位） -/

/-- 從 ByteArray 讀小端 u64（越界視為 0）。 -/
def readU64LE (b : ByteArray) (off : Nat) : Nat :=
  (List.range 8).foldl (fun acc i =>
    acc + (b.get! (off + i)).toNat * (2 ^ (8 * i))) 0

/-- 從 ByteArray 讀小端 u32（越界視為 0）。 -/
def readU32LE (b : ByteArray) (off : Nat) : Nat :=
  (List.range 4).foldl (fun acc i =>
    acc + (b.get! (off + i)).toNat * (2 ^ (8 * i))) 0

end FFmpeg
