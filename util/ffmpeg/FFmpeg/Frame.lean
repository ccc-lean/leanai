import FFmpeg.Meta

/-! # FFmpeg.Frame：libav 逐畫格解碼（第二階段）

C shim（`c/leanai_ffmpeg_shim.c`）內部處理 avformat/avcodec/swscale；
Lean 端只看到 ByteArray 與 UInt64 handle。
需先 `sh ffmpeg/build.sh` 建置 shim，執行檔以 `ffmpegLinkArgs` 連結。 -/

namespace FFmpeg

/-- 畫素格式。 -/
inductive PixFmt where
  | rgba    -- 4 bytes/px
  | gray8   -- 1 byte/px

/-- 一個解碼後的畫格（連續畫素，無 padding）。 -/
structure Frame where
  index : Nat        -- 解碼序號（1 起算）
  width : Nat
  height : Nat
  ptsMs : Nat        -- 簡報時間戳（毫秒）
  data : ByteArray   -- RGBA（w·h·4 bytes）或 GRAY8（w·h bytes）
  deriving Inhabited

namespace Frame

@[extern "leanai_ffmpeg_open"]
opaque openFF (path : @& String) : IO UInt64

@[extern "leanai_ffmpeg_seek"]
opaque seekFF (h : UInt64) (ms : UInt64) : IO UInt32

@[extern "leanai_ffmpeg_next_frame"]
opaque nextFF (h : UInt64) (pixfmt : UInt32) (dstW dstH : UInt32) : IO ByteArray

@[extern "leanai_ffmpeg_frame_meta"]
opaque metaFF (h : UInt64) : IO ByteArray

@[extern "leanai_ffmpeg_close"]
opaque closeFF (h : UInt64) : IO UInt32

/-- 開啟影片檔；失敗（檔案不存在或沒有視訊串流）→ error。 -/
def openVideo (path : String) : IO (Except String UInt64) := do
  let h ← openFF path
  if h == 0 then
    return .error s!"無法開啟影片（檔案不存在或沒有視訊串流）：{path}"
  return .ok h

/-- 跳到指定秒數（僅對齊關鍵畫格）。 -/
def seek (h : UInt64) (sec : Float) : IO (Except String Unit) := do
  let rc ← seekFF h (UInt64.ofNat ((sec * 1000).toUInt64.toNat))
  if rc == 0 then return .ok ()
  return .error s!"seek 失敗（rc = {rc}）"

/-- 讀下一畫格；EOF → none。`dstW`/`dstH` 為 0 時用原生解析度。 -/
def next (h : UInt64) (fmt : PixFmt) (dstW dstH : Nat) : IO (Except String (Option Frame)) := do
  let b ← nextFF h (match fmt with | .rgba => 0 | .gray8 => 1)
      (UInt32.ofNat dstW) (UInt32.ofNat dstH)
  if b.size == 0 then
    return .ok none
  let m ← metaFF h
  let idx := readU64LE m 0
  let w := readU32LE m 8
  let hh := readU32LE m 12
  let ms := readU64LE m 16
  return .ok (some { index := idx, width := w, height := hh, ptsMs := ms, data := b })

/-- 關閉並釋放解碼資源。 -/
def close (h : UInt64) : IO Unit := do
  let _ ← closeFF h

/-- 讀取畫格序列：從 `startSec` 起、依 `fps` 抽樣、最多 `count` 個。
    `dstW`/`dstH` 非 0 時用 swscale 縮放；`gray` 時輸出 GRAY8。 -/
def readFrames (path : String) (startSec : Float) (count fps : Nat)
    (gray : Bool := false) (dstW dstH : Nat := 0) : IO (Except String (Array Frame)) := do
  match ← openVideo path with
  | .error e => return .error e
  | .ok h =>
    try
      let fmt := if gray then PixFmt.gray8 else PixFmt.rgba
      match ← seek h startSec with
      | .error e => return .error e
      | .ok _ =>
        let startMs := (startSec * 1000).toUInt64.toNat
        let stepMs := if fps == 0 then 33 else 1000 / fps
        let mut target := startMs
        let mut out : Array Frame := #[]
        let mut done := false
        while !done do
          match ← next h fmt dstW dstH with
          | .error e => return .error e
          | .ok none => done := true
          | .ok (some f) =>
            if f.ptsMs + stepMs / 2 >= target then
              out := out.push f
              target := target + stepMs
              if out.size >= count then done := true
        return .ok out
    finally
      close h

end Frame

end FFmpeg
