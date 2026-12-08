/* Lean 4 的 FFI 薄包裝：回呼轉換、eval、派送到主執行緒、以及 lean_run_main 覆寫。 */
#include <lean/lean.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

int32_t leanai_gui_run(const char* title, const char* html, const char* asset_dir, void* cb, void* ctx);
int32_t leanai_gui_eval(const char* js);
int32_t leanai_gui_dispatch(void (*f)(void*), void* ctx);

/* 由 Rust 在主執行緒呼叫：把訊息交給 Lean 的處理函式，回傳 malloc 配置的字串（Rust 負責釋放）。 */
static char* leanai_gui_lean_callback(void* ctx, const char* msg) {
  lean_object* f = (lean_object*)ctx;
  lean_inc(f);
  lean_object* r = lean_apply_2(f, lean_mk_string(msg), lean_box(0));
  char* out;
  if (lean_io_result_is_ok(r)) {
    out = strdup(lean_string_cstr(lean_io_result_get_value(r)));
  } else {
    out = strdup("error: Lean handler failed");
  }
  lean_dec(r);
  return out;
}

LEAN_EXPORT lean_obj_res leanai_gui_run_lean(b_lean_obj_arg title, b_lean_obj_arg html,
                                          b_lean_obj_arg asset_dir,
                                          lean_obj_arg handler, lean_obj_arg w) {
  (void)w;
  const char* dir = lean_string_size(asset_dir) > 1 ? lean_string_cstr(asset_dir) : NULL;
  int32_t rc = leanai_gui_run(lean_string_cstr(title), lean_string_cstr(html), dir,
                           (void*)leanai_gui_lean_callback, (void*)handler);
  lean_dec(handler);
  if (rc != 0)
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("leanai-gui: failed to run the window")));
  return lean_io_result_mk_ok(lean_box(0));
}

LEAN_EXPORT lean_obj_res leanai_gui_eval_lean(b_lean_obj_arg js, lean_obj_arg w) {
  (void)w;
  int32_t rc = leanai_gui_eval(lean_string_cstr(js));
  if (rc != 0)
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("leanai-gui: eval failed (not on the main thread or no window)")));
  return lean_io_result_mk_ok(lean_box(0));
}

/* 派送到主執行緒的工作：以 IO Unit 閉包的形式執行；錯誤會印到 stderr。 */
static void leanai_gui_lean_action(void* ctx) {
  lean_object* act = (lean_object*)ctx;
  lean_inc(act);
  lean_object* r = lean_apply_1(act, lean_box(0));
  if (!lean_io_result_is_ok(r)) {
    lean_io_result_show_error(r);
  }
  lean_dec(r);
  lean_dec(act); /* 釋放派送時持有的參考 */
}

LEAN_EXPORT lean_obj_res leanai_gui_dispatch_lean(lean_obj_arg act, lean_obj_arg w) {
  (void)w;
  lean_mark_mt(act); /* 物件將跨執行緒使用 */
  if (leanai_gui_dispatch(leanai_gui_lean_action, (void*)act) != 0) {
    lean_dec(act);
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("leanai-gui: dispatch failed (no window)")));
  }
  return lean_io_result_mk_ok(lean_box(0));
}

/* 覆寫 Lean 執行環境的 lean_run_main：讓 main 在行程的主執行緒上執行（GUI 事件迴圈需要）。 */
LEAN_EXPORT lean_object* lean_run_main(lean_object* (*main_fn)(int, char**), int argc, char** argv) {
  return main_fn(argc, argv);
}
