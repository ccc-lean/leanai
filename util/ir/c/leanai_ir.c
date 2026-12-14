/* Lean 4 FFI shim：leanai_ir_rs（Cranelift JIT）*/
#include <lean/lean.h>
#include <stdint.h>
#include <string.h>

int32_t leanai_ir_run_bin_rs(uint32_t op, uint64_t count,
                             const uint8_t* a, const uint8_t* b, uint8_t* out);
int32_t leanai_ir_run_un_rs(uint32_t op, uint64_t count,
                            const uint8_t* a, uint8_t* out);
void leanai_ir_last_error_rs(uint8_t* out, size_t cap);

static lean_obj_res io_user_error(const char* msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

/* 執行二元 kernel：op + count + a + b → 填入 out */
LEAN_EXPORT lean_obj_res leanai_ir_run_bin(uint32_t op, uint64_t count,
                                           b_lean_obj_arg a, b_lean_obj_arg b,
                                           lean_obj_arg out, lean_obj_arg w) {
  (void)w;
  int32_t rc = leanai_ir_run_bin_rs(op, count,
    lean_sarray_cptr(a), lean_sarray_cptr(b), lean_sarray_cptr(out));
  if (rc != 0) {
    uint8_t err[1024];
    leanai_ir_last_error_rs(err, sizeof err);
    err[sizeof err - 1] = 0;
    return io_user_error((const char*)err);
  }
  return lean_io_result_mk_ok(out);
}

LEAN_EXPORT lean_obj_res leanai_ir_run_un(uint32_t op, uint64_t count,
                                          b_lean_obj_arg a,
                                          lean_obj_arg out, lean_obj_arg w) {
  (void)w;
  int32_t rc = leanai_ir_run_un_rs(op, count,
    lean_sarray_cptr(a), lean_sarray_cptr(out));
  if (rc != 0) {
    uint8_t err[1024];
    leanai_ir_last_error_rs(err, sizeof err);
    err[sizeof err - 1] = 0;
    return io_user_error((const char*)err);
  }
  return lean_io_result_mk_ok(out);
}

LEAN_EXPORT lean_obj_res leanai_ir_last_error(lean_obj_arg w) {
  (void)w;
  uint8_t err[1024];
  leanai_ir_last_error_rs(err, sizeof err);
  err[sizeof err - 1] = 0;
  return lean_io_result_mk_ok(lean_mk_string((const char*)err));
}
