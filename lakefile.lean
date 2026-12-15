import Lake
import Lean
open Lake DSL

/-- leanai 單一套件：多個 lean_lib（資料夾即模組根，以 srcDir 指向各子目錄），
    下游只需 `require leanai`，不會有套件名衝突。 -/
package leanai where
  version := v!"1.9.0"

/-- db 的 Rust 後端連結參數。需先 `sh util/db/build.sh`（cargo）；只有執行檔需要連結。 -/
def dbLinkArgs : Array String :=
  let base := #["-Lutil/db/rs/target/release", "-lleanai_db"]
  if System.Platform.isOSX then base else base ++ #["-lpthread", "-ldl", "-lm"]

/-- TLS 後端（web/framework/tls，rustls）的連結參數。只有執行檔需要連結，函式庫本身是純 Lean。
    Lake 在求值 config 時（interpreter 會走 implemented_by 的 unsafe 實作）檢查後端是否已建置；
    還沒有就自動跑一次 `sh web/framework/tls/build.sh`（cargo 建 Rust 靜態庫、cc 包 C wrapper），
    沒有 Rust（cargo）或建置失敗時說明怎麼裝。連結時的工作目錄是套件根目錄，所以回傳相對路徑。 -/
private def tlsCheckIO : IO (Array String) := do
  let realArgs : Array String := #["-Lweb/framework/tls/build", "-Lweb/framework/tls/target/release",
    "-lleanweb_tls_shim", "-lleantls"]
  let a ← System.FilePath.pathExists "web/framework/tls/build/libleanweb_tls_shim.a"
  let b ← System.FilePath.pathExists "web/framework/tls/target/release/libleantls.a"
  if a && b then
    return realArgs
  -- 還沒建置：自動建一次（在套件目錄下執行，下游 require 本套件時路徑也正確）
  let out ← IO.Process.output { cmd := "sh", args := #["web/framework/tls/build.sh"], cwd := __dir__ }
  if out.exitCode != 0 then
    throw <| IO.userError <|
      s!"TLS 後端自動建置失敗（在 {__dir__}）：{out.stderr}\n" ++
      "需要 Rust（cargo）：先裝 Rust（https://rustup.rs），或在 leanai 根目錄執行 sh web/framework/tls/build.sh 後重試"
  return realArgs

private unsafe def unsafeTlsLinkArgs : Array String :=
  match unsafeIO tlsCheckIO with
  | .ok args => args
  | .error e => panic! (toString e)

@[implemented_by unsafeTlsLinkArgs]
def tlsBaseArgs : Array String :=
  -- 求值器忽略 implemented_by 時（直接用這個 fallback）參數也正確，只是少了自動建置
  #["-Lweb/framework/tls/build", "-Lweb/framework/tls/target/release",
    "-lleanweb_tls_shim", "-lleantls"]

def tlsLinkArgs : Array String :=
  let base := tlsBaseArgs
  -- Linux（glibc）需要明確連結 pthread、dl、m；macOS 的 libSystem 已包含這些符號。
  if System.Platform.isOSX then base else base ++ #["-lpthread", "-ldl", "-lm"]

@[default_target]
lean_lib Leanai

lean_lib Lib where srcDir := "util/lib"
lean_lib Tensor where srcDir := "sci/tensor"
lean_lib NN where srcDir := "ai/nn"
lean_lib RStat where srcDir := "sci/rstat"
lean_lib RPlot where srcDir := "sci/rplot"
lean_lib ML where srcDir := "ai/ml"
lean_lib World where srcDir := "ai/world"
lean_lib Web where srcDir := "web/framework"
lean_lib Game where srcDir := "web/gaming"

lean_exe snakedemo where
  root := `Snake
  srcDir := "web/gaming/examples"
  moreLinkArgs := tlsLinkArgs

lean_exe phaserdemo where
  root := `PhaserDemo
  srcDir := "web/gaming/examples"
  moreLinkArgs := tlsLinkArgs

lean_exe threedemo where
  root := `ThreeDemo
  srcDir := "web/gaming/examples"
  moreLinkArgs := tlsLinkArgs

lean_exe snakeonline where
  root := `SnakeOnline
  srcDir := "web/gaming/examples"
  moreLinkArgs := tlsLinkArgs

lean_exe rubixdemo where
  root := `RubixDemo
  srcDir := "web/gaming/examples"
  moreLinkArgs := tlsLinkArgs

lean_exe tetrisdemo where
  root := `TetrisDemo
  srcDir := "web/gaming/examples"
  moreLinkArgs := tlsLinkArgs

lean_exe gomokudemo where
  root := `GomokuOnline
  srcDir := "web/gaming/examples"
  moreLinkArgs := tlsLinkArgs

lean_exe pongdemo where
  root := `PongOnline
  srcDir := "web/gaming/examples"
  moreLinkArgs := tlsLinkArgs
