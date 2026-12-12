import Lake
open Lake DSL

/-- leanai 單一套件：多個 lean_lib（資料夾即模組根，以 srcDir 指向各子目錄），
    下游只需 `require leanai`，不會有套件名衝突。 -/
package leanai where
  version := v!"1.9.0"

/-- db 的 Rust 後端連結參數。需先 `sh db/build.sh`（cargo）；只有執行檔需要連結。 -/
def dbLinkArgs : Array String :=
  let base := #["-Ldb/rs/target/release", "-lleanai_db"]
  if System.Platform.isOSX then base else base ++ #["-lpthread", "-ldl", "-lm"]

/-- TLS 後端（web/tls，rustls）的連結參數。需先 `sh web/tls/build.sh`；
    只有執行檔需要連結，函式庫本身是純 Lean。 -/
def tlsLinkArgs : Array String :=
  let base := #["-Lweb/tls/build", "-Lweb/tls/target/release",
    "-lleanweb_tls_shim", "-lleantls"]
  -- Linux（glibc）需要明確連結 pthread、dl、m；macOS 的 libSystem 已包含這些符號。
  if System.Platform.isOSX then base else base ++ #["-lpthread", "-ldl", "-lm"]

@[default_target]
lean_lib Leanai

lean_lib Lib where srcDir := "lib"
lean_lib Tensor where srcDir := "tensor"
lean_lib NN where srcDir := "ai/nn"
lean_lib RStat where srcDir := "rstat"
lean_lib RPlot where srcDir := "rplot"
lean_lib ML where srcDir := "ai/ml"
lean_lib World where srcDir := "world"
lean_lib Web where srcDir := "web"
lean_lib Agent where srcDir := "ai/agent"
lean_lib Crypto where srcDir := "crypto"
lean_lib IR where srcDir := "ir"
lean_lib IRNN where srcDir := "ai/irnn"
lean_lib DB where srcDir := "db"
lean_lib GUI where srcDir := "gui"
lean_lib FFmpeg where srcDir := "ffmpeg"
lean_lib Image where srcDir := "image"
lean_lib Expert where srcDir := "ai/expert"
lean_lib PExpert where srcDir := "ai/pexpert"
lean_lib Sym where srcDir := "sym"
lean_lib Ct where srcDir := "ct"
lean_lib Mc where srcDir := "ai/mc"
lean_lib Tex where srcDir := "tex"
lean_lib Data where srcDir := "data"
lean_lib PPO where srcDir := "ai/ppo"
lean_lib Graph where srcDir := "graph"
lean_lib Cli where srcDir := "cli"
lean_lib Office where srcDir := "office"
lean_lib Anim where srcDir := "anim"
lean_lib Notebook where srcDir := "notebook"
lean_lib LLM where srcDir := "ai/llm"
-- 符號計算相關（皆位於 sym/，模組根為各 lib 名同名檔案）
lean_lib DE where srcDir := "sym"
lean_lib GR where srcDir := "sym"
lean_lib NM where srcDir := "sym"
lean_lib QM where srcDir := "sym"

lean_exe clidemo where
  root := `examples.CliDemo
  srcDir := "cli"

lean_exe llm where
  root := `Main
  srcDir := "ai/llm"

lean_exe notebookdemo where
  root := `examples.MlDemo
  srcDir := "notebook"
  moreLinkArgs := tlsLinkArgs

lean_exe gpt where
  root := `GptMain
  srcDir := "ai/nn"

lean_exe mnist where
  root := `MnistMain
  srcDir := "ai/nn"

lean_exe frozenlake where
  root := `FrozenLakeMain
  srcDir := "world"
  moreLinkArgs := tlsLinkArgs

lean_exe cartpole where
  root := `CartPoleMain
  srcDir := "world"
  moreLinkArgs := tlsLinkArgs

lean_exe world where
  root := `WorldMain
  srcDir := "world"

