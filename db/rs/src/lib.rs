//! leanai 的資料庫驅動層：以 C ABI 暴露 sqlx（SQLite；PostgreSQL 之後加入）。
//! JSON 協定：參數為 JSON 陣列（null/數字/字串/布林），結果為
//! {"columns": [...], "rows": [[...]], "rowsAffected": N, "lastInsertRowid": n}。
//! 錯誤以回傳值 -1 表示，訊息透過 leanai_db_last_error 取得。

use std::collections::HashMap;
use std::ffi::{CStr, CString};
use std::sync::{Mutex, OnceLock};

use serde_json::{json, Value as J};
use sqlx::sqlite::SqlitePool;
use sqlx::{Column, Row, TypeInfo};
use std::str::FromStr;

enum Pool {
    Sqlite(SqlitePool),
}

static RUNTIME: OnceLock<tokio::runtime::Runtime> = OnceLock::new();

fn rt() -> &'static tokio::runtime::Runtime {
    RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .build()
            .expect("tokio runtime")
    })
}

static POOLS: Mutex<Option<HashMap<u64, Pool>>> = Mutex::new(None);
static NEXT_ID: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
static LAST_ERROR: Mutex<String> = Mutex::new(String::new());

fn set_err<S: Into<String>>(m: S) {
    *LAST_ERROR.lock().unwrap() = m.into();
}

macro_rules! cstr {
    ($p:expr) => {
        unsafe { CStr::from_ptr($p) }.to_string_lossy().into_owned()
    };
}

/// 開啟連線（URL 決定驅動；目前支援 sqlite://...?mode=rwc 與 sqlite::memory:）。
#[no_mangle]
pub extern "C" fn leanai_db_open_rs(url: *const std::os::raw::c_char) -> u64 {
    let u = cstr!(url);
    // 單一連線：BEGIN/COMMIT 等狀態語句必須落在同一條連線上
    let res = rt().block_on(async {
        let conn_opts = sqlx::sqlite::SqliteConnectOptions::from_str(&u)?.foreign_keys(true);
        let opts = sqlx::sqlite::SqlitePoolOptions::new()
            .max_connections(1)
            .after_connect(|conn, _meta| {
                Box::pin(async move {
                    sqlx::query("PRAGMA foreign_keys=ON").execute(conn).await?;
                    Ok(())
                })
            });
        opts.connect_with(conn_opts).await
    });
    match res {
        Ok(pool) => {
            let mut guard = POOLS.lock().unwrap();
            let m = guard.get_or_insert_with(HashMap::new);
            let id = NEXT_ID.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            m.insert(id, Pool::Sqlite(pool));
            id
        }
        Err(e) => {
            set_err(format!("connect failed: {e}"));
            0
        }
    }
}

#[no_mangle]
pub extern "C" fn leanai_db_close_rs(h: u64) {
    let pool = {
        let mut m = POOLS.lock().unwrap();
        match m.as_mut().and_then(|x| x.remove(&h)) {
            Some(Pool::Sqlite(p)) => p,
            None => return,
        }
    };
    rt().block_on(async move {
        let _ = pool.close().await;
    });
}

fn decode_cell(r: &sqlx::sqlite::SqliteRow, i: usize, ti: &str) -> J {
    let fallback = || match r.try_get::<Option<String>, _>(i) {
        Ok(Some(s)) => json!(s),
        _ => J::Null,
    };
    match ti {
        "INTEGER" => match r.try_get::<Option<i64>, _>(i) {
            Ok(Some(v)) => json!(v),
            _ => fallback(),
        },
        "REAL" | "FLOAT" | "DOUBLE" => match r.try_get::<Option<f64>, _>(i) {
            Ok(Some(v)) => json!(v),
            _ => fallback(),
        },
        "TEXT" => match r.try_get::<Option<String>, _>(i) {
            Ok(Some(v)) => json!(v),
            _ => fallback(),
        },
        "BLOB" => match r.try_get::<Option<Vec<u8>>, _>(i) {
            Ok(Some(v)) => json!(format!("<blob {} bytes>", v.len())),
            _ => fallback(),
        },
        _ => fallback(),
    }
}

