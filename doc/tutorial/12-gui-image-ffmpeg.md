# 12 GUI、影像與影音：桌面視窗、圖片處理、影片剪輯

- **對應 Python 套件**：Tauri / Electron（桌面視窗）、Pillow / OpenCV 精簡版（影像）、ffmpeg-python + PyAV + moviepy（影音）
- **學完能做什麼**：開一個 Lean 驅動的桌面視窗（HTML 畫面 + Lean 邏輯）、用 `imgtool` 或函式庫處理 BMP/PNG/JPEG 圖片、探測/剪輯影片並把畫格抽成張量餵給模型

## 直覺：三種「離開終端機」的方式

前面章節的程式都在終端機裡印字。這一章的三個套件讓 Lean 碰到真實世界：

- **`util/gui/`**：視窗外殼是 Rust/Tauri + 作業系統內建的 WebView（macOS 是 WebKit、Linux 是 WebKitGTK）。你寫 HTML/CSS/JS 當畫面，Lean 負責全部應用邏輯，兩邊用「命令字串」互呼叫。可以想成「不用 Electron、不用 Node 的 Tauri 精簡版」。
- **`util/image/`**：純 Lean 影像處理，**不需要任何原生後端**。影像就是一塊 `ByteArray`（寬 × 高 × 通道），濾鏡、邊緣偵測、色彩轉換都是對這塊陣列的函數。BMP/PNG/JPEG/PPM 的編解碼也全部是 Lean 寫的。
- **`util/ffmpeg/`**：影音處理的包裝層。簡單操作（探測、剪輯、轉檔）呼叫 `ffmpeg`/`ffprobe` 命令列；逐畫格解碼、音訊 PCM、編碼則走 libav 的 C shim（FFI）。定位就是 ffmpeg-python + PyAV + moviepy 三合一。

三者的前置需求差很多，先看清楚再動手：

| 套件 | 原生前置 | 純 Lean 部分 |
|---|---|---|
| `gui` | Rust（cargo）+ `sh util/gui/native/build.sh`；Linux 另需 WebKitGTK 開發套件 | 協定解析（`guiprotocoltest` 不需視窗） |
| `image` | 無 | 全部 |
| `ffmpeg` | PATH 上有 `ffmpeg`/`ffprobe`（CLI 部分）；libav 開發函式庫 + `sh util/ffmpeg/build.sh`（逐畫格/編碼部分） | 型別與 API 本身 |

## 1. GUI：HTML 畫面 + Lean 邏輯

### 前置步驟（只需一次）

macOS（需 Xcode 命令列工具與 Rust）：

```bash
sh util/gui/native/build.sh    # 建置 Rust（Tauri）靜態函式庫 + C 薄包裝 + 修補版 leanrt
lake build guihello
./.lake/build/bin/guihello
```

Linux（Ubuntu 24.04 已驗證）：

```bash
sudo apt-get install -y libwebkit2gtk-4.1-dev libgtk-3-dev libayatana-appindicator3-dev librsvg2-dev
sh util/gui/native/build.sh && lake build guihello && ./.lake/build/bin/guihello
```

`guihello` 是計數器 + 問候示範：按「+1」時 JS 呼叫 Lean 計數、回傳新數字；輸入名字按「問候」時 Lean 反過來用 `eval` 改頁面文字。

> 注意：`guiprogress`（素數計數 + 進度條）會讀取相對路徑 `examples/progress/page.html` 與資源目錄，所以要在 `util/gui/` 目錄下執行：
>
> ```bash
> lake build guiprogress
> cd gui && ../.lake/build/bin/guiprogress
> ```

### 核心概念：兩條通道

GUI 程式只有兩條溝通通道，理解它們就理解全部：

1. **JS → Lean**：頁面呼叫 `leanCall('命令', '參數')`（字串協定）或 `leanJson('命令', {...})`（JSON 協定），Lean 的 handler 收到 `(cmd, arg)`，回傳值成為 JS 的 Promise 結果。
2. **Lean → JS**：Lean 在 handler 裡呼叫 `eval "document.getElementById(...).textContent = ..."` 直接執行 JavaScript。

