# gui: Desktop GUI for Lean (Tauri + system WebView)

[English](README.md) | [繁體中文](README.tw.md)

Build native desktop windows from Lean. The window shell is Rust/[Tauri](https://tauri.app/) using the OS's built-in WebView (WebKitGTK on Linux, WebKit on macOS); Lean owns the page content and all application logic. Vendored into `leanai` from the standalone `leangui` project (symbols renamed `leanai_gui_*`).

## Quick Start

macOS (Command Line Tools + Rust required):

```bash
sh util/gui/native/build.sh    # builds Rust (Tauri) static lib + C shim + patched leanrt
lake build guihello
./.lake/build/bin/guihello
```

Linux (verified on Ubuntu 24.04):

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

| Function | Description |
|---|---|
| `GUI.run window handler` | string protocol: opens the window, runs the event loop, returns when closed. Call from `main` |
| `GUI.runJson window handler` | JSON protocol: JS calls `leanJson(cmd, arg)`; errors return `{"error": …}` |
| `GUI.eval js` | run JavaScript in the current window (main thread only: inside handlers or `onMain`) |
| `GUI.background act` | run work on a background thread without blocking the UI |
| `GUI.onMain act` | dispatch work back to the main thread (callable from any thread) |
| `GUI.leanJsonScript` | page helper `leanJson(cmd, arg)` (JSON protocol) |
| `GUI.leanCallScript` | page helper `leanCall(cmd, arg)` (string protocol) |
| `GUI.jsString s` | safely embed a Lean string into JavaScript |
| `GUI.parseMessage msg` | protocol parsing: `"cmd\targ"` → `(cmd, arg)` |

Calling Lean from the page:

```javascript
// in the page's <script> (after GUI.leanCallScript is injected)
document.getElementById('inc').onclick = async () => {
  document.getElementById('count').textContent = await leanCall('inc');
};
```

## Threading model (important)

- Tauri's event loop must run on the process's main thread. Lean's runtime normally runs `main` on a background thread, so `util/gui/native/c/leanai_gui_shim.c` overrides `lean_run_main` (via a patched `libleanrt.a`, see `native/c/patch_leanrt.py`) so `main` runs on the main thread. Only executables linking the GUI are affected.
- The main thread stack size is OS-determined (~8 MB), not Lean's larger default. Watch out for deep recursion.
- Handlers run on the main thread. Use `background` for slow computation and `onMain` to post results/updates back.
- `eval` is main-thread-only (inside handlers or `onMain`).

## Examples & tests

| Target | Contents |
|---|---|
| `lake exe guihello` | counter + greeting demo (string protocol, `eval`) |
| `lake exe guiprogress` | prime counting demo (JSON protocol, background work, progress dispatch, assets dir) |
| `lake exe guiprotocoltest` | protocol unit tests, 5 checks (no window needed) |

```bash
lake build guiprotocoltest && ./.lake/build/bin/guiprotocoltest
sh util/gui/tests/gui_smoke.sh               # Linux: Xvfb + xdotool click + screenshot
sh util/gui/tests/gui_progress_smoke.sh      # Linux: progress demo screenshot (100%, 17984 primes)
```

## Layout

```
GUI.lean                 high-level API: Window, run, runJson, eval, background, onMain, protocol helpers
GUI/Native.lean          FFI declarations
examples/                Hello (string protocol), Progress (JSON protocol + assets/), progress/page.html
tests/                   ProtocolTest.lean + Linux smoke scripts
native/
  Cargo.toml, build.rs   Rust crate `leanai_gui_native` (staticlib)
  tauri.conf.json        Tauri config (withGlobalTauri)
  src/lib.rs             window, custom leanaigui:// scheme, JS→Lean command, C ABI
  c/leanai_gui_shim.c    Lean FFI: callback conversion, eval, lean_run_main override
  c/patch_leanrt.py      macOS: produce patched libleanrt.a (lean_run_main demoted)
  build.sh               build script
  dist/, icons/          Tauri frontend dir and icon
```

## Known limitations

- JavaScript can invoke any `lean_call` command string — handlers must validate input. CSP is currently `null`; only local `leanaigui://` content is served.
- Single window only; no native menus, file dialogs, or notifications yet.
- Exceptions from background work are swallowed — report via `onMain`.
- Page content must be a string (served via `leanaigui://`); files in the assets dir can be referenced from the page.
- `main` runs on the main thread, so heavy computation in `main` blocks the UI.
- The bundled `icons/icon.png` is a placeholder.
