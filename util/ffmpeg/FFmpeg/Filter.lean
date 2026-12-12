import FFmpeg.Frame

/-! # FFmpeg.Filter：libavfilter 濾鏡圖（第五階段）

一次套用一整段濾鏡描述（如 `"scale=640:360,fade=t=in:st=0:d=1"`）。
解碼、濾鏡、編碼都在 C shim 內完成；Lean 端只傳路徑與描述字串。
濾鏡輸出固定為 yuv420p / libx264，且不含音訊。 -/

namespace FFmpeg

namespace Frame

@[extern "leanai_ffmpeg_filter_apply"]
opaque filterApplyFF (inPath desc outPath : @& String) : IO UInt32

end Frame

namespace Filter

/-- 對影片套用 libavfilter 濾鏡描述並輸出影片。 -/
def apply (inPath desc outPath : String) : IO (Except String Unit) := do
  match ← Frame.filterApplyFF inPath desc outPath with
  | 0 => return .ok ()
  | 1 => return .error s!"無法開啟輸入影片：{inPath}"
  | 2 => return .error "解碼失敗（沒有視訊串流或不支援的編碼）"
  | 3 => return .error s!"濾鏡圖建立失敗：{desc}"
  | _ => return .error "編碼輸出失敗"

end Filter

end FFmpeg