執行緒模型有一個鐵律：**Tauri 事件迴圈必須在主執行緒，handler 也在主執行緒執行**。耗時計算要用 `background` 丟到背景執行緒，算完再用 `onMain` 派送回主執行緒更新 UI（`eval` 只能在主執行緒呼叫）。`guiprogress` 就是這個模式的完整示範：背景數素數、每段進度用 `onMain (eval ...)` 更新進度條。

### 範例：最小計數器（字串協定）

這是 `util/gui/examples/Hello.lean` 的精簡版。頁面 HTML 是一個字串，`<script>` 裡先放入 `leanCallScript`（它定義 `leanCall` 函式），按鈕的 onclick 就能呼叫 Lean：

```lean
import GUI
open GUI

def page : String :=
"<!doctype html><html><head><meta charset=\"utf-8\"></head><body>
<p>計數：<span id=\"count\">0</span></p>
<button id=\"inc\">+1（Lean 計算）</button>
<script>
" ++ leanCallScript ++ "
document.getElementById('inc').onclick = async () => {
  document.getElementById('count').textContent = await leanCall('inc');
};
</script></body></html>"

def main : IO Unit := do
  let counter ← IO.mkRef (0 : Nat)
  run { title := "leanai-gui hello", html := page } fun cmd arg => do
    match cmd with
    | "inc" =>
      counter.modify (· + 1)
      return toString (← counter.get)
    | _ => return s!"unknown command: {cmd}"
```

逐段看：

- `run { title, html } handler` 開啟視窗並進入事件迴圈，**視窗關閉後才回傳**。它必須在 `main` 中直接呼叫。
- handler 型別是 `String → String → IO String`（命令、參數 → 回傳字串）。JS 端 `await leanCall('inc')` 拿到的就是 handler 回傳的字串。
- 狀態（計數器）放在 Lean 這邊的 `IO.Ref` 裡，頁面只是顯示。這是推薦的架構：**狀態與邏輯在 Lean，HTML 只負責呈現**。
- 要從 Lean 改頁面，用 `eval`；把 Lean 字串安全地塞進 JS 用 `jsString`（自動跳脫引號與換行）：

```lean
eval s!"document.getElementById('msg').textContent = {jsString ("你好，" ++ arg)}"
```

### JSON 協定與背景計算

參數比較複雜時用 `runJson`：JS 以 `leanJson(cmd, arg)` 呼叫（arg 是任意 JSON 值），handler 型別是 `String → Json → IO Json`，handler 拋出的例外會自動回傳 `{"error": …}`。`util/gui/examples/Progress.lean` 的核心長這樣：

```lean
import GUI
import Lean.Data.Json
open GUI Lean

def handle : JsonHandler := fun cmd arg => do
  match cmd with
  | "count" =>
    let limit := (arg.getObjValAs? Nat "limit").toOption.getD 200000
    background do
      let n ← countPrimes limit fun p =>
        onMain (eval s!"setProgress({p})")   -- 背景算、主執行緒更新進度
      onMain (eval s!"setResult({n})")
    return Json.mkObj [("started", toJson true)]
  | _ => return Json.mkObj [("error", toJson s!"unknown command: {cmd}")]
```

`Window` 還可以指定 `assets` 資源目錄，目錄內的檔案（CSS、圖片）會透過自訂的 `leanaigui://` scheme 提供給頁面引用。限制也要知道：只支援單一視窗、沒有原生選單/檔案對話框/系統通知；JS 能呼叫任何命令字串，handler 必須自行驗證輸入。

不需視窗就能驗證協定層：

```bash
lake build guiprotocoltest && ./.lake/build/bin/guiprotocoltest
# PASS command and argument split on tab
# ... 共 5 項，0 failed
```

## 2. image：純 Lean 影像處理

### 直覺：影像 = ByteArray + 形狀

`ImgLib.Image` 只有四個欄位：`width`、`height`、`channels`（1 = 灰階、3 = RGB）、`data : ByteArray`（row-major，每像素 `channels` 個位元組）。所有操作都是 `Image → Image` 的純函數，可以像管線一樣串起來：`img.toGray.gaussianBlur.sobel`。

支援格式：BMP（8 位調色盤與 24 位）、PNG（8 位、顏色類型 0/2/3/4/6、非交錯）、JPEG（基線與漸進式等，見 `util/image/README.md` 的詳細說明）、PPM/PGM（P5/P6）。讀寫依副檔名自動分派。

### 先用命令列：imgtool

