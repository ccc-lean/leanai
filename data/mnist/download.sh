#!/bin/sh
# 下載 MNIST IDX 資料檔到本目錄（data/mnist/）。
# 資料檔不進 git（.gitignore 忽略）；clone 後執行一次即可：
#   sh data/mnist/download.sh
# 冪等：已存在的檔案跳過。來源為公開鏡像（AWS S3 為主、cvdf-datasets 備援；
# 兩者皆已驗證與原 repo 內 IDX 檔位元一致。注意 tf-keras-datasets 桶的同名檔
# 內容並非標準 MNIST，勿用），
# 下載 .gz 後解壓成未壓縮的 IDX 檔。
set -eu
cd "$(dirname "$0")"

FILES="train-images-idx3-ubyte train-labels-idx1-ubyte t10k-images-idx3-ubyte t10k-labels-idx1-ubyte"
BASE1="https://ossci-datasets.s3.amazonaws.com/mnist"
BASE2="https://storage.googleapis.com/cvdf-datasets/mnist"

for f in $FILES; do
  if [ -f "$f" ]; then
    echo "skip $f (exists)"
    continue
  fi
  echo "download $f.gz"
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 -o "$f.gz" "$BASE1/$f.gz" || curl -fL --retry 3 -o "$f.gz" "$BASE2/$f.gz"
  elif command -v wget >/dev/null 2>&1; then
    wget -O "$f.gz" "$BASE1/$f.gz" || wget -O "$f.gz" "$BASE2/$f.gz"
  else
    echo "error: need curl or wget" >&2
    exit 1
  fi
  gunzip -f "$f.gz"
  echo "done $f"
done
echo "MNIST ready in $(pwd)"
