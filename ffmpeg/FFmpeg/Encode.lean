import FFmpeg.Frame

/-! # FFmpeg.Encode：RGBA 畫格序列 → 影片（第五階段）

C shim 內部以 swscale 轉 yuv420p、avcodec 編碼（預設 libx264）、avformat 寫容器；
Lean 端只看到 UInt64 handle 與 ByteArray。
需先 `sh ffmpeg/build.sh` 建置 shim，執行檔以 `ffmpegLinkArgs` 連結。 -/

namespace FFmpeg

namespace Frame

@[extern "leanai_ffmpeg_encode_open"]
opaque encodeOpenFF (path : @& String) (w h fpsNum fpsDen : UInt32) (codec : @& String) : IO UInt64

@[extern "leanai_ffmpeg_encode_frame"]
opaque encodeFrameFF (h : UInt64) (rgba : @& ByteArray) : IO UInt32

@[extern "leanai_ffmpeg_encode_close"]
opaque encodeCloseFF (h : UInt64) : IO UInt32

end Frame

namespace Encode

/-- 開啟輸出影片編碼器（handle 模式）；失敗 → error。 -/
def openVideo (path : String) (w h fps : Nat) (codec : String := "libx264") :
    IO (Except String UInt64) := do
  let h ← Frame.encodeOpenFF path (UInt32.ofNat w) (UInt32.ofNat h)
      (UInt32.ofNat fps) 1 codec
  if h == 0 then
    return .error s!"無法開啟編碼器（尺寸需 > 0、fps 需 > 0、編解碼器不存在）：{path}"
  return .ok h

/-- 寫入一格 RGBA 畫格（w·h·4 bytes）。 -/
def writeFrame (h : UInt64) (rgba : ByteArray) : IO (Except String Unit) := do
  match ← Frame.encodeFrameFF h rgba with
  | 0 => return .ok ()
  | 1 => return .error "encode：畫格大小與編碼器設定不符（需 w·h·4 bytes 的 RGBA）"
  | 2 => return .error "encode：swscale 轉換失敗"
  | _ => return .error "encode：寫出畫格失敗"

/-- 收尾（沖刷編碼器、寫 trailer）並釋放資源。 -/
def close (h : UInt64) : IO (Except String Unit) := do
  let rc ← Frame.encodeCloseFF h
  if rc == 0 then return .ok () else return .error "encode：收尾失敗"

/-- RGBA 畫格序列 → 影片檔。 -/
def framesToVideo (path : String) (w h fps : Nat) (frames : Array ByteArray)
    (codec : String := "libx264") : IO (Except String Unit) := do
  match ← openVideo path w h fps codec with
  | .error e => return .error e
  | .ok h =>
    -- shim 的 encodeClose 對已釋放/未寫完的 handle 也安全（enc_finish 失敗只回 rc）
    for f in frames do
      match ← writeFrame h f with
      | .error e =>
        let _ ← Frame.encodeCloseFF h
        return .error e
      | .ok _ => pure ()
    close h

end Encode

/-! ## 濾鏡（libavfilter 一次式） -/

namespace Frame

@[extern "leanai_ffmpeg_filter_apply"]
opaque filterApplyFF (inPath desc outPath : @& String) : IO UInt32

end Frame

/-- 對影片套用 libavfilter 濾鏡描述（一次套多個，如 "scale=640:360,fade=t=in"）。
    輸出為重編碼的視訊流（yuv420p/libx264），不含音訊。 -/
def applyFilter (inPath outPath filterDesc : String) : IO (Except String Unit) := do
  match ← Frame.filterApplyFF inPath filterDesc outPath with
  | 0 => return .ok ()
  | 1 => return .error s!"無法開啟輸入影片：{inPath}"
  | 2 => return .error "解碼失敗（沒有視訊串流或不支援的編碼）"
  | 3 => return .error s!"濾鏡圖建立失敗：{filterDesc}"
  | _ => return .error "編碼輸出失敗"

end FFmpeg
