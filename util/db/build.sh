#!/bin/sh
# 建置 db 的 Rust 後端（sqlx + tokio）與 Lean FFI 薄包裝（C），
# 產出 util/db/rs/target/release/libleanai_db.a（Rust 物件 + shim 物件）。
# 需要：cargo、cc、lean（找 lean.h）。只有連結使用 db 的執行檔時需要本產物。
#
# 注意 LIBSQLITE3_FLAGS="-DSQLITE_DISABLE_LFS"：Lean 自帶的 libc 沒有 fcntl64 等
# 64 位元變體，SQLite 的 LFS 支援在 Linux 上會造成連結錯誤
# （與 leansqlite 的已知問題相同，見其 README「SQLite Integration」一節）。
set -e
cd "$(dirname "$0")/rs"
export LIBSQLITE3_FLAGS="-DSQLITE_DISABLE_LFS"
cargo build --release --quiet
LEAN_INC="$(lean --print-prefix)/include"
mkdir -p build/rust
cc -c -fPIC -O2 -I"$LEAN_INC" ../c/leanai_db.c -o build/leanai_db.o
rm -rf build/rust/* target/release/libleanai_db.a
(cd build/rust && ar x ../../target/release/libleanai_db_rs.a)
ar rcs target/release/libleanai_db.a build/rust/*.o build/leanai_db.o
# Lake 不會追蹤這個靜態函式庫的變化：強制下次連結時重新產生使用 db 的執行檔
rm -f ../../../.lake/build/bin/dbtest ../../../.lake/build/bin/dbdemo
echo "built: rs/target/release/libleanai_db.a"
