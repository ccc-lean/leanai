import Lake
open Lake DSL

/-- leanai 單一套件：多個 lean_lib（資料夾即模組根，以 srcDir 指向各子目錄），
    下游只需 `require leanai`，不會有套件名衝突。 -/
package leanai where
  version := v!"1.2.0"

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
lean_lib NN where srcDir := "nn"
lean_lib RStat where srcDir := "rstat"
lean_lib RPlot where srcDir := "rplot"
lean_lib ML where srcDir := "ml"
lean_lib World where srcDir := "world"
lean_lib Web where srcDir := "web"
lean_lib Agent where srcDir := "agent"
lean_lib Crypto where srcDir := "crypto"
lean_lib IR where srcDir := "ir"
lean_lib IRNN where srcDir := "irnn"
lean_lib DB where srcDir := "db"

lean_exe gpt where
  root := `GptMain
  srcDir := "nn"

lean_exe mnist where
  root := `MnistMain
  srcDir := "nn"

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

lean_exe agent where
  root := `AgentMain
  srcDir := "agent"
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

/-- ir 加速後端的執行檔連結參數（Cranelift CPU JIT + Metal MPS GPU）。 -/
def irExeLinkArgs : Array String :=
  let base := irLinkArgs ++ #["-Lir/metal/build", "-lleanai_ir_mps"]
  let extra := if System.Platform.isOSX then #["-Wl,-undefined,dynamic_lookup"] else #[]
  base ++ extra

lean_exe irnndemo where
  root := `IrnnDemo
  srcDir := "irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnnmnist where
  root := `IrnnMnistMain
  srcDir := "irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnngpt where
  root := `IrnnGptMain
  srcDir := "irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irnntest where
  root := `IrnnTestMain
  srcDir := "irnn"
  moreLinkArgs := irExeLinkArgs

lean_exe irtest where
  root := `IrTestMain
  srcDir := "ir"
  moreLinkArgs :=
    let base := irLinkArgs ++ #["-Lir/metal/build", "-lleanai_ir_mps"]
    let extra := if System.Platform.isOSX then #["-Wl,-undefined,dynamic_lookup"] else #[]
    base ++ extra

