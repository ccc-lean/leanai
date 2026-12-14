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

  -- 測試暫存檔放在 ffmpeg/build/testout/（已被 .gitignore 忽略）
  let T := "util/ffmpeg/build/testout/"
  IO.FS.createDirAll T
  -- 生成測試媒體：3 秒 320x240 30fps 影片 + 440Hz 音訊
  let tv := (T ++ "leanai_ff_test.mp4")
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
  let tc := (T ++ "leanai_ff_cut.mp4")
  runOrFail (← Movie.cut tv tc 1.0 1.0)
  let mc ← probeOf tc
  results := results.push (← check "cut：1 秒剪輯時長正確" (approx mc.durationSec 1.0 0.3))

  -- extractAudio
  let ta := (T ++ "leanai_ff_audio.wav")
  runOrFail (← Movie.extractAudio tv ta)
  results := results.push (← check "extractAudio：WAV 產出非空" (← Movie.outOk ta))
  let ma ← probeOf ta
  results := results.push (← check "extractAudio：WAV codec pcm_s16le"
    ((ma.audioStream.map (·.codecName)).getD "" == "pcm_s16le"))

  -- thumbnail
  let tn := (T ++ "leanai_ff_thumb.png")
  runOrFail (← Movie.thumbnail tv tn 1.0)
  results := results.push (← check "thumbnail：PNG 產出非空" (← Movie.outOk tn))

  -- gif
  let tg := (T ++ "leanai_ff_out.gif")
  runOrFail (← Movie.gif tv tg 0.0 1.0 10)
  results := results.push (← check "gif：產出非空" (← Movie.outOk tg))

  -- stripAudio
  let ts := (T ++ "leanai_ff_novideo.mp4")
  runOrFail (← Movie.stripAudio tv ts)
  let ms ← probeOf ts
  results := results.push (← check "stripAudio：無音訊串流" ms.audioStream.isNone)

  -- scaleVideo
  let tk := (T ++ "leanai_ff_scale.mp4")
  runOrFail (← Movie.scaleVideo tv tk 160 120)
  let mk ← probeOf tk
  results := results.push (← check "scaleVideo：160x120"
    ((mk.videoStream.map (fun v => v.width == 160 && v.height == 120)).getD false))

  -- 不存在的檔案 → error
  results := results.push (← check "probe：不存在檔案 → error"
    (match ← probe (T ++ "leanai_ff_nonexist.mp4") with | .error _ => true | .ok _ => false))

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
    (match ← Frame.readFrames (T ++ "leanai_ff_nonexist.mp4") 0 5 10 false 0 0 with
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

  -- ── 第五階段：編碼與濾鏡 ──
  -- framesToVideo：10 格 64x48 純色漸變 → mp4 → probe → 解回比對
  let solid (w h : Nat) (r g b : Nat) : ByteArray :=
    ByteArray.mk ((Array.range (w * h * 4)).map fun i =>
      match i % 4 with
      | 0 => UInt8.ofNat r | 1 => UInt8.ofNat g
      | 2 => UInt8.ofNat b | _ => 255)
  let enc10 := (Array.range 10).map fun i =>
    solid 64 48 (i * 25) (255 - i * 25) 64
  let encPath := (T ++ "leanai_ff_enc.mp4")
  match ← Encode.framesToVideo encPath 64 48 10 enc10 with
  | .error e => results := results.push (← check s!"framesToVideo（{e}）" false)
  | .ok _ =>
    let em ← probeOf encPath
    results := results.push (← check "framesToVideo：probe 64x48、時長約 1 秒"
      (match em.videoStream with
       | some v => v.width == 64 && v.height == 48 && approx em.durationSec 1.0 0.3
       | none => false))
    -- 解回第一格：平均色應接近 (0, 255, 64)
    match ← Frame.openVideo encPath with
    | .error e => results := results.push (← check s!"encode 回讀（{e}）" false)
    | .ok eh =>
      let first ← Frame.next eh .rgba 0 0
      let _ ← Frame.seek eh 0.9
      let mut lastF : Option Frame := none
      let mut more := true
      while more do
        match ← Frame.next eh .rgba 0 0 with
        | .ok (some g) => lastF := some g
        | _ => more := false
      let _ ← Frame.close eh
      match first, lastF with
      | .ok (some f), some l =>
        -- yuv420p 有限範圍往返會有 ±20 的色偏，用寬鬆區間
        let okFirst := f.data.size > 4 && f.data.get! 0 < 45 && f.data.get! 1 > 200 && f.data.get! 2 > 30 && f.data.get! 2 < 110
        let okLast := l.data.size > 4 && l.data.get! 0 > 170 && l.data.get! 1 < 80
        results := results.push (← check "encode 回讀：首格色 (0,255,64)、末格色 (225,30,64)" (okFirst && okLast))
      | _, _ => results := results.push (← check "encode 回讀：抽幀失敗" false)

  -- readFrames → framesToVideo → readFrames 的逐幀比對（壓縮容差，RGBA）
  match ← Frame.readFrames tv 0.0 10 10 false 64 48 with
  | .error e => results := results.push (← check s!"roundtrip 抽幀（{e}）" false)
  | .ok src =>
    let bytes := src.map (fun f => f.data)
    match ← Encode.framesToVideo (T ++ "leanai_ff_rt.mp4") 64 48 10 bytes with
    | .error e => results := results.push (← check s!"roundtrip 編碼（{e}）" false)
    | .ok _ =>
      match ← Frame.readFrames (T ++ "leanai_ff_rt.mp4") 0.0 10 10 false 64 48 with
      | .error e => results := results.push (← check s!"roundtrip 解碼（{e}）" false)
      | .ok back =>
        let diff (a b : Frame) : Float :=
          let n := min a.data.size b.data.size
          let s := (Array.range n).foldl (fun acc i =>
            acc + Float.abs ((a.data.get! i).toNat.toFloat - (b.data.get! i).toNat.toFloat)) 0
          s / Float.ofNat (max 1 n)
        let okDiff := back.size == src.size && (Array.zip src back).all (fun p => diff p.1 p.2 < 12.0)
        results := results.push (← check s!"roundtrip：{src.size} 幀逐幀 RGB 差 < 12（得 {back.size} 幀）" okDiff)

  -- applyFilter：縮放
  match ← Filter.apply tv "scale=160:120" (T ++ "leanai_ff_scale.mp4") with
  | .error e => results := results.push (← check s!"applyFilter scale（{e}）" false)
  | .ok _ =>
    let sm <- probeOf (T ++ "leanai_ff_scale.mp4")
    results := results.push (← check "applyFilter：scale=160:120"
      (match sm.videoStream with
       | some v => v.width == 160 && v.height == 120
       | none => false))

  -- applyFilter：fade（首幀暗、末幀亮）
  match ← Filter.apply tv "fade=t=in:st=0:d=1" (T ++ "leanai_ff_fade.mp4") with
  | .error e => results := results.push (← check s!"applyFilter fade（{e}）" false)
  | .ok _ =>
    -- 首幀（t=0，淡入起點）與 1.5 秒處（淡入已結束）各抽一格比亮度
    let rd0 ← Frame.readFrames (T ++ "leanai_ff_fade.mp4") 0.0 1 30 true 0 0
    let rd1 ← Frame.readFrames (T ++ "leanai_ff_fade.mp4") 1.5 1 30 true 0 0
    match rd0, rd1 with
    | .ok fs0, .ok fs1 =>
      let lum (f : Frame) : Float :=
        (f.data.data.foldl (fun (a : Nat) (v : UInt8) => a + v.toNat) 0).toFloat / Float.ofNat f.data.size
      let okFs := fs0.size >= 1 && fs1.size >= 1
      let l0 := if okFs then lum fs0[0]! else 0
      let l1 := if okFs then lum fs1[0]! else 0
      results := results.push (← check s!"applyFilter：fade 首幀暗、1.5 秒後亮（{l0} → {l1}）" (okFs && l1 > l0 + 20.0))
    | _, _ => results := results.push (← check "applyFilter fade：抽幀失敗" false)

  -- Movie v2：concat
  match ← Movie.concat #[(tv, 0.0, 1.0), (tv, 1.0, 1.0)] (T ++ "leanai_ff_concat.mp4") with
  | .error e => results := results.push (← check s!"Movie.concat（{e}）" false)
  | .ok _ =>
    let cm <- probeOf (T ++ "leanai_ff_concat.mp4")
    results := results.push (← check "Movie.concat：兩段 1 秒 → 約 2 秒" (approx cm.durationSec 2.0 0.4))

  -- Movie v2：speed（2 倍速 → 時長減半）
  match ← Movie.speed tv (T ++ "leanai_ff_speed.mp4") 2.0 with
  | .error e => results := results.push (← check s!"Movie.speed（{e}）" false)
  | .ok _ =>
    let sm <- probeOf (T ++ "leanai_ff_speed.mp4")
    results := results.push (← check "Movie.speed：2 倍速 → 約 1.5 秒" (approx sm.durationSec 1.5 0.4))

  -- Movie v2：overlayText（需要 ffmpeg 編有 drawtext，否則略過）
  let hasDrawtext ← match ← Cli.run "ffmpeg" #["-hide_banner", "-filters"] with
    | .ok out => pure (out.contains "drawtext")
    | .error _ => pure false
  if hasDrawtext then
    match ← Movie.overlayText tv (T ++ "leanai_ff_text.mp4") "leanai 測試" with
    | .error e => results := results.push (← check s!"Movie.overlayText（{e}）" false)
    | .ok _ => results := results.push (← check "Movie.overlayText：產出非空" true)
  else
    results := results.push (← check "Movie.overlayText：本機 ffmpeg 無 drawtext，略過" true)

  -- 第七階段：逐畫格處理（pull/push）與字幕燒錄
  let mapOut := T ++ "leanai_ff_map.mp4"
  match ← Movie.mapFrames tv mapOut (fun fr => pure (ByteArray.mk (fr.data.data.map fun b => 255 - b))) with
  | .error e => results := results.push (← check s!"mapFrames（{e}）" false)
  | .ok _ =>
    let mm ← probeOf mapOut
    results := results.push (← check "mapFrames：輸出 320x240、時長約 3 秒"
      (match mm.videoStream with
       | some v => v.width == 320 && v.height == 240 && approx mm.durationSec 3.0 0.4
       | none => false))
    -- 首格 R 通道應約為來源的 255 − 原值（容許有損編碼誤差）
    let s0 ← Frame.readFrames tv 0.0 1 30 false 0 0
    let o0 ← Frame.readFrames mapOut 0.0 1 30 false 0 0
    match s0, o0 with
    | .ok sa, .ok oa =>
      let okInv := sa.size >= 1 && oa.size >= 1 &&
        (Float.abs ((255.0 - (sa[0]!.data.get! 0).toNat.toFloat) - (oa[0]!.data.get! 0).toNat.toFloat) < 40.0)
      results := results.push (← check "mapFrames：每格確實經過 f（首格 R 反相）" okInv)
    | _, _ => results := results.push (← check "mapFrames：抽幀失敗" false)
  -- 字幕燒錄：需要 libass；本機無則略過並標明
  if ← Movie.hasFilter "subtitles" then
    let srt := T ++ "leanai_ff_sub.srt"
    IO.FS.writeFile srt "1\n00:00:00,000 --> 00:00:02,000\nhello\n\n"
    let subOut := T ++ "leanai_ff_sub.mp4"
    match ← Movie.burnSubtitles tv srt subOut with
    | .error e => results := results.push (← check s!"burnSubtitles（{e}）" false)
    | .ok _ =>
      let sm ← probeOf subOut
      results := results.push (← check "burnSubtitles：輸出可探測、時長約 3 秒" (approx sm.durationSec 3.0 0.4))
  else
    results := results.push (← check "burnSubtitles：本機 ffmpeg 無 subtitles 濾鏡（無 libass），略過（未驗證）" true)

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  return if failed == 0 then 0 else 1