不想寫程式時，`imgtool` 執行檔直接可用（不需任何後端）：

```bash
lake build imgtool
lake exe imgtool info photo.bmp                 # 寬 高 通道
lake exe imgtool gray photo.bmp gray.bmp        # 轉灰階
lake exe imgtool blur photo.bmp blur.ppm        # 高斯模糊
lake exe imgtool otsu gray.bmp bw.bmp           # Otsu 自動閾值二值化
lake exe imgtool crop photo.bmp part.bmp 10 10 200 150
lake exe imgtool hist photo.bmp                 # 各通道平均亮度 + Otsu 閾值
lake exe imgtool canny photo.bmp edges.bmp 30 80
lake exe imgtool pipe photo.bmp edges.bmp "gray" "blur" "canny 30 80"
lake exe imgtool convert photo.png photo.jpg 90 # JPEG 品質 1..100，可加 444/prog/12bit/cmyk/arith
```

`pipe` 把多個步驟串成一條管線，每個參數是一個步驟字串。其他指令還有 `invert`、`threshold`、`bright`、`contrast`、`boxblur`、`sharpen`、`sobel`、`laplacian`、`fliph`/`flipv`、`rot90`、`resize`、`median`、`bilateral`、`hue`、`saturate`、`labl`；完整清單執行 `lake exe imgtool`（無參數）就會印出用法。

### 再用函式庫：loadImage → 處理 → saveImage

```lean
import Image
open ImgLib

def main : IO Unit := do
  let img ← loadImage "photo.bmp"        -- 依副檔名解碼，失敗拋 IO 例外
  IO.println s!"{img.width}x{img.height}，{img.channels} 通道"
  saveImage "edges.bmp" (img.toGray.sobel)
  saveImage "smooth.png" (img.gaussianBlur)
```

也可以用函數直接生成影像（做測試圖、漸層很方便）：

```lean
def demo : ImgLib.Image :=
  ImgLib.Image.generate 4 3 3 fun x y c => UInt8.ofNat ((x * 60 + y * 30 + c * 10) % 256)

#eval (demo.width, demo.height, demo.channels, demo.toGray.channels)
-- (4, 3, 3, 1)
#eval demo.otsuThreshold   -- Otsu 自動閾值（0..255）
```

常用操作（都是 `Image` 的方法）：`toGray` / `toRGB`、`invert`、`threshold t`、`autoThreshold`（Otsu）、`brightness d`、`contrast pct`、`crop x y w h`、`resize w h`（最近鄰）、`flipH` / `flipV` / `rotateCW`、`boxBlur r`、`gaussianBlur`、`sharpen`、`sobel`、`laplacian`、`median r`（去椒鹽雜訊）、`bilateral r sigmaS sigmaR`（保邊平滑）、`canny lo hi`、`hueShift deg`、`saturate pct`、`labLightness`、`histogram`、`otsuThreshold`。

限制：PNG 只支援 8 位深度與非交錯（讀入時 Alpha 會被丟棄）；縮放是最近鄰插值；卷積邊界用複製填充。單通道影像存 BMP/PNG 時寫成 8 位灰階。

## 3. ffmpeg：探測、剪輯、畫格成張量

### 前置步驟

CLI 部分只需要 PATH 上有 ffmpeg（macOS `brew install ffmpeg`、Ubuntu `apt install ffmpeg`），或設環境變數 `LEANAI_FFMPEG` 指向 util/ffmpeg/ffprobe 所在目錄。逐畫格解碼/編碼/濾鏡走 libav FFI，需要 libav 開發函式庫（macOS 由 Homebrew 的 ffmpeg 提供；Ubuntu 需 `libavformat-dev` 等套件）並建置 C shim：

```bash
sh util/ffmpeg/build.sh        # 需要 cc、pkg-config、libav 套件
lake build ffmpegtest && ./.lake/build/bin/ffmpegtest
```

（`lakefile.lean` 把 shim 宣告成 Lake target，建置 `ffmpegtest`/`videomlp` 時也會自動執行 `util/ffmpeg/build.sh`；先手動跑一次可以提早發現缺套件。）`ffmpegtest` 的測試媒體是現場用 lavfi 生成的，不需要你準備影片檔。

### 核心概念：一切回傳 Except

