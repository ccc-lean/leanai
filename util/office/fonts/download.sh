#!/bin/sh
# 下載 Noto Sans TC（glyf 型 TrueType，SIL OFL 1.1 授權）供 PDF 中文嵌入。
# 注意：google/fonts 版為 variable font，嵌入時用預設 instance（字重偏細）；
# 若有靜態 Regular/Bold TTF，可直接以 Doc.setFontFile 指定該路徑。
# 字型檔不進 git（見根目錄 .gitignore 的 util/office/fonts/*.ttf）。
set -e
cd "$(dirname "$0")"
URL="https://github.com/google/fonts/raw/main/ofl/notosanstc/NotoSansTC%5Bwght%5D.ttf"
echo "下載 Noto Sans TC -> $(pwd)/NotoSansTC.ttf"
curl -L -o NotoSansTC.ttf "$URL"
ls -la NotoSansTC.ttf
echo "授權：SIL Open Font License 1.1（https://openfontlicense.org/）"
