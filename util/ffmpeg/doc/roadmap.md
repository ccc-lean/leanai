# ffmpeg 套件藍圖（影音處理：FFmpeg / libav）

接續 [`roadmap6_ir.md`](../../doc/md/roadmap6_ir.md)（ir：Cranelift / MPS GPU 加速）。
本藍圖新增 `util/ffmpeg/` 子套件：讓 leanai 具備**影音處理**能力——探測媒體資訊、抽畫格、
抽音訊、濾鏡、剪輯轉檔、合成影片，並把畫格與音訊餵給 `ir/`、`nn/` 的張量世界。

> 定位類比：Python 生態的 `ffmpeg-python`（CLI 包裝）+ `PyAV`（libav FFI）+
> `moviepy`（高階剪輯 API），三合一。

## 現況與目標

leanai 目前沒有任何影音能力。`ai/world/` 能跑 RL 環境與瀏覽器動畫、`sci/rplot/` 能畫 SVG、
`irnn/` 能訓練模型——但都只吃張量與文字。實務上影音是 ML 的重要資料來源
（影片分類、動作辨識、語音、譜圖），缺少它等於少了整個資料形態。

目標：`import FFmpeg` 之後，純 Lean 程式碼即可：

```lean
-- 探測
let info ← FFmpeg.probe "cat.mp4"           -- 時長、解析度、編碼、幀率、音軌
-- 抽畫格 → 張量（餵給 ir / nn）
let frames : IO (Array Tensor) ← FFmpeg.readFrames "cat.mp4" 0 10 30  -- 30 幀，30fps
-- 抽音訊 → PCM
let pcm : Audio ← FFmpeg.readAudio "song.mp3" 44100 2        -- 重採樣後的 f32 PCM
-- 高階剪輯（moviepy 風格）
FFmpeg.Movie.cut "in.mp4" "out.mp4" 10 20
FFmpeg.Movie.gif "in.mp4" "out.gif" 0 3 10
FFmpeg.Movie.concat #[("a.mp4", 0, 5), ("b.mp4", 0, 5)] "out.mp4"
```

## 技術定位（誠實聲明）

| 技術 | 能做 | 不能做 | 在本套件的角色 |
|---|---|---|---|
| **ffmpeg / ffprobe CLI** | 幾乎所有轉檔、濾鏡、封裝功能；JSON 輸出（`ffprobe -print_format json`） | 逐畫格 in-memory 管線（要經檔案/stdin） | 第一階段的立即可用功能；也是 FFI 路徑的參考實作與測試基準 |
| **libav C API**（avformat/avcodec/swscale/swresample/avfilter） | in-memory demux/decode/encode/filter、逐畫格讀寫 | 需要連結（版本 ABI 綁定） | 第二階段起的主戰場：`Frame` → Tensor、音訊 PCM、濾鏡圖 |
| **VideoToolbox / NVENC**（ffmpeg 內建 hwaccel） | 硬體解碼/編碼（M3 上 h264_videotoolbox、hevc_videotoolbox 已可用） | 需按平台選擇 | 加速階段：與 ai/world/ 的 Metal 加速同一精神 |

ffmpeg 本身**不需要打包**：使用者裝好 ffmpeg（macOS `brew install ffmpeg`、
Ubuntu `apt install ffmpeg`），套件在執行期偵測 CLI 路徑與 libav 函式庫。
函式庫以 **動態連結** 使用（ffmpeg 是 LGPL/GPL 授權，leanai 只呼叫、不散布其程式碼）。

## 規劃原則

- **先 CLI 後 FFI**：CLI 包裝零連結風險、功能覆蓋率最高，第一階段就可用；
  FFI（libav）之後上，處理逐畫格 in-memory 與張量互通
- **連結策略照本 repo 已驗證的模式**：
  - Lean 內建 lld 無法解析 macOS framework 的 .tbd —— 但 Homebrew 的 libav 是
    一般 dylib（`-L/opt/homebrew/lib -lavformat …` 即可，經 pkg-config 取得參數），
    比 Metal/MPS 單純；若 lld 對 dylib 仍有問題，退回 util/ir/metal 與 util/gui/ 已驗證的
    `-Wl,-undefined,dynamic_lookup` + 執行期 `dlopen` 模式
  - Linux 用 pkg-config（與 util/db/ 的 sqlx 連結同一精神）
  - FFI 符號一律 `leanai_ffmpeg_*` 前綴；C shim 放 `util/ffmpeg/c/`
