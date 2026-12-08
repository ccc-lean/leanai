#!/bin/sh
# 建置 ir 的 Rust 後端（Cranelift JIT）與 Lean FFI 薄包裝（C）。
set -e
cd "$(dirname "$0")/rs"
cargo build --release --quiet
LEAN_INC="$(lean --print-prefix)/include"
mkdir -p build/rust
cc -c -fPIC -O2 -I"$LEAN_INC" ../c/leanai_ir.c -o build/leanai_ir.o
rm -rf build/rust/* target/release/libleanai_ir.a
(cd build/rust && ar x ../../target/release/libleanai_ir_rs.a)
ar rcs target/release/libleanai_ir.a build/rust/*.o build/leanai_ir.o
rm -f ../.lake/build/bin/irtest
echo "built: rs/target/release/libleanai_ir.a"
