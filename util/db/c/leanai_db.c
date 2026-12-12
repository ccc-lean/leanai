/* Lean 4 的 FFI 薄包裝：把 Lean 物件（String、ByteArray、IO 結果）轉為
   leanai_db Rust 靜態函式庫（sqlx）的 C ABI 呼叫。 */
#include <lean/lean.h>
#include <stdint.h>
#include <string.h>

uint64_t leanai_db_open_rs(const char* url);
void leanai_db_close_rs(uint64_t h);
int32_t leanai_db_query_rs(uint64_t h, const char* sql, const char* params,
                           uint8_t** out, size_t* outlen);
void leanai_db_last_error_rs(uint8_t* out, size_t cap);
void leanai_db_free_rs(uint8_t* p);

static lean_obj_res io_user_error(const char* msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

static lean_obj_res bytes_from(const uint8_t* p, size_t n) {
  lean_object* a = lean_alloc_sarray(1, n, n);
  if (n > 0) memcpy(lean_sarray_cptr(a), p, n);
  return a;
}

LEAN_EXPORT lean_obj_res leanai_db_open(b_lean_obj_arg url, lean_obj_arg w) {
  (void)w;
  uint64_t h = leanai_db_open_rs(lean_string_cstr(url));
  return lean_io_result_mk_ok(lean_box_uint64(h));
}

LEAN_EXPORT lean_obj_res leanai_db_close(uint64_t h, lean_obj_arg w) {
  (void)w;
  leanai_db_close_rs(h);
  return lean_io_result_mk_ok(lean_box(0));
}

/* 執行 SQL；成功回傳 JSON 結果（ByteArray），失敗回傳 IO 錯誤（含 last error）。 */
LEAN_EXPORT lean_obj_res leanai_db_query(uint64_t h, b_lean_obj_arg sql,
                                         b_lean_obj_arg params, lean_obj_arg w) {
  (void)w;
  uint8_t* out = NULL;
  size_t outlen = 0;
  int32_t rc = leanai_db_query_rs(h, lean_string_cstr(sql), lean_string_cstr(params),
                                  &out, &outlen);
  if (rc != 0) {
    uint8_t err[1024];
    leanai_db_last_error_rs(err, sizeof err);
    err[sizeof err - 1] = 0;
    return io_user_error((const char*)err);
  }
  lean_obj_res res = lean_io_result_mk_ok(bytes_from(out, outlen));
  leanai_db_free_rs(out);
  return res;
}

/* 取得上一次的錯誤訊息（除錯用）。 */
LEAN_EXPORT lean_obj_res leanai_db_last_error(lean_obj_arg w) {
  (void)w;
  uint8_t err[1024];
  leanai_db_last_error_rs(err, sizeof err);
  err[sizeof err - 1] = 0;
  return lean_io_result_mk_ok(lean_mk_string((const char*)err));
}