- **Lean 4.36 已知地雷必守**：FFI `opaque` 不可有預設引數；大資料跨 FFI 用
  `ByteArray`/`FloatArray`；`Array.head!`、`Float.max`、`String.dropRight` 不存在
- **記憶體安全**：AVFrame/AVPacket 等 libav 物件生命週期全部關在 C shim 內，
  Lean 端只看到 ByteArray / FloatArray / 純值；絕不把 libav 指標曝露到 Lean
- **可測試**：不提交任何影音檔；測試媒體一律用 `ffmpeg -f lavfi -i testsrc`
  現場生成（CI 亦然），或用 sine 波產生音訊
- **與既有套件接軌**：畫格直接轉成 `IR.Tensor`（連續 f32），可進 `irnn/` 訓練與
  MPS GPU；音訊譜圖可接 `sci/rstat/`、`sci/rplot/`

## 套件結構（最終形態）

```
util/ffmpeg/
  FFmpeg.lean              # 根模組（re-export）
  FFmpeg/Probe.lean        # 媒體資訊：時長、串流、編碼、幀率、解析度
  FFmpeg/Cli.lean          # util/ffmpeg/ffprobe CLI 包裝（subprocess + JSON 解析）
  FFmpeg/Frame.lean        # 畫格：解碼 → IR.Tensor（RGB/Gray），swscale 縮放
  FFmpeg/Audio.lean        # 音訊：解碼 → f32 PCM，swresample 重採樣、波形/譜圖
  FFmpeg/Filter.lean       # libavfilter 濾鏡圖（文字描述 → 套用）
  FFmpeg/Encode.lean       # 編碼/封裝：張量/PCM → 影片/音訊檔
  FFmpeg/Movie.lean        # 高階剪輯 API（moviepy 風格）：cut/concat/gif/fade/speed/text
  FFmpeg/Meta.lean         # 資料結構（StreamInfo、MediaInfo、AudioData）與公用工具
  c/leanai_ffmpeg_shim.c   # C shim：demux/decode/encode/filter 全在 C 端
  native/                  # （若需要 Rust 層才加；優先純 C shim，零 Rust 依賴）
  build.sh                 # pkg-config 取得 libav 連結參數 + 編譯 shim
  tests/                   # Check.lean + 產生測試媒體的腳本
  doc/roadmap.md           # 本文件
```

## 里程碑

| 階段 | 內容 | 狀態 |
|---|---|---|
| ✅ 第零階段 | 環境調查：本機 ffmpeg 8.1.1（Homebrew），libav 62.x 經 pkg-config 可用；libx264 與 VideoToolbox（h264/hevc/prores）編碼器都在 | 完成 |
| ✅ 第一階段 | **CLI 包裝**：`FFmpeg.Cli`（找 util/ffmpeg/ffprobe、執行、錯誤處理）、`FFmpeg.Probe`（ffprobe JSON → MediaInfo）、Movie v1（cut/gif/extract-audio/scale/thumbnail） | 完成 |
| ✅ 第二階段 | **FFI 基礎**：C shim（avformat 開檔 → avcodec 逐畫格解碼 → RGBA/Gray bytes）、`Frame.lean`、`readFrames`；測試：lavfi testsrc 生成 5 秒 30fps 影片，比對幀數與畫素雜湊 | 完成 |
| ✅ 第三階段 | **張量互通**：`Frame → IR.Tensor`（[H,W,3] f32 正規化）、縮放（swscale）、畫格批次 → `irnn/` 推論管線範例（影片 → 幀 → 模型） | 完成 |
| ✅ 第四階段 | **音訊**：decode → f32 PCM（`Audio`：sampleRate、channels、samples）、swresample 重採樣、RMS/波形、STFT 譜圖（純 Lean radix-2 FFT，可畫成 rplot 熱圖）、`readAudio` | 完成 |
| ✅ 第五階段 | **編碼與濾鏡**：RGBA 畫格 → mp4（libx264，`Encode.framesToVideo`）、libavfilter 單次濾鏡圖（`Filter.apply`）、Movie v2：concat／fade／speed（setpts + atempo 鏈）／overlayText | 完成 |
| ⛔ 第六階段 | **硬體加速**：hwaccel 解碼／編碼、bench（軟解 vs 硬解 1080p） | 不做（已決定） |
| ✅ 第七階段 | **高階 API 與生態**：`Movie.mapFrames`（pull/push 逐畫格處理，取代回呼）、`Movie.burnSubtitles`（libass，本機未編入時明確報錯）、`hasFilter`；雙語 README 與根 README 表格補齊；Reservoir 對齊（見下） | 完成（drawtext／subtitles 本機未驗證） |

