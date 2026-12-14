import CTL.Correct

/-!
# 測試：小模型上的 CTL 模型檢查

狀態 0,1,2,3；轉移 0→1，1→{2,0}，2→2，3→3；目標 goal = (s = 2)。
-/

namespace CTL

def succG (s : Fin 4) : List (Fin 4) :=
  if s = 0 then [1] else if s = 1 then [2, 0] else if s = 2 then [2] else [3]

def M : FinKS (Fin 4) :=
  { univ := [0, 1, 2, 3]
    hall := by decide
    succ := succG
    total := by decide }

def goal : Formula (Fin 4) := .atom (fun s => decide (s = 2))
def notGoal : Formula (Fin 4) := .not goal

-- EF goal = E[tt U goal]：狀態 0、1、2 可達 goal，狀態 3 不行
#guard sat M (.EU .tt goal) 0 == true
#guard sat M (.EU .tt goal) 1 == true
#guard sat M (.EU .tt goal) 2 == true
#guard sat M (.EU .tt goal) 3 == false

-- EX goal：只有狀態 1 能一步到 goal
#guard sat M (.EX goal) 0 == false
#guard sat M (.EX goal) 1 == true
#guard sat M (.EX goal) 2 == true
#guard sat M (.EX goal) 3 == false

-- EG ¬goal：狀態 0 ↔ 1 循環不經過 2；狀態 3 自迴圈；狀態 2 不行
#guard sat M (.EG notGoal) 0 == true
#guard sat M (.EG notGoal) 1 == true
#guard sat M (.EG notGoal) 2 == false
#guard sat M (.EG notGoal) 3 == true

-- 與語意一致（sat_iff 的實例）
example : sat M (.EU .tt goal) 0 = true ↔ Holds M (.EU .tt goal) 0 := sat_iff M _ 0

-- 公理依賴
#print axioms sat_iff

end CTL

def main : IO Unit := do
  IO.println "CTL 檢驗完成（#guard 已在載入時執行，無輸出即通過）"
