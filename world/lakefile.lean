import Lake
open Lake DSL

package world

require leanweb from "../leanweb"

@[default_target]
lean_lib World

lean_exe world where
  root := `Main

/-- leanweb（內嵌版 LeanWeb）的 TLS 後端（rustls）連結參數。
    需先在 web 目錄執行 `sh tls/build.sh` 產生靜態函式庫
    （即使不用 HTTPS，連結時仍需要這些符號）。 -/
def tlsLinkArgs : Array String :=
  let d := (__dir__ : System.FilePath).toString ++ "/../leanweb/tls"
  let base := #["-L" ++ d ++ "/build", "-L" ++ d ++ "/target/release",
    "-lleanweb_tls_shim", "-lleantls"]
  -- Linux 需明確連結 pthread、dl、m（macOS 的 libSystem 已內含）
  if System.Platform.isOSX then base else base ++ #["-lpthread", "-ldl", "-lm"]

lean_exe frozenlake where
  root := `FrozenLakeMain
  moreLinkArgs := tlsLinkArgs

lean_exe cartpole where
  root := `CartPoleMain
  moreLinkArgs := tlsLinkArgs
