#!/bin/sh
# 建置 leanai-gui 的原生部分：Rust（Tauri）靜態函式庫 + Lean FFI 薄包裝（C）。
# 需要：cargo、cc、ar、lean（用來找到 lean.h），Linux 另需 WebKitGTK 開發套件。
set -e
cd "$(dirname "$0")"
cargo build --release --quiet
LEAN_INC="$(lean --print-prefix)/include"
mkdir -p build
cc -c -fPIC -O2 -I"$LEAN_INC" c/leanai_gui_shim.c -o build/leanai_gui_shim.o
rm -f build/libleanai_gui_shim.a
ar rcs build/libleanai_gui_shim.a build/leanai_gui_shim.o
if [ "$(uname)" = "Darwin" ]; then
  # 產生 lean_run_main 已降為 local 的 libleanrt.a 副本，供 lakefile 連結用（見 patch_leanrt.py）
  python3 c/patch_leanrt.py "$(lean --print-prefix)" build/leanrt-patched
fi
echo "built: native/target/release/libleanai_gui_native.a, native/build/libleanai_gui_shim.a"
