//! leanai-gui 的 Rust 層：以 Tauri 建立視窗，並提供 C ABI 給 Lean 使用。
//!
//! 執行緒模型：
//! - Tauri 的事件迴圈必須在主執行緒，`leanai_gui_run` 由 Lean 的 main 直接呼叫並阻塞。
//! - JS 呼叫 `lean_call` 命令時，命令在背景執行緒執行，把訊息轉到主執行緒，
//!   由 Lean 回呼（主執行緒）處理並回傳字串。
//! - `leanai_gui_dispatch` 可從任何執行緒把工作派送到主執行緒執行。
//! - Lean 物件只在主執行緒上被碰觸（派送前由 C 端標記為多執行緒共享）。

use std::ffi::{c_char, c_void, CStr, CString};
use std::path::{Component, Path, PathBuf};
use std::sync::mpsc;
use std::sync::{Mutex, OnceLock};

use tauri::{AppHandle, Manager, WebviewUrl, WebviewWindowBuilder};

/// Lean 端提供的訊息回呼：輸入訊息，回傳以 malloc 配置的 C 字串（由 `leanai_gui_free_string` 釋放）。
pub type LeanCallback = unsafe extern "C" fn(ctx: *mut c_void, msg: *const c_char) -> *mut c_char;

/// Lean 端提供的派送工作：在主執行緒上被呼叫。
pub type LeanTask = unsafe extern "C" fn(ctx: *mut c_void);

#[derive(Clone, Copy)]
struct Bridge {
    cb: usize,
    ctx: usize,
}

static APP: OnceLock<AppHandle> = OnceLock::new();
static PAGE: OnceLock<Mutex<String>> = OnceLock::new();
static ASSET_DIR: OnceLock<Option<PathBuf>> = OnceLock::new();
static BRIDGE: OnceLock<Bridge> = OnceLock::new();

/// JS → Lean：在主執行緒呼叫 Lean 回呼，並等待字串結果。
#[tauri::command]
async fn lean_call(app: AppHandle, msg: String) -> Result<String, String> {
    let (tx, rx) = mpsc::channel::<String>();
    let bridge = *BRIDGE.get().ok_or("bridge not initialized")?;
    app.run_on_main_thread(move || {
        let c_msg = match CString::new(msg) {
            Ok(s) => s,
            Err(_) => {
                let _ = tx.send("error: message contains NUL".into());
                return;
            }
        };
        let out = unsafe {
            let f: LeanCallback = std::mem::transmute(bridge.cb);
            f(bridge.ctx as *mut c_void, c_msg.as_ptr())
        };
        let s = if out.is_null() {
            String::new()
        } else {
            let owned = unsafe { CStr::from_ptr(out) }.to_string_lossy().into_owned();
            unsafe { leanai_gui_free_string(out) };
            owned
        };
        let _ = tx.send(s);
    })
    .map_err(|e| e.to_string())?;
    rx.recv().map_err(|e| e.to_string())
}

/// 釋放 Lean 回呼回傳的字串。
#[no_mangle]
pub unsafe extern "C" fn leanai_gui_free_string(p: *mut c_char) {
    if !p.is_null() {
        drop(CString::from_raw(p));
    }
}

/// 在目前視窗執行 JavaScript。必須在主執行緒呼叫（例如在 Lean 的回呼或派送工作中）。
#[no_mangle]
pub unsafe extern "C" fn leanai_gui_eval(js: *const c_char) -> i32 {
    let js = match CStr::from_ptr(js).to_str() {
        Ok(s) => s,
        Err(_) => return -1,
    };
    match APP.get().and_then(|app| app.get_webview_window("main")) {
        Some(w) => match w.eval(js) {
            Ok(()) => 0,
            Err(_) => -2,
        },
        None => -3,
    }
}

/// 把工作派送到主執行緒執行（可從任何執行緒呼叫）。回傳 0 表示已排入佇列。
#[no_mangle]
pub unsafe extern "C" fn leanai_gui_dispatch(f: LeanTask, ctx: *mut c_void) -> i32 {
    let app = match APP.get() {
        Some(a) => a,
        None => return -1,
    };
    let fp = f as usize;
    let cp = ctx as usize;
    match app.run_on_main_thread(move || {
        let f: LeanTask = unsafe { std::mem::transmute(fp) };
        unsafe { f(cp as *mut c_void) };
    }) {
        Ok(()) => 0,
        Err(_) => -2,
    }
}

