import Lib.Test

/-! Lib.Test 框架自我示範：本檔案能編譯通過，即所有編譯期測試通過。
    失敗路徑用 `#guard_msgs` 鎖定錯誤訊息（訊息變了編譯就會失敗）。
    執行：`lake env lean lib/tests/TestCheck.lean`（需 Lib.Test olean 在 LEAN_PATH）。 -/

open Lib.Test

-- 基本斷言
#test "expectEq 通過" (expectEq (1 + 1) 2)
#test "expectNe" (expectNe "a" "b")
#test "expectTrue / expectFalse" (all [expectTrue (2 > 1), expectFalse (2 < 1)])
#test "Bool 述詞直接用" (3 * 3 == 9)
#test "Except String Unit 述詞" ((.ok () : Except String Unit))
#test "expectProp" (expectProp (∀ n : Nat, n < 3 → n ≤ 2))
#test (expectEq [1, 2, 3].length 3)  -- 名稱可省略

-- Float：evalExpr 求值，sqrt/exp/log 等 extern 函數可用
#test "expectApprox sqrt" (expectApprox (Float.sqrt 2.0) 1.4142135623730951 1e-12)
#test "expectApprox exp/log" (expectApprox (Float.log (Float.exp 1.5)) 1.5 1e-12)

-- Except 斷言
def parseNat (s : String) : Except String Nat :=
  match s.toNat? with
  | some n => .ok n
  | none => .error s!"not a number: {s}"

#test "expectOk" (expectOk (parseNat "42") fun n => expectEq n 42)
#test "expectError" (expectError (parseNat "x"))
#test "expectErrorWhere" (expectErrorWhere (parseNat "x") fun e => e.startsWith "not a number")

-- 參數化案例
#testCases "平方數" [
  ("0²", expectEq (0 * 0) 0),
  ("3²", expectEq (3 * 3) 9),
  ("10²", expectEq (10 * 10) 100),
  ("(-5)²", expectEq ((-5) * (-5)) 25)
]

-- 性質測試：種子固定，可重現
#test "性質：串列 reverse 兩次還原"
  (forAll (genList (genNat 100) 20) 200 42 fun xs => expectEq xs.reverse.reverse xs)
#test "性質：Int 加法交換律"
  (forAll (genInt (-1000) 1000) 200 7 fun a =>
    forAll (genInt (-1000) 1000) 5 8 fun b => expectEq (a + b) (b + a))
#test "性質：Float 夾擠"
  (forAll (genFloat (-1) 1) 100 99 fun x => expectTrue (Float.abs x ≤ 1))

/-! ### 失敗路徑：訊息被 #guard_msgs 鎖定 -/

/--
error: FAIL  示範失敗: expected 3, got 2
-/
#guard_msgs in
#test "示範失敗" (expectEq (1 + 1) 3)

/--
error: FAIL  示範 approx: expected 1.500000 ± 0.000001, got 1.414214 (diff 0.085786)
-/
#guard_msgs in
#test "示範 approx" (expectApprox (Float.sqrt 2.0) 1.5)

/--
error: 參數化示範: 2/3 cases failed
  FAIL  壞一: expected 2, got 1
  FAIL  壞二: expected true, got false
-/
#guard_msgs in
#testCases "參數化示範" [
  ("好", expectEq 1 1),
  ("壞一", expectEq 1 2),
  ("壞二", expectTrue false)
]

/--
error: FAIL  性質示範: counterexample at case 0 (seed 42): input 62: expected 63, got 62
-/
#guard_msgs in
#test "性質示範" (forAll (genNat 100) 10 42 fun n => expectEq n (n + 1))

#testSummary
