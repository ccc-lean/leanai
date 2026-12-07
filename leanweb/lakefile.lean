import Lake
open Lake DSL

/-- 內嵌版 LeanWeb（原 ccc-lean/leanweb；MIT，見 ../LICENSE）。 -/
package leanweb

@[default_target]
lean_lib LeanWeb

/-- TLS 後端（rustls）的連結參數。需先執行 `sh tls/build.sh` 產生靜態函式庫。
    只有執行檔需要連結；函式庫本身是純 Lean，可直接建置。 -/
def tlsLinkArgs : Array String :=
  let d := (__dir__ : System.FilePath).toString ++ "/tls"
  let base := #["-L" ++ d ++ "/build", "-L" ++ d ++ "/target/release",
    "-lleanweb_tls_shim", "-lleantls"]
  -- Linux（glibc）需要明確連結 pthread、dl、m；macOS 的 libSystem 已包含這些符號。
  if System.Platform.isOSX then base else base ++ #["-lpthread", "-ldl", "-lm"]

lean_exe demo where
  root := `examples.Demo
  moreLinkArgs := tlsLinkArgs

lean_exe webapp where
  root := `examples.WebApp
  moreLinkArgs := tlsLinkArgs