lean_lib Agent where srcDir := "ai/agent"
lean_lib Crypto where srcDir := "util/crypto"
lean_lib IR where srcDir := "util/ir"
lean_lib IRNN where srcDir := "ai/irnn"
lean_lib DB where srcDir := "util/db"
lean_lib GUI where srcDir := "util/gui"
lean_lib FFmpeg where srcDir := "util/ffmpeg"
lean_lib Image where srcDir := "util/image"
lean_lib Expert where srcDir := "ai/expert"
lean_lib PExpert where srcDir := "ai/pexpert"
lean_lib Sym where srcDir := "sci/sym"
lean_lib Ct where srcDir := "sci/ct"
lean_lib Mc where srcDir := "ai/mc"
lean_lib Tex where srcDir := "util/tex"
lean_lib Data where srcDir := "util/data"
lean_lib PPO where srcDir := "ai/ppo"
lean_lib Graph where srcDir := "sci/graph"
lean_lib Cli where srcDir := "util/cli"
lean_lib Office where srcDir := "util/office"
lean_lib Anim where srcDir := "sci/anim"
/-- 最佳化演算法（sci/opt）：爬山法、模擬退火、梯度下降／Adam、遺傳演算法、線性規劃單形法。 -/
lean_lib Opt where srcDir := "sci/opt"
lean_lib Notebook where srcDir := "web/notebook"
lean_lib LLM where srcDir := "ai/llm"
lean_lib Prover where srcDir := "ai/prover"
-- 符號計算相關（皆位於 sci/sym/，模組根為各 lib 名同名檔案）
lean_lib DE where srcDir := "sci/sym"
lean_lib GR where srcDir := "sci/sym"
lean_lib NM where srcDir := "sci/sym"
lean_lib QM where srcDir := "sci/sym"

lean_exe clidemo where
  root := `examples.CliDemo
  srcDir := "util/cli"

lean_exe leanrepl where
  root := `examples.LeanRepl
  srcDir := "util/cli"
  supportInterpreter := true

lean_exe notebookdemo where
  root := `examples.MlDemo
  srcDir := "web/notebook"
  moreLinkArgs := tlsLinkArgs

lean_exe colabapp where
  root := `examples.ColabApp
  srcDir := "web/notebook"
  moreLinkArgs := tlsLinkArgs

lean_exe frameworkdemo where
  root := `examples.FrameworkDemo
  srcDir := "web/framework"
  moreLinkArgs := tlsLinkArgs

lean_exe colabkernel where
  root := `examples.ColabKernel
  srcDir := "web/notebook"
  supportInterpreter := true

lean_exe gpt where
  root := `examples.GptMain
  srcDir := "ai/nn"

lean_exe mnist where
  root := `examples.MnistMain
  srcDir := "ai/nn"

lean_exe frozenlake where
  root := `examples.FrozenLakeMain
  srcDir := "ai/world"
  moreLinkArgs := tlsLinkArgs

lean_exe cartpole where
  root := `examples.CartPoleMain
  srcDir := "ai/world"
  moreLinkArgs := tlsLinkArgs

lean_exe world where
  root := `examples.WorldMain
  srcDir := "ai/world"

lean_exe gymenv where
  root := `examples.GymMain
  srcDir := "ai/world"

lean_exe agent where
  root := `examples.AgentMain
  srcDir := "ai/agent"
  moreLinkArgs := tlsLinkArgs

lean_exe dbtest where
  root := `examples.DbTestMain
  srcDir := "util/db"
  moreLinkArgs := dbLinkArgs

