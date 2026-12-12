import FFmpeg.Meta

/-! # ffmpeg / ffprobe CLI 包裝（第一階段）

用子程序呼叫 ffmpeg / ffprobe。錯誤一律轉為 `Except String`；
找不到工具時給出安裝指引。環境變數 `LEANAI_FFMPEG` 可指向工具所在目錄。 -/

namespace FFmpeg.Cli

/-- 工具路徑：`LEANAI_FFMPEG` 環境變數目錄優先，否則依賴 PATH。 -/
def toolPath (tool : String) : IO String := do
  match ← IO.getEnv "LEANAI_FFMPEG" with
  | some dir => return s!"{dir}/{tool}"
  | none => return tool

/-- 只取 stderr 的最後幾行（ffmpeg 的錯誤訊息在尾端）。 -/
def tailLines (err : String) (n : Nat) : String :=
  let ls := err.splitOn "\n" |>.filter (fun l => !l.trimAscii.isEmpty) |>.toArray
  let k := if ls.size > n then ls.size - n else 0
  "\n".intercalate ((ls.drop k).toList)

/-- 執行工具並收集 stdout；非零結束碼或無法執行 → error。 -/
def run (tool : String) (args : Array String) : IO (Except String String) := do
  let cmd ← toolPath tool
  try
    let child ← IO.Process.spawn
      { cmd := cmd, args := args, stdout := .piped, stderr := .piped }
    let out ← child.stdout.readToEnd
    let err ← child.stderr.readToEnd
    let code ← child.wait
    if code == 0 then
      return .ok out
    else
      return .error s!"{tool} 結束碼 {code}：{tailLines err 5}"
  catch e =>
    return .error s!"無法執行 {cmd}（{e}）；請安裝 ffmpeg（macOS: brew install ffmpeg，Ubuntu: apt install ffmpeg），或設 LEANAI_FFMPEG 指向工具目錄"

/-- 工具是否可用（執行 -version 成功）。 -/
def available (tool : String) : IO Bool := do
  match ← run tool #["-version"] with
  | .ok _ => return true
  | .error _ => return false

/-- 工具版本（-version 的第一行）。 -/
def version (tool : String) : IO (Except String String) := do
  match ← run tool #["-version"] with
  | .error e => return .error e
  | .ok out => return .ok ((out.splitOn "\n").getD 0 "").trimAscii.toString

/-- ffmpeg 是否可用。 -/
def ffmpegAvailable : IO Bool := available "ffmpeg"

/-- ffprobe 是否可用。 -/
def ffprobeAvailable : IO Bool := available "ffprobe"

end FFmpeg.Cli
