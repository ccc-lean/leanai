import Lib.Test

/-! Lib.Test 使用示範（roadmap7 #13 編譯期測試）。

    本檔案沒有 `main`：測試在編譯時執行，編譯通過即測試通過。
    執行：`lake env lean lib/examples/TestDemo.lean`
    （需 Lib.Test olean 在 LEAN_PATH；接線後 `lake build Lib` 即可。）
    把任何期望值改錯再編譯，就會看到編譯錯誤指出哪個測試失敗。
    故意失敗的完整範例見同目錄 `TestFailDemo.lean`。 -/

open Lib.Test

/-- 示範用的純函數：費氏數列（尾遞迴）。 -/
def fib : Nat → Nat
  | 0 => 0
  | 1 => 1
  | n + 2 => fib (n + 1) + fib n

#test "fib(10) = 55" (expectEq (fib 10) 55)

#testCases "fib 小值表" [
  ("fib 0", expectEq (fib 0) 0),
  ("fib 1", expectEq (fib 1) 1),
  ("fib 2", expectEq (fib 2) 1),
  ("fib 7", expectEq (fib 7) 13)
]

#test "性質：fib 遞增（n ≥ 1）"
  (forAll (genNat 15) 100 1 fun n => expectTrue (fib (n + 1) ≥ fib n))

#test "浮點：黃金比例"
  (expectApprox ((1 + Float.sqrt 5.0) / 2) 1.618033988749895 1e-12)

-- 靜音示範：這行之後的 PASS 訊息不印（彙總仍印）
set_option lib.test.quiet true in
#test "靜音的測試" (expectEq 2 2)

#testSummary
