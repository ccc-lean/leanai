#!/bin/sh
# 建置 ffmpeg 套件的原生部分：libav C shim。
# 需要：cc、pkg-config、libav 套件（macOS: brew install ffmpeg / Ubuntu: libavformat-dev 等）。
set -e
cd "$(dirname "$0")"
mkdir -p build

CFLAGS="$(pkg-config --cflags libavformat libavcodec libswscale libswresample libavfilter libavutil)"
LEAN_INC="$(lean --print-prefix)/include"
cc -c -fPIC -O2 -I"$LEAN_INC" $CFLAGS c/leanai_ffmpeg_shim.c -o build/leanai_ffmpeg_shim.o
echo "built: build/leanai_ffmpeg_shim.o"
echo "link flags:"
pkg-config --libs libavformat libavcodec libswscale libswresample libavfilter libavutil