/// 副檔名對應的 Content-Type（資源目錄的檔案）。
fn mime_for(path: &Path) -> &'static str {
    match path.extension().and_then(|e| e.to_str()).unwrap_or("") {
        "html" | "htm" => "text/html; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "js" | "mjs" => "text/javascript; charset=utf-8",
        "json" => "application/json; charset=utf-8",
        "svg" => "image/svg+xml",
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "woff2" => "font/woff2",
        "txt" => "text/plain; charset=utf-8",
        _ => "application/octet-stream",
    }
}

/// 解析 `leanaigui://` 的請求路徑：只允許資源目錄內的相對路徑（拒絕 `..` 與絕對路徑）。
fn safe_asset_path(dir: &Path, uri_path: &str) -> Option<PathBuf> {
    let rel = uri_path.trim_start_matches('/');
    let p = Path::new(rel);
    if p.components().any(|c| !matches!(c, Component::Normal(_))) {
        return None;
    }
    Some(dir.join(p))
}

/// 建立視窗並進入 Tauri 事件迴圈（阻塞直到視窗關閉）。
/// `assetDir` 為 null 時不提供資源目錄。回傳 0 表示正常結束。
#[no_mangle]
pub unsafe extern "C" fn leanai_gui_run(
    title: *const c_char,
    html: *const c_char,
    asset_dir: *const c_char,
    cb: LeanCallback,
    ctx: *mut c_void,
) -> i32 {
    let title = CStr::from_ptr(title).to_string_lossy().into_owned();
    let html = CStr::from_ptr(html).to_string_lossy().into_owned();
    let dir = if asset_dir.is_null() {
        None
    } else {
        let s = CStr::from_ptr(asset_dir).to_string_lossy().into_owned();
        if s.is_empty() { None } else { Some(PathBuf::from(s)) }
    };
    let _ = PAGE.set(Mutex::new(html));
    let _ = ASSET_DIR.set(dir);
    let _ = BRIDGE.set(Bridge { cb: cb as usize, ctx: ctx as usize });

    let result = tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![lean_call])
        .register_uri_scheme_protocol("leanai-gui", |_ctx, req| {
            let uri_path = req.uri().path().to_string();
            let not_found = || {
                tauri::http::Response::builder()
                    .status(404)
                    .header("content-type", "text/plain; charset=utf-8")
                    .body(b"not found".to_vec())
                    .expect("valid response")
            };
            if uri_path == "/" || uri_path.is_empty() {
                let body = PAGE
                    .get()
                    .map(|m| m.lock().map(|p| p.clone()).unwrap_or_default())
                    .unwrap_or_default();
                return tauri::http::Response::builder()
                    .header("content-type", "text/html; charset=utf-8")
                    .body(body.into_bytes())
                    .expect("valid response");
            }
            let dir = match ASSET_DIR.get().and_then(|d| d.as_ref()) {
                Some(d) => d,
                None => return not_found(),
            };
            let file = match safe_asset_path(dir, &uri_path) {
                Some(f) => f,
                None => return not_found(),
            };
            match std::fs::read(&file) {
                Ok(bytes) => tauri::http::Response::builder()
                    .header("content-type", mime_for(&file))
                    .body(bytes)
                    .expect("valid response"),
                Err(_) => not_found(),
            }
        })
        .setup(move |app| {
            let _ = APP.set(app.handle().clone());
            let url: tauri::Url = "leanaigui://localhost/".parse().expect("valid url");
            WebviewWindowBuilder::new(app, "main", WebviewUrl::CustomProtocol(url))
                .title(title.clone())
                .inner_size(960.0, 640.0)
                .build()?;
            Ok(())
        })
        .run(tauri::generate_context!());

    match result {
        Ok(()) => 0,
        Err(_) => -1,
    }
}
