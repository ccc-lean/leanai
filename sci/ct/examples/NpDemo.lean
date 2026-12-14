import Ct

open Ct

/-! sci/ct NP-完全問題框架示範：SAT、0/1 整數規劃、頂點覆蓋、子集合和、
    圖 3-著色、TSP（判定版），以及 SAT ≤p 整數規劃、子集合和 ≤p 整數規劃。 -/

def showBits (bits : Array Bool) : String :=
  String.join (bits.toList.map fun b => if b then "1" else "0")

def showCols (col : Array Nat) : String :=
  String.intercalate "," (col.toList.map toString)

/-- 印出問題的暴力搜尋結果。 -/
def showSolved {I W : Type} [ToString W] (name : String) (p : NPProblem I W) (x : I) : IO Unit := do
  match p.solve x with
  | some w => IO.println s!"{name}：yes，見證 = {w}"
  | none => IO.println s!"{name}：no（無可行見證）"

def main : IO Unit := do
  IO.println "── 1. SAT（CNF 可滿足性；Cook–Levin：NP-完全的源頭）──"
  -- f = (x0 ∨ x1) ∧ (¬x0 ∨ x2)
  let fSat : CNF := [[(0, false), (1, false)], [(0, true), (2, false)]]
  -- fUnsat = (x0) ∧ (¬x0)
  let fUnsat : CNF := [[(0, false)], [(0, true)]]
  showSolved "SAT 可滿足實例" SAT fSat
  showSolved "SAT 不可滿足實例" SAT fUnsat
  IO.println ""

  IO.println "── 2. SAT ≤p 0/1 整數規劃（Karp 1972）──"
  let ilp : ILP := satToILP fSat
  IO.println s!"映射後的約束：{ilp.constraints}"
  showSolved "ILP（由 SAT 映射）" ILP0 ilp
  showSolved "ILP（由不可滿足 SAT 映射）" ILP0 (satToILP fUnsat)
  -- 在多個實例上抽查歸約保持 yes/no
  let sample : List CNF := [fSat, fUnsat, [[(0, false), (1, false)], [(0, true), (1, true)]],
    [[(0, false)], [(1, false)], [(0, true), (1, true)]]]
  IO.println s!"歸約抽查（4 個實例皆保持 yes/no）：{satToILPRed.check sample}"
  IO.println ""

  IO.println "── 3. 子集合和 ≤p 0/1 整數規劃（附 preserves 證明）──"
  let ss : SubsetSumInstance := ⟨#[3, 34, 4, 12, 5, 2], 9⟩
  let ssNo : SubsetSumInstance := ⟨#[3, 34, 4, 12, 5, 2], 1000⟩
  showSolved "子集合和（目標 9）" SubsetSum ss
  showSolved "ILP（由子集合和映射）" ILP0 (subsetSumRed.map ss)
  showSolved "子集合和（目標 1000）" SubsetSum ssNo
  IO.println s!"歸約抽查：{subsetSumRed.toPolyRed.check [ss, ssNo]}"
  IO.println ""

  IO.println "── 4. 頂點覆蓋（3-SAT ≤p 頂點覆蓋，Karp 1972）──"
  -- 路徑圖 0-1-2-3：最小覆蓋 {1, 2}
  let vcYes : VCInstance := ⟨4, [(0, 1), (1, 2), (2, 3)], 2⟩
  let vcNo : VCInstance := ⟨4, [(0, 1), (1, 2), (2, 3)], 1⟩
  showSolved "頂點覆蓋（k=2）" VC vcYes
  showSolved "頂點覆蓋（k=1）" VC vcNo
  IO.println ""

  IO.println "── 5. 子集合和（直接暴力搜尋）──"
  showSolved "子集合和" SubsetSum ss
  match SubsetSum.solve ss with
  | some w =>
    let picked := (Array.range w.size).filterMap fun i =>
      if w[i]! then some s!"{ss.nums[i]!}" else none
    let expr := String.intercalate " + " picked.toList
    IO.println s!"  選取 {expr} = {ss.target}"
  | none => pure ()
  IO.println ""

  IO.println "── 6. 圖 3-著色（3-SAT ≤p 3-著色，Garey–Johnson–Stockmeyer 1976）──"
  -- 三角形可 3-著色；K4 不可
  let tri : ColorInstance := ⟨3, [(0, 1), (1, 2), (0, 2)]⟩
  let k4 : ColorInstance := ⟨4, [(0, 1), (0, 2), (0, 3), (1, 2), (1, 3), (2, 3)]⟩
  showSolved "3-著色（三角形）" Colors3 tri
  match Colors3.solve tri with
  | some col => IO.println s!"  著色 = [{showCols col}]"
  | none => pure ()
  showSolved "3-著色（K4）" Colors3 k4
  IO.println ""

  IO.println "── 7. TSP 判定版（漢密爾頓迴路 ≤p TSP，Karp 1972）──"
  let dist : Array (Array Int) :=
    #[#[0, 10, 15, 20], #[10, 0, 35, 25], #[15, 35, 0, 30], #[20, 25, 30, 0]]
  let tspYes : TSPInstance := ⟨dist, 80⟩   -- 最優巡迴 0-1-3-2-0 = 80
  let tspNo : TSPInstance := ⟨dist, 79⟩
  showSolved "TSP（bound = 80）" TSP tspYes
  match TSP.solve tspYes with
  | some tour => IO.println s!"  巡迴 = {tour.toList}，長度 = {tourLength tspYes tour}"
  | none => pure ()
  showSolved "TSP（bound = 79）" TSP tspNo
  IO.println ""

  IO.println "── 8. NP-完全歸約目錄（本框架內建）──"
  let ilpEntry : NPCompleteEntry ILP0 SAT :=
    ⟨satToILPRed, "Karp (1972)：每字句 (l₁∨…∨lₖ) 對應線性約束「真文字個數 ≥ 1」。"⟩
  IO.println s!"  ILP0 ← SAT：{ilpEntry.note}"
  IO.println "  SAT ← （Cook–Levin 1971：NP-完全的源頭，圖靈機計算軌跡可編碼為 CNF）"
  IO.println "  頂點覆蓋 ← 3-SAT（Karp 1972：變數→變數邊、字句→子句三角）"
  IO.println "  子集合和 ← 精確覆蓋（Karp 1972）；本框架另附 ≤p 0/1 ILP 的完整證明"
  IO.println "  3-著色 ← 3-SAT（Garey–Johnson–Stockmeyer 1976）"
  IO.println "  TSP 判定版 ← 漢密爾頓迴路（Karp 1972：原邊距離 1、補邊距離 2、bound = n）"
