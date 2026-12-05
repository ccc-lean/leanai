#!/bin/sh
# 執行 Lean 端檢查，再與 SciPy 參考值比對。需要：rstat 目錄下可執行 lake，並安裝 scipy（pip install scipy）。
set -e
cd "$(dirname "$0")/.."
lake build
lake env lean --run tests/Check.lean > tests/lean_out.txt
python3 tests/reference.py tests/lean_out.txt