lean_exe gymenv where
  root := `GymMain
  srcDir := "world"

lean_exe agent where
  root := `AgentMain
  srcDir := "ai/agent"
  moreLinkArgs := tlsLinkArgs

lean_exe dbtest where
  root := `DbTestMain
  srcDir := "db"
  moreLinkArgs := dbLinkArgs

lean_exe dbdemo where
  root := `DbMain
  srcDir := "db"
  moreLinkArgs := dbLinkArgs

/-- ir 的 Rust 後端連結參數。需先 `sh ir/build.sh`（cargo）。 -/
def irLinkArgs : Array String :=
  let base := #["-Lir/rs/target/release", "-lleanai_ir"]
  if System.Platform.isOSX then base else base ++ #["-lpthread", "-ldl", "-lm"]

/-- ffmpeg C shim 的目的檔。以原始碼為相依：改動 `c/leanai_ffmpeg_shim.c` 後會重新執行
    `sh ffmpeg/build.sh`，並讓連結它的執行檔自動重新連結（否則 lake 不會察覺 .o 已更新）。 -/
target ffmpegShimO pkg : System.FilePath := do
  let src ← inputTextFile (pkg.dir / "ffmpeg" / "c" / "leanai_ffmpeg_shim.c")
  let obj := pkg.dir / "ffmpeg" / "build" / "leanai_ffmpeg_shim.o"
  buildFileAfterDep obj src fun _ => do
    let out ← IO.Process.output { cmd := "sh", args := #["ffmpeg/build.sh"], cwd := some pkg.dir }
    unless out.exitCode == 0 do
      error s!"ffmpeg/build.sh 失敗：\n{out.stderr}"

/-- ffmpeg 的 libav 系統連結參數（Homebrew dylib / 系統 libav）；shim 目的檔由 `ffmpegShimO` 提供。 -/
def ffmpegLinkArgs : Array String :=
  if System.Platform.isOSX then
    #["-L/opt/homebrew/lib", "-L/usr/local/lib",
      "-lavformat", "-lavcodec", "-lswscale", "-lswresample", "-lavfilter", "-lavutil"]
  else
    -- Ubuntu 的多架構函式庫目錄不在 Lean 內建 lld 的預設搜尋路徑中
    #["-B/usr/lib/x86_64-linux-gnu/", "-L/usr/lib/x86_64-linux-gnu", "-L/usr/lib/aarch64-linux-gnu",
      "-lavformat", "-lavcodec", "-lswscale", "-lswresample", "-lavfilter", "-lavutil"]

