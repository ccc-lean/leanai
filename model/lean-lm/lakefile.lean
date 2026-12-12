import Lake
open Lake DSL

/-- lean-lm：用 Lean（leanai 的 irnn 引擎）訓練的、專門學習 Lean 程式碼的
    小型字元級語言模型。仿照 tiny-lm 的作法：先在 Lean 程式碼語料上預訓練，
    再在「提示 → Lean 程式碼」的語料上微調。

    本專案是巢狀在 leanai 樹裡的獨立 Lake 套件（leanai/model/lean-lm/），
    leanai 本體在 ../..，所以用相對路徑 require；不修改 leanai 的 lakefile，
    leanai 的 lean_lib srcDir 也不包含 model/，外層建置不會碰到這裡。 -/
package «lean-lm» where
  version := v!"0.1.0"

require leanai from "../.."

/-- ir 加速後端的連結參數（下游執行檔不會繼承 leanai 的連結參數，必須在這裡重複宣告；
    邏輯與 leanai/lakefile.lean 的 irExeLinkArgs 完全相同，只是路徑改為相對
    leanai 根目錄 ../..）。
    macOS：Cranelift CPU JIT（ir/rs）+ Metal MPS GPU（ir/metal）。
    非 macOS（如 Linux）：ir/cpu 的純 C CPU 後端（提供相同 FFI 符號）。
    前置條件：先執行 `sh ../../ir/build.sh` 建好後端函式庫
    （macOS 上會建 Cranelift + MPS，之後自動使用 MPS）。 -/
def irBackendLinkArgs : Array String :=
  if System.Platform.isOSX then
    #["-L../../ir/rs/target/release", "-lleanai_ir",
      "-L../../ir/metal/build", "-lleanai_ir_mps",
      "-Wl,-undefined,dynamic_lookup"]
  else
    #["-L../../ir/cpu/build", "-lleanai_ir_cpu",
      "-lpthread", "-ldl", "-lm"]

/-- 主程式：訓練（預訓練 + 微調）與生成。 -/
lean_exe «lean-lm» where
  root := `Main
  moreLinkArgs := irBackendLinkArgs

/-- 語料產生器：純 Lean，不需要 ir 後端。 -/
lean_exe «data-gen» where
  root := `DataGen