所有操作回傳 `IO (Except String α)`：成功是 `.ok`，失敗是 `.error 訊息`（找不到工具時訊息含安裝指引）。所以每個呼叫都要 `match` 處理，不能假設成功。

### 範例一：探測與剪輯（CLI 部分）

```lean
import FFmpeg
open FFmpeg

def main : IO Unit := do
  match ← probe "cat.mp4" with
  | .error e => IO.println s!"探測失敗：{e}"
  | .ok m =>
    IO.println s!"時長 {m.durationSec} 秒，格式 {m.formatName}"
    match m.videoStream with
    | some v => IO.println s!"{v.width}x{v.height} {v.codecName} @{parseRatio v.rFrameRate} fps"
    | none => IO.println "沒有視訊串流"
  -- 剪輯（moviepy 風格）：參數都是 (輸入, 輸出, ...)
  let _ ← Movie.cut "cat.mp4" "clip.mp4" 10.0 5.0        -- 從 10 秒剪 5 秒（重編碼，精準）
  let _ ← Movie.cutCopy "cat.mp4" "clip2.mp4" 10.0 5.0   -- 串流複製（快，關鍵幀對齊）
  let _ ← Movie.extractAudio "cat.mp4" "audio.wav"
  let _ ← Movie.thumbnail "cat.mp4" "frame.png" 3.5       -- 第 3.5 秒的縮圖
  let _ ← Movie.gif "cat.mp4" "out.gif" 0.0 2.0 12        -- 起始、時長、fps
  let _ ← Movie.scaleVideo "cat.mp4" "small.mp4" 640 360
  let _ ← Movie.stripAudio "cat.mp4" "silent.mp4"
  pure ()
```

`MediaInfo` 有 `formatName`、`durationSec`、`bitRate`、`streams`，以及便利存取 `videoStream` / `audioStream`（第一個視訊/音訊串流）；`StreamInfo` 有 `codecName`、`width`、`height`、`rFrameRate`（如 `"30000/1001"`，用 `parseRatio` 轉成 Float）、`sampleRate`、`channels`。

### 範例二：逐畫格解碼 → 張量（libav 部分）

這是把影片接上神經網路的橋：解碼出畫格、縮放、轉成 `IR.Tensor`。

```lean
import FFmpeg
open FFmpeg

def demo : IO Unit := do
  -- 抽幀序列：路徑、起始秒、數量、fps、是否灰階、目標寬高
  match ← Frame.readFrames "cat.mp4" 0.0 30 15 true 32 32 with
  | .error e => IO.println s!"抽幀失敗：{e}"
  | .ok frames =>
    IO.println s!"抽得 {frames.size} 幀"
    match framesToTensor frames with        -- [T,H,W,C]，f32 0~1
    | .ok t => IO.println s!"張量形狀 {t.shape}"
    | .error e => IO.println e
```

逐幀手動控制則用 handle：`Frame.openVideo` 開檔、`Frame.seek h 秒` 跳轉、`Frame.next h .rgba 224 224` 讀下一幀（`.rgba` 或 `.gray8`；寬高給 0 表示原生解析度；回傳 `Option Frame`，`none` 是 EOF）、`Frame.close h` 關閉。`Frame` 有 `index`、`width`、`height`、`ptsMs`、`data : ByteArray`。單幀轉張量：`Frame.toTensorRGB`（[H,W,3]）、`Frame.toTensorGray`、`Frame.toFlatTensor`（[1,N]，餵 MLP 用）。

現成示範 `lake exe videomlp`：生成測試影片 → 抽 12 幀（32×32 灰階）→ IR.Tensor → irnn MLP 推論（隨機權重，重點是管線）。它同時需要 ffmpeg 與 ir 後端（見 [15 IR 後端](15-ir.md)）。

### 範例三：音訊、編碼、濾鏡、逐畫格處理

