#include <lean/lean.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>

/* MLR runtime 的 matmul（由 mps_matmul.mm 提供，Obj-C++） */
extern void ir_mps_matmul(const float* a, const float* b, float* c,
                          long long M, long long N, long long K);
/* Persistent buffer（roadmap8 #1）：MTLBuffer 常駐，handle 見下方 registry */
extern void* ir_mps_buffer_create(const float* data, long long bytes);
extern void ir_mps_buffer_free(void* buf);
extern void ir_mps_matmul_buf(void* bufA, const float* b, float* c,
                              long long M, long long N, long long K);

/* 在獨立 pthread 上執行：Metal/MPS 會用大量 stack 與訊號機制，
   與 Lean runtime 的 stack-overflow 偵測（SIGSEGV handler）相衝，
   故隔離到自己的 thread stack 上。 */
typedef struct {
  const float* a; const float* b; float* c;
  long long m, n, k;
  void* buf;          /* buffer_create 結果 / matmul_buf 的 A */
  long long bytes;    /* buffer_create 的位元組數 */
} MatmulArgs;

static void* matmul_thread(void* p) {
  MatmulArgs* x = (MatmulArgs*)p;
  ir_mps_matmul(x->a, x->b, x->c, x->m, x->n, x->k);
  return NULL;
}

static void* buffer_create_thread(void* p) {
  MatmulArgs* x = (MatmulArgs*)p;
  x->buf = ir_mps_buffer_create(x->a, x->bytes);
  return NULL;
}

static void* buffer_free_thread(void* p) {
  MatmulArgs* x = (MatmulArgs*)p;
  ir_mps_buffer_free(x->buf);
  return NULL;
}

static void* matmul_buf_thread(void* p) {
  MatmulArgs* x = (MatmulArgs*)p;
  ir_mps_matmul_buf(x->buf, x->b, x->c, x->m, x->n, x->k);
  return NULL;
}

/* 在 16 MB stack 的 pthread 上跑 fn(args)，回傳 pthread_create 結果。 */
static int run_on_thread(void* (*fn)(void*), MatmulArgs* args) {
  pthread_attr_t attr;
  pthread_attr_init(&attr);
  pthread_attr_setstacksize(&attr, 16 * 1024 * 1024); /* 16 MB，避開 Lean 主執行緒 */
  pthread_t th;
  int rc = pthread_create(&th, &attr, fn, args);
  pthread_attr_destroy(&attr);
  if (rc == 0) pthread_join(th, NULL);
  return rc;
}

