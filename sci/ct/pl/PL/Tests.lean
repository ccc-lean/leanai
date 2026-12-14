import PL

/-!
# 測試與公理檢查
-/

namespace PL

-- 型別推演（infer）在具體項上的結果
#guard infer [] idU == some (Ty.arr Ty.unit Ty.unit)
#guard infer [] (Tm.app idU Tm.unit) == some Ty.unit
#guard infer [] (Tm.app Tm.unit Tm.unit) == none                 -- unit 不是函式
#guard infer [] (Tm.lam (Ty.arr Ty.unit Ty.unit) (Tm.app (Tm.var 0) Tm.unit))
        == some (Ty.arr (Ty.arr Ty.unit Ty.unit) Ty.unit)
#guard infer [] (Tm.var 0) == none                               -- 自由變數

-- 幾步求值的型別保持（由 preservation 保證）：
-- (λx:unit. (λy:unit. y) x) () ⟶ (λy:unit. y) ()
def twoStep : Tm := Tm.app (Tm.lam Ty.unit (Tm.app (Tm.lam Ty.unit (Tm.var 0)) (Tm.var 0))) Tm.unit

theorem twoStep_typed : HasTy [] twoStep Ty.unit :=
  HasTy.app (HasTy.lam (HasTy.app (HasTy.lam (HasTy.var rfl)) (HasTy.var rfl))) HasTy.unit

theorem twoStep_one_step : Step twoStep (Tm.app (Tm.lam Ty.unit (Tm.var 0)) Tm.unit) :=
  Step.beta _ _ _ Value.unit

-- 保持性：歸約後型別仍是 unit
example : HasTy [] (Tm.app (Tm.lam Ty.unit (Tm.var 0)) Tm.unit) Ty.unit :=
  preservation twoStep_one_step twoStep_typed

#print axioms progress
#print axioms preservation
#print axioms infer_sound
#print axioms infer_complete
#print axioms safety_of_invariant
#print axioms mutex_safe

end PL

def main : IO Unit := do
  IO.println "PL 檢驗完成（#guard 已在載入時執行，無輸出即通過）"
