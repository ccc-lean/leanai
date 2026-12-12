#!/bin/sh
# 執行 rplot 的結構性測試（不需要 Python）。在 sci/rplot/ 目錄下執行。
set -e
cd "$(dirname "$0")/.."
lake build
lake env lean --run tests/Check.lean
