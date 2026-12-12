import FFmpeg.Frame
import IR

/-! # FFmpeg.Audio：音訊解碼與譜圖（第四階段）

C shim 內部以 swresample 把任意來源轉成交錯 f32 PCM（目標取樣率/聲道數）。
譜圖為純 Lean 的 radix-2 STFT，輸出 `IR.Tensor` [T, win/2]（幅度），可畫成
rplot 熱圖或餵模型。 -/

namespace FFmpeg

/-- 解碼後的音訊（交錯 f32，-1~1）。 -/
structure AudioData where
  sampleRate : Nat
  channels : Nat
  samples : FloatArray   -- 交錯：s[ch + frame·channels]

namespace AudioData

/-- 總樣本數（每聲道）。 -/
def count (a : AudioData) : Nat := a.samples.size / max 1 a.channels

/-- 取第 `i` 幀第 `ch` 聲道的樣本。 -/
def get (a : AudioData) (i ch : Nat) : Float :=
  let c := max 1 a.channels
  if ch < c && i < a.count then a.samples.get! (ch + i * c) else 0

/-- 時長（秒）。 -/
def duration (a : AudioData) : Float :=
  if a.sampleRate == 0 then 0 else Float.ofNat a.count / Float.ofNat a.sampleRate

/-- RMS 能量。 -/
def rms (a : AudioData) : Float :=
  let n := a.samples.size
  if n == 0 then 0
  else Float.sqrt ((a.samples.data.foldl (fun acc v => acc + v * v) 0) / Float.ofNat n)

/-- 單聲道化（平均）。 -/
def mono (a : AudioData) : AudioData :=
  if a.channels <= 1 then a
  else
    let n := a.count
    let data : Array Float := Id.run do
      let mut out : Array Float := Array.replicate n 0
      for i in [0:n] do
        let mut s := 0.0
        for ch in [0:a.channels] do
          s := s + a.get i ch
        out := out.set! i (s / Float.ofNat a.channels)
      return out
    { a with channels := 1, samples := FloatArray.mk data }

end AudioData

namespace Frame

@[extern "leanai_ffmpeg_audio_open"]
opaque audioOpenFF (path : @& String) (targetRate targetCh : UInt32) : IO UInt64

@[extern "leanai_ffmpeg_audio_read_all"]
opaque audioReadAllFF (h : UInt64) : IO ByteArray

@[extern "leanai_ffmpeg_audio_meta"]
opaque audioMetaFF (h : UInt64) : IO ByteArray

@[extern "leanai_ffmpeg_audio_close"]
opaque audioCloseFF (h : UInt64) : IO UInt32

end Frame

/-- 從 f32 LE ByteArray 建立 FloatArray。 -/
def floatArrayOfBytes (b : ByteArray) : FloatArray :=
  let n := b.size / 4
  FloatArray.mk ((Array.range n).map fun i =>
    let bits : UInt32 :=
      (b.get! (i * 4)).toUInt32 ||| ((b.get! (i * 4 + 1)).toUInt32 <<< 8) |||
      ((b.get! (i * 4 + 2)).toUInt32 <<< 16) ||| ((b.get! (i * 4 + 3)).toUInt32 <<< 24)
    (Float32.ofBits bits).toFloat)

/-- 讀取音訊為交錯 f32 PCM；`targetRate`/`targetCh` 為 0 時用原生參數。 -/
def readAudio (path : String) (targetRate targetCh : Nat) : IO (Except String AudioData) := do
  let h ← Frame.audioOpenFF path (UInt32.ofNat targetRate) (UInt32.ofNat targetCh)
  if h == 0 then
    return .error s!"無法開啟音訊（檔案不存在或沒有音訊串流）：{path}"
  try
    let m ← Frame.audioMetaFF h
    let rate := readU32LE m 0
    let ch := readU32LE m 4
    let b ← Frame.audioReadAllFF h
    return .ok { sampleRate := rate, channels := ch, samples := floatArrayOfBytes b }
  finally
    let _ ← Frame.audioCloseFF h

/-! ## FFT 與譜圖（純 Lean radix-2） -/

/-- 就地 radix-2 FFT（n 為 2 的冪）；回傳（實部, 虛部）。 -/
def fft (re im : Array Float) : Array Float × Array Float := Id.run do
  let n := re.size
  let mut r := re
  let mut m := im
  -- 位元反轉排列
  let mut j := 0
  for i in [0:n - 1] do
    if i < j then
      let tr := r[i]!
      r := r.set! i r[j]!
      r := r.set! j tr
      let tm := m[i]!
      m := m.set! i m[j]!
      m := m.set! j tm
    -- 前進到下一個反轉序號
    let mut k := n / 2
    while k <= j do
      j := j - k
      k := k / 2
    j := j + k
  -- 蝴蝶運算
  let mut size := 2
  while size <= n do
    let half := size / 2
    let step := 2.0 * 3.141592653589793 / Float.ofNat size
    for i in [0:half] do
      let ang := step * Float.ofNat i
      let wr := Float.cos ang
      let wi := -Float.sin ang
      for s in [0:n / size] do
        let a := s * size + i
        let b := a + half
        let xr := r[b]! * wr - m[b]! * wi
        let xi := r[b]! * wi + m[b]! * wr
        r := r.set! b (r[a]! - xr)
        m := m.set! b (m[a]! - xi)
        r := r.set! a (r[a]! + xr)
        m := m.set! a (m[a]! + xi)
    size := size * 2
  return (r, m)

/-- Hann 視窗。 -/
def hannWindow (n : Nat) : Array Float :=
  (Array.range n).map fun i =>
    0.5 - 0.5 * Float.cos (2.0 * 3.141592653589793 * Float.ofNat i / Float.ofNat (n - 1))

/-- STFT 幅度譜：回傳 [nFrames, win/2] 的 `IR.Tensor`（線性幅度，未正規化）。
    `win`/`hop` 需為 2 的冪／任意正整數；不足一窗的尾端捨去。 -/
def stft (a : AudioData) (win hop : Nat) : Except String IR.Tensor := do
  unless win > 0 && hop > 0 do
    throw "stft：win 與 hop 需 > 0"
  let m := if a.channels <= 1 then a else a.mono
  let n := m.count
  if n < win then
    throw s!"stft：樣本數 {n} 少於窗長 {win}"
  let mut nFrames := 0
  let mut start := 0
  while start + win <= n do
    nFrames := nFrames + 1
    start := start + hop
  let w := hannWindow win
  let half := win / 2
  let data : Array Float := Id.run do
    let mut out : Array Float := Array.replicate (nFrames * half) 0
    for t in [0:nFrames] do
      -- 取窗
      let segRe : Array Float := (Array.range win).map fun i => m.get (t * hop + i) 0 * w[i]!
      let segIm : Array Float := Array.replicate win 0
      let (re, _) := fft segRe segIm
      for k in [0:half] do
        out := out.set! (t * half + k) (Float.sqrt (re[k]! * re[k]!))
    return out
  return { shape := #[nFrames, half], data }

end FFmpeg
