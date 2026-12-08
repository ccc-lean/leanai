#!/bin/sh
# 建置 MPS GPU 後端（Obj-C++ runtime + C shim）
set -e
MPS_DIR="$(cd "$(dirname "$0")" && pwd)"
SDK="$(xcrun --show-sdk-path 2>/dev/null || echo /Library/Developer/CommandLineTools/SDKs/MacOSX.sdk)"
LEAN_INC="$(lean --print-prefix)/include"
mkdir -p "$MPS_DIR/build"
# MPS runtime（Obj-C++，需要 Metal/MPS framework headers）
clang++ -c -fPIC -O2 -x objective-c++ -isysroot "$SDK" \
  "$MPS_DIR/mps_matmul.mm" -o "$MPS_DIR/build/mps_matmul.o"
# C shim（用系統 cc，避免 Homebrew LLVM 的 math.h 衝突）
cc -c -fPIC -O2 -I"$LEAN_INC" \
  "$MPS_DIR/mps_shim.c" -o "$MPS_DIR/build/mps_shim.o"
rm -f "$MPS_DIR/build/libleanai_ir_mps.a"
ar rcs "$MPS_DIR/build/libleanai_ir_mps.a" "$MPS_DIR/build/mps_matmul.o" "$MPS_DIR/build/mps_shim.o"
echo "built: metal/build/libleanai_ir_mps.a"
