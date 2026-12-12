/* Lean 4 FFI：ir 的 CPU 後端（Linux 等非 macOS 平台用）
 *
 * 提供與 macOS 後端完全相同的 FFI 符號（elementwise 3 個 + matmul + buffer handle 3 個），讓 Lean 端（IR.Jit / IR.Mps）
 * 不需要任何平台分支：
 *   - leanai_ir_run_bin / leanai_ir_run_un / leanai_ir_last_error
 *       macOS 上由 ir/rs（Cranelift CPU JIT）+ ir/c/leanai_ir.c 提供；
 *       這裡改以純 C 迴圈實作相同語意（f32 elementwise）。
 *   - leanai_ir_mps_matmul
 *       macOS 上由 ir/metal（Metal Performance Shaders GPU）提供；
 *       這裡改以 CPU matmul 實作。符號名保留 mps 是為了不動 Lean 端 FFI 宣告；
 *       未來若要加 CUDA 後端，可在同一介面後面替換本檔案的 matmul 實作。
 *
 * macOS 建置完全不使用本檔案（lakefile 依 System.Platform.isOSX 選擇連結）。
 */
#include <lean/lean.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <pthread.h>

static char last_error[1024] = "";

static lean_obj_res io_user_error(const char* msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

/* 二元 elementwise：op 0=add 1=sub 2=mul 3=div（與 ir/rs 的 JIT kernel 相同） */
LEAN_EXPORT lean_obj_res leanai_ir_run_bin(uint32_t op, uint64_t count,
                                           b_lean_obj_arg a, b_lean_obj_arg b,
                                           lean_obj_arg out, lean_obj_arg w) {
  (void)w;
  if (op >= 4) {
    snprintf(last_error, sizeof last_error, "bad op");
    return io_user_error(last_error);
  }
  const float* pa = (const float*)lean_sarray_cptr(a);
  const float* pb = (const float*)lean_sarray_cptr(b);
  float* po = (float*)lean_sarray_cptr(out);
  for (uint64_t i = 0; i < count; i++) {
    float x = pa[i], y = pb[i], v;
    switch (op) {
      case 0: v = x + y; break;
      case 1: v = x - y; break;
      case 2: v = x * y; break;
      default: v = x / y; break;
    }
    po[i] = v;
  }
  return lean_io_result_mk_ok(out);
}

/* 一元 elementwise：op 0=relu 1=sigmoid 2=tanh 3=exp 4=neg。
 * sigmoid/tanh/exp 與 ir/rs 相同：先升到 double 用 libm 算，再降回 float。 */
LEAN_EXPORT lean_obj_res leanai_ir_run_un(uint32_t op, uint64_t count,
                                          b_lean_obj_arg a,
                                          lean_obj_arg out, lean_obj_arg w) {
  (void)w;
  if (op >= 5) {
    snprintf(last_error, sizeof last_error, "bad op");
    return io_user_error(last_error);
  }
  const float* pa = (const float*)lean_sarray_cptr(a);
  float* po = (float*)lean_sarray_cptr(out);
  for (uint64_t i = 0; i < count; i++) {
    float x = pa[i], v;
    switch (op) {
      case 0: v = x > 0.0f ? x : 0.0f; break;
      case 1: v = (float)(1.0 / (1.0 + exp(-(double)x))); break;
      case 2: v = (float)tanh((double)x); break;
      case 3: v = (float)exp((double)x); break;
      default: v = -x; break;
    }
    po[i] = v;
  }
  return lean_io_result_mk_ok(out);
}

LEAN_EXPORT lean_obj_res leanai_ir_last_error(lean_obj_arg w) {
  (void)w;
  return lean_io_result_mk_ok(lean_mk_string(last_error));
}

/* matmul 核心：C(M×N) = A(M×K) · B(K×N)，row-major f32（ikj 迴圈，
 * 對 B/C 的列連續存取，讓編譯器自動向量化）。 */
static void matmul_f32(const float* restrict pa, const float* restrict pb,
                       float* restrict pc, uint64_t m, uint64_t n, uint64_t k) {
  memset(pc, 0, m * n * sizeof(float));
  for (uint64_t i = 0; i < m; i++) {
    float* crow = pc + i * n;
    for (uint64_t kk = 0; kk < k; kk++) {
      float aik = pa[i * k + kk];
      const float* brow = pb + kk * n;
      for (uint64_t j = 0; j < n; j++) {
        crow[j] += aik * brow[j];
      }
    }
  }
}

/* matmul：A、B 每呼叫傳入。macOS 上同名符號由 ir/metal 的 MPS GPU
 * 實作；這裡是 CPU 版。 */
LEAN_EXPORT lean_obj_res leanai_ir_mps_matmul(
    b_lean_obj_arg a, b_lean_obj_arg b,
    uint64_t m, uint64_t n, uint64_t k, lean_obj_arg w) {
  (void)w;
  lean_object* res = lean_alloc_sarray(1, m * n * 4, m * n * 4);
  matmul_f32((const float*)lean_sarray_cptr(a),
             (const float*)lean_sarray_cptr(b),
             (float*)lean_sarray_cptr(res), m, n, k);
  return lean_io_result_mk_ok(res);
}

/* ── Persistent buffer handle（roadmap8 #1，決策 D1 (b)）──────────────
 * 權重矩陣上傳一次常駐 native 端（macOS：MTLBuffer；這裡 malloc 複本），
 * 之後 matmul 只傳 activation。handle = registry 索引 + 1（0 無效），
 * 釋放後 slot 可重用；上限 4096 個 buffer，避免無限成長。 */
#define IR_MAX_BUFFERS 4096
typedef struct { float* data; uint64_t bytes; } IrBuffer;
static IrBuffer ir_buffers[IR_MAX_BUFFERS];
static pthread_mutex_t ir_buffers_mu = PTHREAD_MUTEX_INITIALIZER;

LEAN_EXPORT lean_obj_res leanai_ir_buffer_create(
    b_lean_obj_arg data, lean_obj_arg w) {
  (void)w;
  uint64_t bytes = lean_sarray_size(data);
  float* copy = (float*)malloc(bytes ? bytes : 4);
  if (!copy) return io_user_error("ir buffer_create: malloc 失敗");
  memcpy(copy, lean_sarray_cptr(data), bytes);
  pthread_mutex_lock(&ir_buffers_mu);
  uint64_t handle = 0;
  for (uint64_t i = 0; i < IR_MAX_BUFFERS; i++) {
    if (!ir_buffers[i].data) {
      ir_buffers[i].data = copy;
      ir_buffers[i].bytes = bytes;
      handle = i + 1;
      break;
    }
  }
  pthread_mutex_unlock(&ir_buffers_mu);
  if (!handle) {
    free(copy);
    return io_user_error("ir buffer_create: buffer 數已達上限 4096");
  }
  return lean_io_result_mk_ok(lean_box_uint64(handle));
}

LEAN_EXPORT lean_obj_res leanai_ir_buffer_free(uint64_t handle, lean_obj_arg w) {
  (void)w;
  if (handle >= 1 && handle <= IR_MAX_BUFFERS) {
    pthread_mutex_lock(&ir_buffers_mu);
    free(ir_buffers[handle - 1].data);
    ir_buffers[handle - 1].data = NULL;
    ir_buffers[handle - 1].bytes = 0;
    pthread_mutex_unlock(&ir_buffers_mu);
  }
  return lean_io_result_mk_ok(lean_box(0));
}

/* matmul：A 取自 persistent buffer，B 每呼叫傳入。 */
LEAN_EXPORT lean_obj_res leanai_ir_matmul_buf(
    uint64_t handle, b_lean_obj_arg b,
    uint64_t m, uint64_t n, uint64_t k, lean_obj_arg w) {
  (void)w;
  pthread_mutex_lock(&ir_buffers_mu);
  IrBuffer buf = (handle >= 1 && handle <= IR_MAX_BUFFERS)
                   ? ir_buffers[handle - 1] : (IrBuffer){NULL, 0};
  pthread_mutex_unlock(&ir_buffers_mu);
  if (!buf.data || buf.bytes < m * k * sizeof(float))
    return io_user_error("ir matmul_buf: 無效 handle 或 buffer 太小");
  if (lean_sarray_size(b) < k * n * sizeof(float))
    return io_user_error("ir matmul_buf: B 太小");
  lean_object* res = lean_alloc_sarray(1, m * n * 4, m * n * 4);
  matmul_f32(buf.data, (const float*)lean_sarray_cptr(b),
             (float*)lean_sarray_cptr(res), m, n, k);
  return lean_io_result_mk_ok(res);
}
