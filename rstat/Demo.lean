import RStat

open RStat

/-- 顯示 t.test 的結果（錯誤時顯示錯誤訊息）。 -/
def showTest (r : Except String HTest) : IO Unit :=
  match r with
  | .ok h => IO.println h
  | .error msg => IO.println s!"錯誤：{msg}"

def before : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9]
def after  : Array Float := #[6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1]

-- 描述統計
#eval mean before
#eval sd before
#eval median before
#eval quantile before 0.25

-- 機率分佈
#eval pnorm 1.96
#eval qnorm 0.975
#eval pt 1.5 7
#eval qt 0.975 9

-- t 檢定，輸出格式與 R 相近
#eval showTest («t.test» before (some after))
#eval showTest («t.test» before (some after) (varEqual := true))
#eval showTest («t.test» before (mu := 5.5))
#eval showTest («t.test» before (some after) (paired := true))
#eval showTest («t.test» before (some after) (alternative := .less))