```lean
import FFmpeg
open FFmpeg

-- 音訊解碼成 f32 PCM（目標取樣率/聲道，0 = 原生）
-- readAudio "song.mp3" 44100 1 : IO (Except String AudioData)
-- AudioData 有 sampleRate、channels、duration、rms、mono（單聲道化）
-- stft monoAudio 1024 512 : Except String IR.Tensor   -- STFT 幅度譜 [T, 512]

-- RGBA 畫格序列 → mp4（libx264，yuv420p；每格 w*h*4 bytes，只含視訊無音軌）
-- Encode.framesToVideo "out.mp4" 640 360 30 frames
-- 畫格很多時逐格寫：Encode.openVideo / Encode.writeFrame / Encode.close

-- libavfilter 濾鏡圖（一次套多個；輸出不含音訊）
-- Filter.apply "in.mp4" "scale=640:360,fade=t=in:st=0:d=1" "out.mp4"

-- Movie v2：concat / fade / speed / overlayText / burnSubtitles
-- Movie.concat #[("a.mp4", 0, 5), ("b.mp4", 0, 5)] "out.mp4"
-- Movie.speed "in.mp4" "fast.mp4" 2.0

-- 逐畫格處理：每格 RGBA 交給你的 Lean 函式，回傳必須同尺寸（w*h*4 bytes）
def invertVideo : IO (Except String Unit) :=
  Movie.mapFrames "in.mp4" "out.mp4" fun fr => do
    pure (ByteArray.mk (fr.data.data.map fun b => 255 - b))   -- 反相
```

已知限制（誠實版）：編碼輸出不含音軌；`overlayText`/`burnSubtitles` 需要本機 ffmpeg 編入 `drawtext`/`subtitles` 濾鏡（freetype/libass），沒有時回傳明確錯誤，可先用 `Movie.hasFilter "subtitles"` 檢查；不做硬體加速，也不包裝所有濾鏡——超出範圍的需求用自訂濾鏡描述字串或 CLI 參數。

## 常用 API / 指令表

| 需求 | 寫法 |
|---|---|
| 開視窗（字串協定） | `GUI.run { title, html, assets := "" } handler` |
| 開視窗（JSON 協定） | `GUI.runJson window handler`，JS 用 `leanJson(cmd, arg)` |
| Lean 改頁面 | `GUI.eval js`（主執行緒）；字串跳脫 `GUI.jsString s` |
| 背景計算 / 回主執行緒 | `GUI.background act` / `GUI.onMain act` |
| 圖片讀寫 | `ImgLib.loadImage path` / `ImgLib.saveImage path img` |
| 圖片管線 | `img.toGray.gaussianBlur.sobel` 等方法串接 |
| 圖片命令列 | `lake exe imgtool <指令> <輸入> <輸出> [參數]`、`pipe` 串步驟 |
| 探測媒體 | `FFmpeg.probe path` → `MediaInfo` |
| 剪輯/轉檔 | `FFmpeg.Movie.cut / cutCopy / extractAudio / thumbnail / gif / scaleVideo` |
| 抽畫格 | `FFmpeg.Frame.readFrames` 或 `openVideo`/`next`/`seek`/`close` |
| 畫格轉張量 | `Frame.toTensorRGB` / `toFlatTensor` / `framesToTensor` |
| 音訊 | `FFmpeg.readAudio`、`AudioData.mono`、`FFmpeg.stft` |
| 編碼/濾鏡 | `FFmpeg.Encode.framesToVideo`、`FFmpeg.Filter.apply`、`Movie.mapFrames` |

## 練習

1. **GUI 雙向溝通**：把計數器範例加上「-1」與「歸零」按鈕，狀態仍放在 Lean 的 `IO.Ref`。提示：JS 端多兩個 `leanCall('dec')` / `leanCall('reset')`，handler 多兩個分支即可，HTML 不用保存數字。
2. **影像管線**：用 `imgtool pipe` 把一張照片做成「灰階 → 中值濾波去雜訊 → Canny 邊緣」，再用函式庫寫出等價程式並比較輸出。提示：管線步驟是 `"gray" "median 1" "canny 30 80"`；函式庫對應 `img.toGray |>.median 1 |>.canny 30 80`。
3. **影片縮圖牆**：寫程式對一支影片每 2 秒抽一張縮圖存成 `thumb_0.png`、`thumb_1.png`…。提示：先 `probe` 拿到 `durationSec` 決定張數，再迴圈呼叫 `Movie.thumbnail`，記得處理每個 `Except`。

## 下一步

- 上一章：[11 強化學習](11-world.md)
- 下一章：[13 程式助理](13-agent.md)——用 LLM + 工具在儲存庫裡完成任務
- 指令忘記時查 [附錄速查](appendix-cheatsheet.md)