/// 執行 SQL：SELECT/PRAGMA/WITH 回傳列；其他回傳 rowsAffected。
/// 回傳 0 = 成功（`*out` 為 malloc 的 JSON 字串，呼叫端用 leanai_db_free 釋放）；
/// -1 = 錯誤（見 leanai_db_last_error）。
#[no_mangle]
pub extern "C" fn leanai_db_query_rs(
    h: u64,
    sql: *const std::os::raw::c_char,
    params: *const std::os::raw::c_char,
    out: *mut *mut u8,
    outlen: *mut usize,
) -> i32 {
    let sqls = cstr!(sql);
    let pj = cstr!(params);
    let pool = {
        let m = POOLS.lock().unwrap();
        match m.as_ref().and_then(|m| m.get(&h)) {
            Some(Pool::Sqlite(p)) => p.clone(),
            None => {
                set_err("invalid connection handle");
                return -1;
            }
        }
    };
    let pv: J = match serde_json::from_str(&pj) {
        Ok(v) => v,
        Err(e) => {
            set_err(format!("params JSON 解析失敗: {e}"));
            return -1;
        }
    };
    let empty = Vec::new();
    let pv_arr = pv.as_array().unwrap_or(&empty);
    let upper = sqls.trim_start().to_uppercase();
    let is_query =
        upper.starts_with("SELECT") || upper.starts_with("PRAGMA") || upper.starts_with("WITH");
    let res: Result<J, String> = rt().block_on(async move {
        let mut q = sqlx::query(&sqls);
        for v in pv_arr {
            q = match v {
                J::Null => q.bind(Option::<String>::None),
                J::Bool(b) => q.bind(if *b { 1i64 } else { 0i64 }),
                J::Number(n) => match n.as_i64() {
                    Some(i) => q.bind(i),
                    None => q.bind(n.as_f64().unwrap_or(0.0)),
                },
                J::String(s) => q.bind(s.clone()),
                _ => q.bind(Option::<String>::None),
            };
        }
        if is_query {
            let rows = q.fetch_all(&pool).await.map_err(|e| format!("query failed: {e}"))?;
            let mut cols = Vec::new();
            if let Some(r0) = rows.first() {
                for c in r0.columns() {
                    cols.push(c.name().to_string());
                }
            }
            let mut jrows = Vec::with_capacity(rows.len());
            for r in &rows {
                let mut jr = Vec::with_capacity(r.columns().len());
                for (i, c) in r.columns().iter().enumerate() {
                    jr.push(decode_cell(r, i, c.type_info().name()));
                }
                jrows.push(jr);
            }
            Ok(json!({"columns": cols, "rows": jrows, "rowsAffected": 0}))
        } else {
            let r = q.execute(&pool).await.map_err(|e| format!("execute failed: {e}"))?;
            Ok(json!({"columns": [], "rows": [], "rowsAffected": r.rows_affected(),
                      "lastInsertRowid": r.last_insert_rowid()}))
        }
    });
    match res {
        Ok(doc) => {
            let s = doc.to_string();
            unsafe {
                let p = libc::malloc(s.len() + 1) as *mut u8;
                std::ptr::copy_nonoverlapping(s.as_bytes().as_ptr(), p, s.len());
                *p.add(s.len()) = 0;
                *out = p;
                *outlen = s.len();
            }
            0
        }
        Err(e) => {
            set_err(e);
            -1
        }
    }
}

#[no_mangle]
pub extern "C" fn leanai_db_last_error_rs(out: *mut u8, cap: usize) -> i32 {
    let e = LAST_ERROR.lock().unwrap().clone();
    let b = e.as_bytes();
    let n = b.len().min(cap.saturating_sub(1));
    unsafe {
        std::ptr::copy_nonoverlapping(b.as_ptr(), out, n);
        *out.add(n) = 0;
    }
    0
}

#[no_mangle]
pub extern "C" fn leanai_db_free_rs(p: *mut u8) {
    unsafe {
        libc::free(p as *mut libc::c_void);
    }
}

/// 供 C shim 轉換錯誤字串用（回傳靜態文字副本的長度）。
#[allow(dead_code)]
pub fn err_cstring(msg: &str) -> CString {
    CString::new(msg).unwrap_or_else(|_| CString::new("db error").unwrap())
}