lean_exe dbdemo where
  root := `examples.DbMain
  srcDir := "util/db"
  moreLinkArgs := dbLinkArgs

/-- ir 的 Rust 後端連結參數。需先 `sh util/ir/build.sh`（cargo）。 -/
def irLinkArgs : Array String :=
  let base := #["-Lutil/ir/rs/target/release", "-lleanai_ir"]
  if System.Platform.isOSX then base else base ++ #["-lpthread", "-ldl", "-lm"]

/-- ffmpeg C shim 的目的檔。以原始碼為相依：改動 `c/leanai_ffmpeg_shim.c` 後會重新執行
    `sh util/ffmpeg/build.sh`，並讓連結它的執行檔自動重新連結（否則 lake 不會察覺 .o 已更新）。 -/
target ffmpegShimO pkg : System.FilePath := do
  let src ← inputTextFile (pkg.dir / "util" / "ffmpeg" / "c" / "leanai_ffmpeg_shim.c")
  let obj := pkg.dir / "util" / "ffmpeg" / "build" / "leanai_ffmpeg_shim.o"
  buildFileAfterDep obj src fun _ => do
    let out ← IO.Process.output { cmd := "sh", args := #["util/ffmpeg/build.sh"], cwd := some pkg.dir }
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

/-- GUI 的原生連結參數：Rust（Tauri）靜態函式庫與 C 薄包裝。需先執行 `sh util/gui/native/build.sh`。 -/
def guiNativeLinkArgs : Array String :=
  let d := "util/gui/native"
  -- shim 以目的檔直接連結（而非封存檔），才能讓其中覆寫的 lean_run_main 生效
  let base := #[d ++ "/build/leanai_gui_shim.o", "-L" ++ d ++ "/target/release", "-lleanai_gui_native"]
  if System.Platform.isOSX then
    -- macOS：系統框架與 macOS SDK（syslibroot；Lean 內建連結器會把 --sysroot 指向 toolchain，
    -- 找不到系統框架，需另行補上 SDK 搜尋路徑）。Carbon 提供 tao 用到的鍵盤 API。
    -- 連結修補過的 libleanrt.a（lean_run_main 降為 local，見 util/gui/native/c/patch_leanrt.py），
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
    macOS：Cranelift CPU JIT（util/ir/rs）+ Metal MPS GPU（util/ir/metal）。
    非 macOS（如 Linux）：改連 ir/cpu 的純 C CPU 後端（提供相同 FFI 符號，
    需先 `sh util/ir/cpu/build.sh`；或直接 `sh util/ir/build.sh` 依平台分流）。 -/
def irExeLinkArgs : Array String :=
  if System.Platform.isOSX then
    irLinkArgs ++ #["-Lutil/ir/metal/build", "-lleanai_ir_mps", "-Wl,-undefined,dynamic_lookup"]
  else
    #["-Lutil/ir/cpu/build", "-lleanai_ir_cpu", "-lpthread", "-ldl", "-lm"]

lean_exe videomlp where
  root := `examples.VideoMlp
  srcDir := "util/ffmpeg"
  moreLinkObjs := #[ffmpegShimO]
  moreLinkArgs := ffmpegLinkArgs ++ irExeLinkArgs

lean_exe ffmpegtest where
  root := `examples.FfmpegTestMain
  srcDir := "util/ffmpeg"
  moreLinkObjs := #[ffmpegShimO]
  moreLinkArgs := ffmpegLinkArgs

lean_exe guihello where
  root := `examples.Hello
  srcDir := "util/gui"
  moreLinkArgs := guiNativeLinkArgs

lean_exe guiprogress where
  root := `examples.Progress
  srcDir := "util/gui"
  moreLinkArgs := guiNativeLinkArgs

lean_exe guiprotocoltest where
  root := `tests.ProtocolTest
  srcDir := "util/gui"

lean_exe irnndemo where
  root := `examples.IrnnDemo
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnnconnect4 where
  root := `examples.Connect4AzMain
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe world_ppo where
  root := `examples.WorldPPOMain
  srcDir := "ai/ppo"
  moreLinkArgs := irExeLinkArgs

lean_exe irnnmnist where
  root := `examples.IrnnMnistMain
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnngpt where
  root := `examples.IrnnGptMain
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnntest where
  root := `examples.IrnnTestMain
  srcDir := "ai/irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irtest where
  root := `IrTestMain
  srcDir := "util/ir/examples"
  moreLinkArgs := irExeLinkArgs

-- llm 的 matvec 可走 ir 後端（--backend ir）：macOS 連 MPS、
-- Linux 連 CPU shim，與 irnn 系列相同；需先 sh util/ir/build.sh。
-- stanza 放在 irExeLinkArgs 定義之後才能引用它。
lean_exe llm where
  root := `Main
  srcDir := "ai/llm/examples"
  moreLinkArgs := irExeLinkArgs


lean_exe imgtool where
  root := `examples.ImageMain
  srcDir := "util/image"

lean_exe optdemo where
  root := `OptDemo
  srcDir := "sci/opt/examples"

lean_exe ctnpdemo where
  root := `NpDemo
  srcDir := "sci/ct/examples"

lean_exe gomoku where
  root := `examples.Gomoku
  srcDir := "ai/game/gomoku/examples"

lean_exe milpdemo where
  root := `MilpDemo
  srcDir := "sci/opt/examples"

lean_exe astardemo where
  root := `AstarDemo
  srcDir := "web/framework/examples"
  moreLinkArgs := tlsLinkArgs

lean_lib IterTools where srcDir := "util/itertools"

lean_exe iterdemo where
  root := `IterToolsDemo
  srcDir := "util/itertools/examples"

lean_exe graphdrawdemo where
  root := `GraphDrawDemo
  srcDir := "sci/rplot/examples"




