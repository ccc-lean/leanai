#!/bin/sh
# 建置 ir 的所有後端（Cranelift CPU JIT + Metal MPS GPU）
set -e
IR_DIR="$(cd "$(dirname "$0")" && pwd)"

# ── Cranelift CPU JIT ──
cd "$IR_DIR/rs"
cargo build --release --quiet
LEAN_INC="$(lean --print-prefix)/include"
mkdir -p build/rust
cc -c -fPIC -O2 -I"$LEAN_INC" ../c/leanai_ir.c -o build/leanai_ir.o
rm -rf build/rust/* target/release/libleanai_ir.a
(cd build/rust && ar x ../../target/release/libleanai_ir_rs.a)
ar rcs target/release/libleanai_ir.a build/rust/*.o build/leanai_ir.o
echo "built: rs/target/release/libleanai_ir.a"

# ── Metal GPU（MPS matmul，macOS only）──
sh "$IR_DIR/metal/build.sh"

# ── 清除使用 ir 的執行檔（強制重連結）──
rm -f "$IR_DIR/../.lake/build/bin/irtest"
echo "── 全部後端建置完成 ──"