## 各階段細節

### 第一階段：CLI 包裝（純 Lean，零 FFI）

| 項目 | 說明 |
|---|---|
| `FFmpeg.Cli` | 偵測 util/ffmpeg/ffprobe 路徑（環境變數 `LEANAI_FFMPEG` → PATH）；`run args` 用 `IO.Process.spawn` 執行並收集 stderr；非零結束碼轉為 `Except String` |
| `FFmpeg.Probe` | `ffprobe -v quiet -print_format json -show_format -show_streams` → 解析 Json → `MediaInfo`（format：duration/bitRate/formatName；streams：codecType/codecName/width/height/rFrameRate/sampleRate/channels） |
| `FFmpeg.Movie` v1 | 依賴 CLI 的剪輯操作：`cut`（`-ss -to -c copy`）、`extractAudio`（→ wav/m4a）、`scale`、`thumbnail`（單幀 → png）、`gif`（palettegen/paletteuse 兩段式）、`stripAudio` |
| 測試 | 先用 lavfi 生成測試媒體（testsrc 影片 3 秒、sine 音訊 2 秒），probe 值比對、cut 後時長比對、thumbnail 產出存在且非空 |

### 第二階段：FFI 基礎（libav 解碼）

| 項目 | 說明 |
|---|---|
| C shim | `leanai_ffmpeg_open(path) → handle`、`leanai_ffmpeg_next_frame(handle) → ByteArray?`（回傳 RGBA 或 Gray8 原始畫素＋幀號/時間戳）、`leanai_ffmpeg_close`；內部處理 avformat_open_input、avformat_find_stream_info、avcodec_send/receive_packet/decode、sws_getContext 轉 RGBA |
| 連結 | macOS：`pkg-config --libs libavformat libavcodec libswscale libavutil` → `-L/opt/homebrew/lib …`；lld 若不吃 dylib 則退回 dynamic_lookup + dlopen；Linux：pkg-config |
| `FFmpeg.Frame` | `readFrames path start count fps`：跳到 start 秒（av_seek_frame）、依 fps 抽樣、回傳 `Array Frame`（Frame = { index, ptsSec, width, height, data : ByteArray }） |
| 測試 | testsrc 5 秒 30fps → 應得 150 幀；第 k 幀畫素雜湊與 ffmpeg CLI 抽出的單幀一致（容許壓縮差異用雜湊距離） |

### 第三階段：張量互通

| 項目 | 說明 |
|---|---|
| `Frame.toTensor` | RGBA/Gray → `IR.Tensor`（shape [H,W,3] 或 [H,W]，f32 0~1），直接用 ir 的 `ofF32leBytes` 管線 |
| 縮放 | shim 內 swscale 指定目標尺寸（如 224×224 餵 CNN），避免 Lean 端做大圖重採樣 |
| 範例 | `examples/VideoMlp.lean`：lavfi 生成影片 → 抽幀 → 縮放 → `irnn` MLP 推論 → 輸出每幀分數 |
| （選）幀序列 → 4D 張量 [T,H,W,C]，可餵 ir 圖做批次運算 |

### 第四階段：音訊

| 項目 | 說明 |
|---|---|
| C shim 解碼 | avcodec → s16/f32 planar → 交錯 f32；swr_convert 重採樣到目標 sampleRate/channels |
| `FFmpeg.Audio` | `Audio = { sampleRate, channels, data : FloatArray }`；`readAudio path targetRate channels`；`duration`；`rms`；`normalize` |
| 譜圖 | 純 Lean STFT（窗函數 Hann、FFT 可用 tensor 套件的 FFT 或自寫 radix-2）→ 幅度譜 → `IR.Tensor` → rplot 熱圖 |
| 測試 | sine 440Hz 2 秒 → 重採樣後 peak 頻率應為 440（±1Hz，用譜圖峰值檢驗） |

### 第五階段：編碼與濾鏡

