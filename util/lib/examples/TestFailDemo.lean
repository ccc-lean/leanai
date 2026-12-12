import Lib.Test

/-! ⚠️ 本檔案**故意編譯失敗**，示範編譯期測試失敗時的錯誤訊息。
    不要 import 它，也不要把它加進任何建置目標。

    手動驗證：`lake env lean lib/examples/TestFailDemo.lean`
    預期 exit code 非 0，並印出三個 FAIL 錯誤（Lean 會繼續
    elaborating 後續指令，所以三個失敗一次全部列出）。 -/

open Lib.Test

#test "故意失敗：等式" (expectEq (1 + 1) 3)

#test "故意失敗：浮點近似" (expectApprox (Float.sqrt 2.0) 1.5)

#testCases "故意失敗：參數化" [
  ("通過的案例", expectEq 1 1),
  ("失敗的案例", expectTrue (1 > 2))
]

#test "這個會通過（證明失敗後仍繼續）" (expectEq 2 2)
