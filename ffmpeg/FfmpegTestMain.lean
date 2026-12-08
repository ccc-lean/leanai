import FFmpeg

/-! # FFmpeg 第一階段測試：CLI 包裝與探測

測試媒體一律以 lavfi 現場生成（不提交影音檔）。 -/

open FFmpeg

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

/-- 執行 ffprobe（測試輔助）。 -/
def probeOf (path : String) : IO MediaInfo := do
  match ← probe path with
  | .ok m => return m
  | .error e => throw (IO.userError s!"probe 失敗：{e}")

def runOrFail {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok a => pure a
  | .error msg => throw (IO.userError msg)

def approx (a b tol : Float) : Bool := Float.abs (a - b) < tol

def main : IO UInt32 := do
  let mut results : Array Bool := #[]

  -- 工具可用性
  let hasFfmpeg ← Cli.ffmpegAvailable
  let hasFfprobe ← Cli.ffprobeAvailable
  results := results.push (← check "ffmpeg / ffprobe 可用" (hasFfmpeg && hasFfprobe))
  if !(hasFfmpeg && hasFfprobe) then
    IO.println "（未安裝 ffmpeg，略過其餘測試）"
    return if results.all id then 0 else 1
  match ← Cli.version "ffmpeg" with
  | .ok v => IO.println s!"  {v}"
  | .error _ => pure ()

  -- 生成測試媒體：3 秒 320x240 30fps 影片 + 440Hz 音訊
  let tv := "/tmp/leanai_ff_test.mp4"
  match ← Cli.run "ffmpeg" #["-y", "-hide_banner",
      "-f", "lavfi", "-i", "testsrc2=size=320x240:rate=30:duration=3",
      "-f", "lavfi", "-i", "sine=frequency=440:duration=3",
      "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", tv] with
  | .ok _ => pure ()
  | .error e => throw (IO.userError s!"生成測試媒體失敗：{e}")

  -- probe
  let m ← probeOf tv
  results := results.push (← check "probe：時長約 3 秒" (approx m.durationSec 3.0 0.5))
  results := results.push (← check "probe：formatName 含 mp4" (m.formatName.contains "mp4"))
  results := results.push (← check "probe：bitRate > 0" (m.bitRate > 0))
  match m.videoStream with
  | some v =>
    results := results.push (← check "probe：視訊 320x240，codec h264，30fps"
      (v.width == 320 && v.height == 240 && v.codecName == "h264"
        && approx (parseRatio v.rFrameRate) 30.0 0.01))
  | none => results := results.push (← check "probe：有視訊串流" false)
  match m.audioStream with
  | some a =>
    results := results.push (← check "probe：音訊 44100Hz" (a.sampleRate == 44100 || a.sampleRate == 48000))
  | none => results := results.push (← check "probe：有音訊串流" false)

  -- parseRatio
  results := results.push (← check "parseRatio：30/1 → 30" (approx (parseRatio "30/1") 30.0 0.0001))
  results := results.push (← check "parseRatio：30000/1001 → 29.97" (approx (parseRatio "30000/1001") 29.97 0.01))
  results := results.push (← check "formatTime：3.5 秒" (formatTime 3.5 == "0:0:3.500"))

  -- cut（串流複製）
  let tc := "/tmp/leanai_ff_cut.mp4"
  runOrFail (← Movie.cut tv tc 1.0 1.0)
  let mc ← probeOf tc
  results := results.push (← check "cut：1 秒剪輯時長正確" (approx mc.durationSec 1.0 0.3))

  -- extractAudio
  let ta := "/tmp/leanai_ff_audio.wav"
  runOrFail (← Movie.extractAudio tv ta)
  results := results.push (← check "extractAudio：WAV 產出非空" (← Movie.outOk ta))
  let ma ← probeOf ta
  results := results.push (← check "extractAudio：WAV codec pcm_s16le"
    ((ma.audioStream.map (·.codecName)).getD "" == "pcm_s16le"))

  -- thumbnail
  let tn := "/tmp/leanai_ff_thumb.png"
  runOrFail (← Movie.thumbnail tv tn 1.0)
  results := results.push (← check "thumbnail：PNG 產出非空" (← Movie.outOk tn))

  -- gif
  let tg := "/tmp/leanai_ff_out.gif"
  runOrFail (← Movie.gif tv tg 0.0 1.0 10)
  results := results.push (← check "gif：產出非空" (← Movie.outOk tg))

  -- stripAudio
  let ts := "/tmp/leanai_ff_novideo.mp4"
  runOrFail (← Movie.stripAudio tv ts)
  let ms ← probeOf ts
  results := results.push (← check "stripAudio：無音訊串流" ms.audioStream.isNone)

  -- scaleVideo
  let tk := "/tmp/leanai_ff_scale.mp4"
  runOrFail (← Movie.scaleVideo tv tk 160 120)
  let mk ← probeOf tk
  results := results.push (← check "scaleVideo：160x120"
    ((mk.videoStream.map (fun v => v.width == 160 && v.height == 120)).getD false))

  -- 不存在的檔案 → error
  results := results.push (← check "probe：不存在檔案 → error"
    (match ← probe "/tmp/leanai_ff_nonexist.mp4" with | .error _ => true | .ok _ => false))

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  return if failed == 0 then 0 else 1
