/* Lean 4 FFI：ir 的 CPU 後端（Linux 等非 macOS 平台用）
 *
 * 提供與 macOS 後端完全相同的 4 個 FFI 符號，讓 Lean 端（IR.Jit / IR.Mps）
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

/* matmul：A(M×K) · B(K×N) → C(M×N)，row-major f32。
 * macOS 上同名符號由 ir/metal 的 MPS GPU 實作；這裡是 CPU 版（ikj 迴圈，
 * 對 B/C 的列連續存取，讓編譯器自動向量化）。 */
LEAN_EXPORT lean_obj_res leanai_ir_mps_matmul(
    b_lean_obj_arg a, b_lean_obj_arg b,
    uint64_t m, uint64_t n, uint64_t k, lean_obj_arg w) {
  (void)w;
  const float* restrict pa = (const float*)lean_sarray_cptr(a);
  const float* restrict pb = (const float*)lean_sarray_cptr(b);
  lean_object* res = lean_alloc_sarray(1, m * n * 4, m * n * 4);
  float* restrict pc = (float*)lean_sarray_cptr(res);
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
  return lean_io_result_mk_ok(res);
}
