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

  -- ── 第二階段：libav FFI 解碼 ──
  match ← Frame.openVideo tv with
  | .error e => results := results.push (← check s!"FFI：開啟影片（{e}）" false)
  | .ok h =>
    -- 第一幀：原生解析度 RGBA
    match ← Frame.next h .rgba 0 0 with
    | .error e => results := results.push (← check s!"FFI：讀取第一幀（{e}）" false)
    | .ok none => results := results.push (← check "FFI：讀取第一幀" false)
    | .ok (some f) =>
      results := results.push (← check "FFI：第一幀 320x240 RGBA 大小正確"
        (f.width == 320 && f.height == 240 && f.data.size == 320 * 240 * 4
          && f.index == 1 && f.ptsMs < 100))
      -- 灰階
    match ← Frame.seek h 0.0 with
    | .error _ => results := results.push (← check "FFI：seek 回起點" false)
    | .ok _ =>
      match ← Frame.next h .gray8 0 0 with
      | .ok (some g) =>
        results := results.push (← check "FFI：GRAY8 大小正確" (g.data.size == 320 * 240))
      | _ => results := results.push (← check "FFI：GRAY8 大小正確" false)
      -- seek 到 1.5 秒
      match ← Frame.seek h 1.5 with
      | .error _ => results := results.push (← check "FFI：seek 1.5s" false)
      | .ok _ =>
        let mut f2pts := 0
        let mut okSkip := false
        for _ in [0:120] do
          match ← Frame.next h .rgba 0 0 with
          | .ok (some f2) =>
            f2pts := f2.ptsMs
            if f2.ptsMs >= 1450 then okSkip := true
          | _ => break
        results := results.push (← check s!"FFI：seek 1.5s 後解到 ≥1450ms（最後 pts={f2pts}）" okSkip)
      -- 縮放到 160x120（重開一個 handle，驗證 sws 縮放路徑本身）
      match ← Frame.openVideo tv with
      | .ok h2 =>
        match ← Frame.next h2 .rgba 160 120 with
        | .ok (some fs) =>
          results := results.push (← check "FFI：縮放 160x120"
            (fs.width == 160 && fs.height == 120 && fs.data.size == 160 * 120 * 4))
        | .ok none => results := results.push (← check "FFI：縮放 160x120（EOF！）" false)
        | .error e => results := results.push (← check s!"FFI：縮放 160x120（{e}）" false)
        Frame.close h2
      | .error e => results := results.push (← check s!"FFI：縮放（重開失敗 {e}）" false)
    Frame.close h

  -- readFrames：10 幀 @ 10fps，灰階
  match ← Frame.readFrames tv 0.0 10 10 true 0 0 with
  | .error e => results := results.push (← check s!"readFrames（{e}）" false)
  | .ok fs =>
    let mono := fs.all (fun f => f.ptsMs < 1100 && f.data.size == 320 * 240)
    let ptsRising := (fs.zip (fs.drop 1)).all (fun p => p.1.ptsMs <= p.2.ptsMs)
    results := results.push (← check s!"readFrames：10 幀 @10fps、灰階、pts 遞增（得 {fs.size} 幀）"
      (fs.size == 10 && mono && ptsRising))

  -- readFrames：不存在檔案 → error
  results := results.push (← check "readFrames：不存在檔案 → error"
    (match ← Frame.readFrames "/tmp/leanai_ff_nonexist.mp4" 0 5 10 false 0 0 with
     | .error _ => true | .ok _ => false))

  -- 全片解碼：3 秒 30fps 應有約 90 幀
  match ← Frame.readFrames tv 0.0 1000 30 false 0 0 with
  | .error e => results := results.push (← check s!"全片解碼（{e}）" false)
  | .ok fs =>
    results := results.push (← check s!"全片解碼：約 90 幀（得 {fs.size}）"
      (fs.size >= 85 && fs.size <= 95))

  -- ── 第三階段：張量互通 ──
  -- 合成 RGBA 畫格（1x2：紅、綠）
  let rgbaBytes : ByteArray := ByteArray.mk (#[255, 0, 0, 255, 0, 255, 0, 255])
  let synthRgba : Frame := { index := 1, width := 2, height := 1, ptsMs := 0, data := rgbaBytes }
  match Frame.toTensorRGB synthRgba with
  | .ok t =>
    results := results.push (← check "toTensorRGB：[H,W,3] 與 0~1 值"
      (t.shape == #[1, 2, 3] && t.data == #[1.0, 0.0, 0.0, 0.0, 1.0, 0.0]))
  | .error _ => results := results.push (← check "toTensorRGB" false)
  -- 合成灰階畫格（2x1：128, 0）
  let grayBytes : ByteArray := ByteArray.mk (#[128, 0])
  let synthGray : Frame := { index := 1, width := 2, height := 1, ptsMs := 0, data := grayBytes }
  match Frame.toTensorGray synthGray with
  | .ok t =>
    results := results.push (← check "toTensorGray：值 = 128/255"
      (t.shape == #[1, 2] && Float.abs (t.data.getD 0 0 - 128.0 / 255.0) < 1.0e-6
        && t.data.getD 1 0 == 0.0))
  | .error _ => results := results.push (← check "toTensorGray" false)
  -- framesToTensor：兩個相同灰階畫格 → [2,1,2,1]
  match framesToTensor #[synthGray, synthGray] with
  | .ok t =>
    results := results.push (← check "framesToTensor：[T,H,W,C]"
      (t.shape == #[2, 1, 2, 1] && t.data.size == 4))
  | .error _ => results := results.push (← check "framesToTensor" false)
  -- 整合：從測試影片抽 32x32 灰階 → toFlatTensor [1,1024]，值域 0~1
  match ← Frame.readFrames tv 0.0 1 6 true 32 32 with
  | .ok fs =>
    if fs.isEmpty then
      results := results.push (← check "toFlatTensor：抽幀" false)
    else
      let f := fs.getD 0 default
      match Frame.toFlatTensor f with
      | .ok t =>
        let inRange := t.data.all (fun v => v >= 0.0 && v <= 1.0)
        results := results.push (← check "toFlatTensor：[1,1024]、值域 0~1"
          (t.shape == #[1, 1024] && inRange))
      | .error _ => results := results.push (← check "toFlatTensor" false)
  | .error _ => results := results.push (← check "toFlatTensor：抽幀（error）" false)

  -- ── 第四階段：音訊 ──
  -- FFT 純度檢查：常數 1（n=8）→ re[0] = 8，其餘 ≈ 0
  let (re8, im8) := fft (Array.replicate 8 1.0) (Array.replicate 8 0.0)
  results := results.push (← check "fft：常數訊號 → 只有 DC"
    (Float.abs (re8.getD 0 0 - 8.0) < 1.0e-3
      && (re8.drop 1).all (fun v => Float.abs v < 1.0e-3)
      && (im8.all (fun v => Float.abs v < 1.0e-3))))
  -- FFT 脈衝檢查：[1,0,0,...] → 全為 1
  let (reI, _) := fft ((Array.range 8).map (fun i => if i == 0 then 1.0 else 0.0)) (Array.replicate 8 0.0)
  results := results.push (← check "fft：脈衝 → 平坦頻譜"
    (reI.all (fun v => Float.abs (v - 1.0) < 1.0e-3)))

  -- readAudio：從測試影片（440Hz sine）解碼為 mono 44100
  match ← readAudio tv 44100 1 with
  | .error e => results := results.push (← check s!"readAudio（{e}）" false)
  | .ok a =>
    results := results.push (← check "readAudio：44100Hz mono、時長約 3 秒"
      (a.sampleRate == 44100 && a.channels == 1 && approx a.duration 3.0 0.3))
    results := results.push (← check "readAudio：值域 -1~1、RMS > 0.05"
      (a.samples.data.all (fun v => v >= -1.0 && v <= 1.0) && a.rms > 0.05))
    -- STFT：峰值頻率應為 440Hz
    match stft a 1024 512 with
    | .error e => results := results.push (← check s!"stft（{e}）" false)
    | .ok spec =>
      let halfBins := spec.shape[1]!
      let (bestBin, _) := (spec.data.zipIdx).foldl
        (fun acc p => if p.1 > acc.2 then ((p.2 % halfBins), p.1) else acc)
        (0, -1.0)
      results := results.push (← check s!"stft：峰值頻率 ≈ 440Hz（得 {bestBin * 44100 / 1024}）"
        (Float.abs (Float.ofNat (bestBin * 44100 / 1024) - 440.0) < 30.0))

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  return if failed == 0 then 0 else 1
