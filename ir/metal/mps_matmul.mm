// 最小 MPS matmul（從 MLR runtime 抽取）
//
// lake 以 -Wl,-undefined,dynamic_lookup 連結（Lean 內建 lld 無法解析 macOS
// framework 的 .tbd），ObjC class 引用會在啟動時被綁成 nil，事後 dlopen 也
// 無法補救。因此這裡完全不用靜態符號引用，改於執行期 dlopen + dlsym 取得
// Metal/MPS 的類別與函數。
//
// roadmap8 #1（決策 D1 (b) 明確 handle）：persistent buffer——權重矩陣以
// ir_mps_buffer_create 上傳一次常駐 MTLBuffer，之後 ir_mps_matmul_buf
// 只上傳 activation，不再每 token 以 newBufferWithBytes 複製整個權重矩陣。
// 記憶體管理為 MRC（build.sh 未開 ARC）：buffer_create 回傳的 MTLBuffer
// 為 +1（newBufferWithBytes），所有權交給 shim 的 registry，
// ir_mps_buffer_free 時 release；matmul 內暫時物件逐一 release。
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>

static id<MTLDevice> dev = nil;
static id<MTLCommandQueue> queue = nil;
static Class clsMPSMatrixDescriptor = nil;
static Class clsMPSMatrix = nil;
static Class clsMPSMatrixMultiplication = nil;
static id<MTLDevice> (*pMTLCreateSystemDefaultDevice)(void) = nil;

static bool loadFrameworks(void) {
  if (clsMPSMatrixMultiplication != nil) return true;
  void* hM = dlopen("/System/Library/Frameworks/Metal.framework/Metal", RTLD_LAZY);
  if (!hM) return false;
  void* hP = dlopen("/System/Library/Frameworks/MetalPerformanceShaders.framework/MetalPerformanceShaders", RTLD_NOW);
  if (!hP) return false;
  pMTLCreateSystemDefaultDevice = (id<MTLDevice> (*)(void))dlsym(hM, "MTLCreateSystemDefaultDevice");
  clsMPSMatrixDescriptor = (__bridge Class)dlsym(hP, "OBJC_CLASS_$_MPSMatrixDescriptor");
  clsMPSMatrix = (__bridge Class)dlsym(hP, "OBJC_CLASS_$_MPSMatrix");
  clsMPSMatrixMultiplication = (__bridge Class)dlsym(hP, "OBJC_CLASS_$_MPSMatrixMultiplication");
  return pMTLCreateSystemDefaultDevice && clsMPSMatrixDescriptor &&
         clsMPSMatrix && clsMPSMatrixMultiplication;
}

static bool ensureDevice(void) {
  if (!loadFrameworks()) return false;
  if (!dev) {
    dev = pMTLCreateSystemDefaultDevice();
    if (!dev) return false;
    queue = [dev newCommandQueue];
    if (!queue) return false;
  }
  return true;
}

// C(M×N) = A(M×K) · B(K×N)；bufA 為既有 MTLBuffer（不釋放），
// B 每呼叫上傳、C 每呼叫新建，暫時物件用完即 release。
static void matmulWithBufferA(id<MTLBuffer> bufA, const float* b, float* c,
                              int64_t M, int64_t N, int64_t K) {
  id<MTLBuffer> bufB = [dev newBufferWithBytes:b length:K*N*sizeof(float) options:MTLResourceStorageModeShared];
  id<MTLBuffer> bufC = [dev newBufferWithLength:M*N*sizeof(float) options:MTLResourceStorageModeShared];

  MPSMatrixDescriptor *da = [(id)clsMPSMatrixDescriptor matrixDescriptorWithRows:M columns:K rowBytes:K*sizeof(float) dataType:MPSDataTypeFloat32];
  MPSMatrixDescriptor *db = [(id)clsMPSMatrixDescriptor matrixDescriptorWithRows:K columns:N rowBytes:N*sizeof(float) dataType:MPSDataTypeFloat32];
  MPSMatrixDescriptor *dc = [(id)clsMPSMatrixDescriptor matrixDescriptorWithRows:M columns:N rowBytes:N*sizeof(float) dataType:MPSDataTypeFloat32];
  MPSMatrix *mA = [[(id)clsMPSMatrix alloc] initWithBuffer:bufA offset:0 descriptor:da];
  MPSMatrix *mB = [[(id)clsMPSMatrix alloc] initWithBuffer:bufB offset:0 descriptor:db];
  MPSMatrix *mC = [[(id)clsMPSMatrix alloc] initWithBuffer:bufC offset:0 descriptor:dc];
  MPSMatrixMultiplication *mm = [[(id)clsMPSMatrixMultiplication alloc] initWithDevice:dev resultRows:M resultColumns:N interiorColumns:K];

  id<MTLCommandBuffer> cb = [queue commandBuffer];
  [mm encodeToCommandBuffer:cb leftMatrix:mA rightMatrix:mB resultMatrix:mC];
  [cb commit];
  [cb waitUntilCompleted];

  float* src = (float*)bufC.contents;
  memcpy(c, src, M*N*sizeof(float));

  [mm release];
  [mA release];
  [mB release];
  [mC release];
  [bufB release];
  [bufC release];
}

extern "C" void ir_mps_matmul(const float* a, const float* b, float* c,
                               int64_t M, int64_t N, int64_t K) {
  @autoreleasepool {
    if (!ensureDevice()) return;
    id<MTLBuffer> bufA = [dev newBufferWithBytes:a length:M*K*sizeof(float) options:MTLResourceStorageModeShared];
    matmulWithBufferA(bufA, b, c, M, N, K);
    [bufA release];
  }
}

// 建立 persistent buffer：回傳 MTLBuffer（+1，所有權交呼叫端 registry），
// 失敗回 NULL。
extern "C" void* ir_mps_buffer_create(const float* data, int64_t bytes) {
  @autoreleasepool {
    if (!ensureDevice()) return NULL;
    id<MTLBuffer> buf = [dev newBufferWithBytes:data
                                         length:(NSUInteger)(bytes > 0 ? bytes : 4)
                                        options:MTLResourceStorageModeShared];
    return (void*)buf;
  }
}

// 釋放 persistent buffer（與 buffer_create 的 +1 配對）。
extern "C" void ir_mps_buffer_free(void* buf) {
  @autoreleasepool {
    if (buf) [(id<MTLBuffer>)buf release];
  }
}

// matmul：A 取自 persistent buffer（不複製、不釋放），B 每呼叫上傳。
extern "C" void ir_mps_matmul_buf(void* bufA, const float* b, float* c,
                                  int64_t M, int64_t N, int64_t K) {
  @autoreleasepool {
    if (!ensureDevice() || !bufA) return;
    matmulWithBufferA((id<MTLBuffer>)bufA, b, c, M, N, K);
  }
}