/-- GUI 的原生連結參數：Rust（Tauri）靜態函式庫與 C 薄包裝。需先執行 `sh gui/native/build.sh`。 -/
def guiNativeLinkArgs : Array String :=
  let d := "gui/native"
  -- shim 以目的檔直接連結（而非封存檔），才能讓其中覆寫的 lean_run_main 生效
  let base := #[d ++ "/build/leanai_gui_shim.o", "-L" ++ d ++ "/target/release", "-lleanai_gui_native"]
  if System.Platform.isOSX then
    -- macOS：系統框架與 macOS SDK（syslibroot；Lean 內建連結器會把 --sysroot 指向 toolchain，
    -- 找不到系統框架，需另行補上 SDK 搜尋路徑）。Carbon 提供 tao 用到的鍵盤 API。
    -- 連結修補過的 libleanrt.a（lean_run_main 降為 local，見 gui/native/c/patch_leanrt.py），
    -- 讓 shim 的覆寫生效；此 -L 必須排在 Lean 自身的函式庫搜尋路徑之前。
    let sdk := "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"
    let sdkXcode :=
      "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    base ++ #["-L" ++ d ++ "/build/leanrt-patched",
      "-Wl,-syslibroot," ++ sdk, "-Wl,-syslibroot," ++ sdkXcode,
      "-framework", "WebKit", "-framework", "AppKit", "-framework", "Foundation",
      "-framework", "CoreFoundation", "-framework", "Security", "-framework", "Carbon",
      "-liconv", "-lobjc"]
  else
    -- Linux：WebKitGTK 與 GTK（與 pkg-config --libs gtk+-3.0 webkit2gtk-4.1 相同）
    -- Ubuntu 的多架構函式庫目錄不在 Lean 內建 lld 的預設搜尋路徑中
    -- 改用系統的 crt 啟動檔（Lean 內建的 Scrt1.o 對應舊版 glibc，與系統 glibc 不相容）
    base ++ #["-B/usr/lib/x86_64-linux-gnu/", "-L/usr/lib/x86_64-linux-gnu", "-L/usr/lib/aarch64-linux-gnu", "-L/usr/lib",
      "-lwebkit2gtk-4.1", "-lgtk-3", "-lgdk-3", "-lz", "-lpangocairo-1.0", "-lpango-1.0",
      "-lharfbuzz", "-latk-1.0", "-lcairo-gobject", "-lcairo", "-lgdk_pixbuf-2.0", "-lsoup-3.0",
      "-Wl,--export-dynamic", "-lgmodule-2.0", "-pthread", "-lglib-2.0", "-lgio-2.0",
      "-ljavascriptcoregtk-4.1", "-lgobject-2.0", "-ldl", "-lm",
      -- 讓覆寫的 lean_run_main（shim 目的檔，排在前面）取代 Lean 執行環境中的同名定義
      "-Wl,--allow-multiple-definition"]

/-- ir 加速後端的執行檔連結參數。
    macOS：Cranelift CPU JIT（ir/rs）+ Metal MPS GPU（ir/metal），與以往相同。
    非 macOS（如 Linux）：改連 ir/cpu 的純 C CPU 後端（提供相同 FFI 符號，
    需先 `sh ir/cpu/build.sh`；或直接 `sh ir/build.sh` 會依平台分流）。 -/
def irExeLinkArgs : Array String :=
  if System.Platform.isOSX then
    irLinkArgs ++ #["-Lir/metal/build", "-lleanai_ir_mps", "-Wl,-undefined,dynamic_lookup"]
  else
    #["-Lir/cpu/build", "-lleanai_ir_cpu", "-lpthread", "-ldl", "-lm"]

lean_exe videomlp where
  root := `examples.VideoMlp
  srcDir := "ffmpeg"
  moreLinkObjs := #[ffmpegShimO]
  moreLinkArgs := ffmpegLinkArgs ++ irExeLinkArgs

lean_exe ffmpegtest where
  root := `FfmpegTestMain
  srcDir := "ffmpeg"
  moreLinkObjs := #[ffmpegShimO]
  moreLinkArgs := ffmpegLinkArgs

lean_exe guihello where
  root := `examples.Hello
  srcDir := "gui"
  moreLinkArgs := guiNativeLinkArgs

lean_exe guiprogress where
  root := `examples.Progress
  srcDir := "gui"
  moreLinkArgs := guiNativeLinkArgs

lean_exe guiprotocoltest where
  root := `tests.ProtocolTest
  srcDir := "gui"

lean_exe irnndemo where
  root := `IrnnDemo
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnnconnect4 where
  root := `Connect4AzMain
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe world_ppo where
  root := `WorldPPOMain
  srcDir := "ai/ppo"
  moreLinkArgs := irExeLinkArgs

lean_exe irnnmnist where
  root := `IrnnMnistMain
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnngpt where
  root := `IrnnGptMain
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnntest where
  root := `IrnnTestMain
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irtest where
  root := `IrTestMain
  srcDir := "ir"
  moreLinkArgs := irExeLinkArgs


lean_exe imgtool where
  root := `ImageMain
  srcDir := "image"

lean_exe gomoku where
  root := `Gomoku
  srcDir := "ai/game/gomoku"
