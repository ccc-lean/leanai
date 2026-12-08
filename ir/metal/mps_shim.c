#include <lean/lean.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>

/* MLR runtime 的 matmul（由 mps_matmul.mm 提供，Obj-C++） */
extern void ir_mps_matmul(const float* a, const float* b, float* c,
                          long long M, long long N, long long K);

/* 在獨立 pthread 上執行：Metal/MPS 會用大量 stack 與訊號機制，
   與 Lean runtime 的 stack-overflow 偵測（SIGSEGV handler）相衝，
   故隔離到自己的 thread stack 上。 */
typedef struct {
  const float* a; const float* b; float* c;
  long long m, n, k;
} MatmulArgs;

static void* matmul_thread(void* p) {
  MatmulArgs* x = (MatmulArgs*)p;
  ir_mps_matmul(x->a, x->b, x->c, x->m, x->n, x->k);
  return NULL;
}

LEAN_EXPORT lean_obj_res leanai_ir_mps_matmul(
    b_lean_obj_arg a, b_lean_obj_arg b,
    uint64_t m, uint64_t n, uint64_t k, lean_obj_arg w) {
  (void)w;
  float* out = (float*)malloc(m * n * sizeof(float));
  MatmulArgs args = {
    (const float*)lean_sarray_cptr(a),
    (const float*)lean_sarray_cptr(b), out,
    (long long)m, (long long)n, (long long)k
  };
  pthread_attr_t attr;
  pthread_attr_init(&attr);
  pthread_attr_setstacksize(&attr, 16 * 1024 * 1024); /* 16 MB，避開 Lean 主執行緒 */
  pthread_t th;
  int rc = pthread_create(&th, &attr, matmul_thread, &args);
  pthread_attr_destroy(&attr);
  if (rc != 0) {
    free(out);
    lean_object* err = lean_mk_io_user_error((lean_object*)lean_mk_string("MPS thread 建立失敗"));
    return lean_io_result_mk_error(err);
  }
  pthread_join(th, NULL);
  lean_object* res = lean_alloc_sarray(1, m * n * 4, m * n * 4);
  memcpy(lean_sarray_cptr(res), out, m * n * 4);
  free(out);
  return lean_io_result_mk_ok(res);
}