| 項目 | 說明 |
|---|---|
| C shim 編碼 | `leanai_ffmpeg_encode(outPath, w, h, fps, pixFmt, frameProvider 回呼)`：avcodec_find_encoder（libx264 或 h264_videotoolbox）、avfilter 或 swscale 轉 yuv420p、avformat_write_header/write_frame/write_trailer |
| 濾鏡 | `Filter.apply path filterDesc outPath`：avfilter_graph_parse_ptr 一次套多個濾鏡（scale/crop/fade/drawtext/rotate…） |
| `Movie` v2 | `concat`（含重編碼對齊）、`fade`、`speed`（setpts/atempo）、`overlayText`、`framesToVideo`（Lean 產生的張量序列 → 影片） |
| 測試 | 張量 → encode → decode → 逐幀畫素比對（容差）；fade 後首尾幀亮度比對 |

### 第六階段：硬體加速（不做）

> 決定不做。依第六階段前的實測（M3、ffmpeg 8.1.1、20 秒 1080p 合成片）：VideoToolbox 解碼比軟解慢（0.51 秒 → 1.69 秒），硬編 `h264_videotoolbox` 約快 1.8 倍但畫質與位元率效率不同，兩者都不列入本套件範圍。以下保留原規劃作為紀錄。


| 項目 | 說明 |
|---|---|
| hwaccel 解碼 | shim 加 `av_hwdevice_ctx_alloc`（av_hwdevice_type_cuda / videotoolbox）；`readFrames` 加 `hw : Bool` 參數 |
| hwaccel 編碼 | encoder 名稱參數化：macOS `h264_videotoolbox`、Linux `h264_nvenc`/`libx264` |
| bench | 1080p 30fps 60 秒：軟解 vs 硬解、libx264 vs videotoolbox，記錄在 doc/bench.md |

### 第七階段：高階 API 與生態

| 項目 | 說明 |
|---|---|
| 逐畫格處理 | `Movie.mapFrames inPath outPath f`：`Frame.next` → `f` → `Encode.writeFrame` 的純 Lean pull/push 迴圈；不採用 C 端呼叫 Lean closure 的回呼設計 |
| 字幕燒錄 | `Movie.burnSubtitles`：`subtitles` 濾鏡（libass）；本機未編入時回傳明確錯誤 |
| 文件 | 雙語 README 補齊各階段 API；根 README 套件表補上 `util/ffmpeg/` 與 `util/image/` |
| Reservoir | 公開索引要求 repo 根目錄有 `lake-manifest.json` 與 LICENSE（已具備）；lakefile 版本與發布標籤對齊 |


## 測試策略

- **不提交任何影音檔**：`tests/gen.sh` 用 lavfi 現場生成（`testsrc2`、`sine`、`mandelbrot`），
  CI 一樣
- 單元測試（不需媒體檔）：JSON 解析、幀率字串 `30000/1001` → Float、時間基轉換
- 整合測試：probe/cut/gif/thumbnail/readFrames/readAudio 對 lavfi 生成媒體的性質斷言
  （幀數、時長、解析度、峰值頻率）
- 執行檔 `ffmpegtest`（與 irtest/irnntest 同模式，連結 shim）；範例 `ffmpegdemo`

## 風險與對策

| 風險 | 對策 |
|---|---|
| libav 版本 ABI 差異（ffmpeg 6/7/8 的 API 變動，如 ch_layout 取代 channel_layout） | shim 只用歷史穩定 API 並以 `#if LIBAVCODEC_VERSION_INT` 條件編譯；CI 鎖 ffmpeg 7.x + 本機 8.x 雙版本測試 |
| Lean 內建 lld 連不上 Homebrew dylib | 一般 dylib 通常可連；不行就 dynamic_lookup + dlopen（util/ir/metal、util/gui/ 已驗證模式） |
| 大畫格跨 FFI 的拷貝成本 | 1080p RGBA ≈ 8MB/幀；以 ByteArray 一次搬移（memcpy 級），必要時提供 Gray8 路徑（1MB/幀） |
| libav 物件洩漏 | 全部 C 端 RAII：open/close 成對、error path 全 free、shim 提供單一 handle 介面 |
| ffmpeg 未安裝 | CLI 與 FFI 路徑都先偵測並給出安裝指引的錯誤訊息；leanai 其餘功能不受影響 |
| 授權 | ffmpeg 為 LGPL/GPL；leanai 動態呼叫（CLI 子程序或系統 dylib），不散布、不靜態連結 ffmpeg 程式碼 |

## 下一步

1. 音軌混入（encode 時帶入來源音訊）：列為待定，視需求決定是否排入後續階段
2. 在裝有 libass／freetype 的 ffmpeg 上驗證 `burnSubtitles` 與 `overlayText`
