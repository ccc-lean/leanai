# gui：Lean 的桌面 GUI（Tauri + 系統 WebView）

[English](README.md) | [繁體中文](README.tw.md)

在 Lean 中建立原生桌面視窗。視窗外殼是 Rust/[Tauri](https://tauri.app/)，使用作業系統內建的 WebView（Linux 為 WebKitGTK、macOS 為 WebKit）；Lean 負責頁面內容與全部應用邏輯。本套件自獨立專案 `leangui` 併入 `leanai`（符號改名為 `leanai_gui_*`）。

## 快速開始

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

## API

```lean
import GUI
open GUI

def main : IO Unit := do
  let counter ← IO.mkRef 0
  run { title := "我的視窗", html := "<html>…</html>" } fun cmd arg => do
    match cmd with
    | "inc" => counter.modify (· + 1); return toString (← counter.get)
    | "greet" => eval s!"document.getElementById('msg').textContent = {jsString ("你好，" ++ arg)}"; return "ok"
    | _ => return "unknown"
```

| 函式 | 說明 |
|---|---|
| `GUI.run window handler` | 字串協定：開啟視窗並進入事件迴圈，視窗關閉後回傳。必須在 `main` 中呼叫 |
| `GUI.runJson window handler` | JSON 協定：JS 以 `leanJson(cmd, arg)` 呼叫；handler 拋出的例外回傳 `{"error": …}` |
| `GUI.eval js` | 在目前視窗執行 JavaScript（只能在主執行緒呼叫：handler 或 `onMain` 之中） |
| `GUI.background act` | 在背景執行緒執行工作，不阻塞 UI |
| `GUI.onMain act` | 把工作派送到主執行緒（可從任何執行緒呼叫） |
| `GUI.leanJsonScript` | 頁面可用的 `leanJson(cmd, arg)`（JSON 協定） |
| `GUI.leanCallScript` | 頁面可用的 `leanCall(cmd, arg)`（字串協定） |
| `GUI.jsString s` | 把 Lean 字串安全地放進 JavaScript |
| `GUI.parseMessage msg` | 協定解析：`"命令\t參數"` → `(命令, 參數)` |

頁面中的 JavaScript 呼叫 Lean：

```javascript
// 頁面的 <script> 中（需先放入 GUI.leanCallScript）
document.getElementById('inc').onclick = async () => {
  document.getElementById('count').textContent = await leanCall('inc');
};
```

## 執行緒模型（重要）

- Tauri 的事件迴圈必須在行程的主執行緒上。Lean 的執行環境預設把 `main` 放到背景執行緒，因此 `util/gui/native/c/leanai_gui_shim.c` 覆寫了 `lean_run_main`（透過修補版 `libleanrt.a`，見 `native/c/patch_leanrt.py`），讓 `main` 直接在主執行緒執行。只有連結 GUI 的執行檔會受影響。
- 主執行緒的堆疊大小由作業系統決定（約 8 MB），而非 Lean 預設的較大堆疊。深度遞迴請留意。
- handler 在主執行緒上執行。耗時計算請用 `background` 放到背景執行緒，結果再用 `onMain` 回到主執行緒。
- `eval` 只能在主執行緒呼叫（handler 或 `onMain` 之中）。

## 範例與測試

| 目標 | 內容 |
|---|---|
| `lake exe guihello` | 計數器與問候示範（字串協定、`eval`） |
| `lake exe guiprogress` | 素數計數示範（JSON 協定、背景計算、派送進度、資源目錄） |
| `lake exe guiprotocoltest` | 協定單元測試 5 項（不需視窗） |

```bash
lake build guiprotocoltest && ./.lake/build/bin/guiprotocoltest
sh util/gui/tests/gui_smoke.sh               # Linux：Xvfb + xdotool 點擊 + 截圖
sh util/gui/tests/gui_progress_smoke.sh      # Linux：progress 截圖（應為 100% 與 17984 個素數）
```

## 目錄結構

```
GUI.lean                 高階 API：Window、run、runJson、eval、background、onMain、協定輔助
GUI/Native.lean          FFI 宣告
examples/                Hello（字串協定）、Progress（JSON 協定 + assets/）、progress/page.html
tests/                   ProtocolTest.lean + Linux 冒煙測試
native/
  Cargo.toml, build.rs   Rust crate `leanai_gui_native`（staticlib）
  tauri.conf.json        Tauri 設定（withGlobalTauri）
  src/lib.rs             視窗、自訂 leanaigui:// scheme、JS→Lean 命令、C ABI
  c/leanai_gui_shim.c    Lean FFI：回呼轉換、eval、lean_run_main 覆寫
  c/patch_leanrt.py      macOS：產生修補版 libleanrt.a（lean_run_main 降為 local）
  build.sh               建置腳本
  dist/, icons/          Tauri 前端目錄與圖示
```

## 已知限制

- JavaScript 可呼叫任何 `lean_call` 命令字串，handler 必須自行驗證輸入。目前 CSP 為 `null`，只載入本地 `leanaigui://` 內容。
- 只支援單一視窗；尚未提供原生選單、檔案對話框、系統通知。
- 背景工作的例外不會自動回報到 UI，需自行用 `onMain` 回報。
- 頁面內容只能是字串（經 `leanaigui://` 動態提供）；資源目錄內的檔案可被頁面引用。
- Lean 的 `main` 在主執行緒上執行，耗時計算會阻塞 UI。
- 內建 `icons/icon.png` 為佔位圖示。
