// 最小 MPS matmul（從 MLR runtime 抽取）
//
// lake 以 -Wl,-undefined,dynamic_lookup 連結（Lean 內建 lld 無法解析 macOS
// framework 的 .tbd），ObjC class 引用會在啟動時被綁成 nil，事後 dlopen 也
// 無法補救。因此這裡完全不用靜態符號引用，改於執行期 dlopen + dlsym 取得
// Metal/MPS 的類別與函數。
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

extern "C" void ir_mps_matmul(const float* a, const float* b, float* c,
                               int64_t M, int64_t N, int64_t K) {
  @autoreleasepool {
    if (!loadFrameworks()) return;
    if (!dev) {
      dev = pMTLCreateSystemDefaultDevice();
      if (!dev) return;
      queue = [dev newCommandQueue];
      if (!queue) return;
    }

    id<MTLBuffer> bufA = [dev newBufferWithBytes:a length:M*K*sizeof(float) options:MTLResourceStorageModeShared];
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
  }
}
