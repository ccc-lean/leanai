#!/bin/sh
# docsite 檢查：建置產生器、驗證 registry 與站台連結、頁數與搜尋索引、
# search.js 語法（有 node 時）。在儲存庫根目錄執行：sh doc/tools/check.sh
set -eu
cd "$(dirname "$0")/../.."

lake build docsite
./.lake/build/bin/docsite --check

pages=$(find doc/site -name '*.html' | wc -l | tr -d ' ')
echo "HTML 頁數：$pages"
[ "$pages" -ge 70 ] || { echo "錯誤：頁數異常（預期 >= 70）"; exit 1; }

python3 - <<'EOF'
import json
reg = json.load(open('doc/registry.json'))
assert len(reg['packages']) >= 30, reg
idx = json.load(open('doc/site/search-index.json'))
assert len(idx) >= 70, len(idx)
assert all(e['title'] and e['url'] for e in idx)
print(f"registry {len(reg['packages'])} 套件、搜尋索引 {len(idx)} 筆，OK")
EOF

if command -v node >/dev/null 2>&1; then
  node --check doc/site/assets/search.js
  node --check doc/site/assets/search-index.js
  echo "search.js / search-index.js 語法 OK"
fi

# 負面測試：registry 過期時 --check 必須失敗
cp doc/registry.json /tmp/registry-backup.json
python3 -c "
import json
r = json.load(open('doc/registry.json'))
r['packages'] = r['packages'][:-1]
json.dump(r, open('doc/registry.json', 'w'))"
if ./.lake/build/bin/docsite --check >/dev/null 2>&1; then
  cp /tmp/registry-backup.json doc/registry.json
  echo "錯誤：registry 過期未被 --check 抓到"
  exit 1
fi
cp /tmp/registry-backup.json doc/registry.json
echo "負面測試 OK：registry 過期會被 --check 抓到"
echo "全部檢查通過"
