#!/bin/sh
# 建置 ir 的 CPU 後端（Linux 等非 macOS 平台用；macOS 請用 ir/build.sh 的
# Cranelift + Metal MPS 路徑，本腳本不會被 macOS 建置引用）。
set -e
CPU_DIR="$(cd "$(dirname "$0")" && pwd)"
LEAN_INC="$(lean --print-prefix)/include"
mkdir -p "$CPU_DIR/build"
cc -c -fPIC -O3 -I"$LEAN_INC" \
  "$CPU_DIR/leanai_ir_cpu.c" -o "$CPU_DIR/build/leanai_ir_cpu.o"
rm -f "$CPU_DIR/build/libleanai_ir_cpu.a"
ar rcs "$CPU_DIR/build/libleanai_ir_cpu.a" "$CPU_DIR/build/leanai_ir_cpu.o"
echo "built: cpu/build/libleanai_ir_cpu.a"
# 清除使用 ir 的執行檔（強制重連結，與 ir/build.sh 相同作法）
for exe in irtest irnntest irnndemo irnnmnist irnngpt irnnconnect4 world_ppo videomlp llm; do
  rm -f "$CPU_DIR/../../.lake/build/bin/$exe"
done