static lean_obj_res io_user_error(const char* msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

LEAN_EXPORT lean_obj_res leanai_ir_mps_matmul(
    b_lean_obj_arg a, b_lean_obj_arg b,
    uint64_t m, uint64_t n, uint64_t k, lean_obj_arg w) {
  (void)w;
  float* out = (float*)malloc(m * n * sizeof(float));
  MatmulArgs args = {
    (const float*)lean_sarray_cptr(a),
    (const float*)lean_sarray_cptr(b), out,
    (long long)m, (long long)n, (long long)k, NULL, 0
  };
  if (run_on_thread(matmul_thread, &args) != 0) {
    free(out);
    return io_user_error("MPS thread 建立失敗");
  }
  lean_object* res = lean_alloc_sarray(1, m * n * 4, m * n * 4);
  memcpy(lean_sarray_cptr(res), out, m * n * 4);
  free(out);
  return lean_io_result_mk_ok(res);
}

/* ── Persistent buffer handle（roadmap8 #1，決策 D1 (b)）──────────────
 * handle = registry 索引 + 1（0 無效），釋放後 slot 可重用；
 * 上限 4096 個 buffer。與 ir/cpu 的 CPU shim 相同介面/語意。 */
#define IR_MAX_BUFFERS 4096
typedef struct { void* buf; uint64_t bytes; } IrBuffer;
static IrBuffer ir_buffers[IR_MAX_BUFFERS];
static pthread_mutex_t ir_buffers_mu = PTHREAD_MUTEX_INITIALIZER;

LEAN_EXPORT lean_obj_res leanai_ir_buffer_create(
    b_lean_obj_arg data, lean_obj_arg w) {
  (void)w;
  uint64_t bytes = lean_sarray_size(data);
  MatmulArgs args = {
    (const float*)lean_sarray_cptr(data), NULL, NULL,
    0, 0, 0, NULL, (long long)bytes
  };
  if (run_on_thread(buffer_create_thread, &args) != 0)
    return io_user_error("MPS thread 建立失敗");
  if (!args.buf)
    return io_user_error("ir buffer_create: MPS buffer 建立失敗");
  pthread_mutex_lock(&ir_buffers_mu);
  uint64_t handle = 0;
  for (uint64_t i = 0; i < IR_MAX_BUFFERS; i++) {
    if (!ir_buffers[i].buf) {
      ir_buffers[i].buf = args.buf;
      ir_buffers[i].bytes = bytes;
      handle = i + 1;
      break;
    }
  }
  pthread_mutex_unlock(&ir_buffers_mu);
  if (!handle) {
    MatmulArgs free_args = {NULL, NULL, NULL, 0, 0, 0, args.buf, 0};
    run_on_thread(buffer_free_thread, &free_args);
    return io_user_error("ir buffer_create: buffer 數已達上限 4096");
  }
  return lean_io_result_mk_ok(lean_box_uint64(handle));
}

LEAN_EXPORT lean_obj_res leanai_ir_buffer_free(uint64_t handle, lean_obj_arg w) {
  (void)w;
  void* buf = NULL;
  if (handle >= 1 && handle <= IR_MAX_BUFFERS) {
    pthread_mutex_lock(&ir_buffers_mu);
    buf = ir_buffers[handle - 1].buf;
    ir_buffers[handle - 1].buf = NULL;
    ir_buffers[handle - 1].bytes = 0;
    pthread_mutex_unlock(&ir_buffers_mu);
  }
  if (buf) {
    MatmulArgs args = {NULL, NULL, NULL, 0, 0, 0, buf, 0};
    run_on_thread(buffer_free_thread, &args);
  }
  return lean_io_result_mk_ok(lean_box(0));
}

/* matmul：A 取自 persistent MTLBuffer（不複製權重），B 每呼叫上傳。 */
LEAN_EXPORT lean_obj_res leanai_ir_matmul_buf(
    uint64_t handle, b_lean_obj_arg b,
    uint64_t m, uint64_t n, uint64_t k, lean_obj_arg w) {
  (void)w;
  pthread_mutex_lock(&ir_buffers_mu);
  IrBuffer buf = (handle >= 1 && handle <= IR_MAX_BUFFERS)
                   ? ir_buffers[handle - 1] : (IrBuffer){NULL, 0};
  pthread_mutex_unlock(&ir_buffers_mu);
  if (!buf.buf || buf.bytes < m * k * sizeof(float))
    return io_user_error("ir matmul_buf: 無效 handle 或 buffer 太小");
  if (lean_sarray_size(b) < k * n * sizeof(float))
    return io_user_error("ir matmul_buf: B 太小");
  float* out = (float*)malloc(m * n * sizeof(float));
  MatmulArgs args = {
    NULL, (const float*)lean_sarray_cptr(b), out,
    (long long)m, (long long)n, (long long)k, buf.buf, 0
  };
  if (run_on_thread(matmul_buf_thread, &args) != 0) {
    free(out);
    return io_user_error("MPS thread 建立失敗");
  }
  lean_object* res = lean_alloc_sarray(1, m * n * 4, m * n * 4);
  memcpy(lean_sarray_cptr(res), out, m * n * 4);
  free(out);
  return lean_io_result_mk_ok(res);
}
