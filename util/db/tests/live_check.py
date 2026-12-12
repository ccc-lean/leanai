#!/usr/bin/env python3
"""Live 驗證：執行 OrmLiveGen.lean 產生的 SQL+參數於真實 SQLite 並斷言。

用法：
  lake env lean --run util/db/tests/OrmLiveGen.lean | python3 util/db/tests/live_check.py

在無 cargo 的環境驗證 ORM builder/migration 的 SQL 可執行性與語意；
Conn FFI 連結層不在此驗證範圍。
"""
import json
import sqlite3
import sys

EXPECTED = {
    "join_query": [("小王", 2)],
    "adult_query": [("小王", 30)],
    "count_users": [(2,)],
    "age_of_wang": [(31,)],
    "versions": [(1,)],
    "posts_gone": [(0,)],
}
EXPECTED_ROWCOUNT = {"insert_users": 3, "insert_posts": 3,
                     "update_user": 1, "delete_minor": 1}


def main() -> int:
    conn = sqlite3.connect(":memory:")
    conn.execute("PRAGMA foreign_keys = ON")
    failed = 0
    total = 0
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        item = json.loads(line)
        label, sql, params = item["label"], item["sql"], item["params"]
        cur = conn.execute(sql, params)
        rows = cur.fetchall()
        if label in EXPECTED:
            total += 1
            ok = rows == EXPECTED[label]
            print(f"{'PASS' if ok else 'FAIL'} {label}: {rows}")
            failed += 0 if ok else 1
        if label in EXPECTED_ROWCOUNT:
            total += 1
            ok = cur.rowcount == EXPECTED_ROWCOUNT[label]
            print(f"{'PASS' if ok else 'FAIL'} {label} rowcount={cur.rowcount}")
            failed += 0 if ok else 1
    conn.commit()
    print(f"{total - failed}/{total} PASS (live sqlite3 {sqlite3.sqlite_version})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
