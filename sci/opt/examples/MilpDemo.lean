import Opt

open Opt
open Opt.MILP

/-! sci/opt MILP（混合整數線性規劃）示範：對照 python-mip/CBC 範例
    （115a/alg/02-方法/15c-化約法/整數規劃/）——分支定界法 + 線性鬆弛。 -/

def fmt (v : Float) : String := (Float.round (v * 10000) / 10000).toString

def showVec (v : Array Float) : String :=
  "[" ++ String.intercalate ", " (v.toList.map fmt) ++ "]"

/-- 印出求解結果 -/
def showSol (name : String) (r : Except String MILP.Solution) : IO Unit := do
  match r with
  | .error e => IO.println s!"{name}：錯誤 {e}"
  | .ok sol =>
    IO.println s!"{name}：{sol.status}，目標值 = {fmt sol.value}，x = {showVec sol.x}（{sol.nodes} 節點）"

/-- 列舉排列 -/
partial def permsOf : List Nat → List (List Nat)
  | [] => [[]]
  | xs => xs.flatMap fun x => (permsOf (xs.erase x)).map (x :: ·)

def main : IO Unit := do
  IO.println "── 1. integerProgramming1（Wikipedia 整數規劃例）：max y ──"
  -- x, y 為整數且 ≥ 0；-x+y ≤ 1、3x+2y ≤ 12、2x+3y ≤ 12
  let ip1 : MILP.Problem := {
    nvars := 2
    obj := #[0, 1]
    constraints := #[
      ⟨#[-1, 1], "<=", 1⟩,
      ⟨#[3, 2], "<=", 12⟩,
      ⟨#[2, 3], "<=", 12⟩]
    vars := #[addInt, addInt]
  }
  showSol "ip1" (MILP.solve ip1)
  IO.println "（CBC 參考輸出：cost 2.0，x : 1.0，y : 2.0）"
  IO.println ""

  IO.println "── 2. integerProgramming2：max x+y+z（三整數變數）──"
  let ip2 : MILP.Problem := {
    nvars := 3
    obj := #[1, 1, 1]
    constraints := #[
      ⟨#[-1, 1, 1], "<=", 1⟩,
      ⟨#[3, 2, 5], "<=", 12⟩,
      ⟨#[2, 3, 1], "<=", 10⟩]
    vars := #[addInt, addInt, addInt]
  }
  showSol "ip2" (MILP.solve ip2)
  IO.println "（手算驗證：最優值 4，如 x=4 或 x=2,y=2）"
  IO.println ""

  IO.println "── 3. knapsack1（0/1 背包）：max Σp·x, Σw·x ≤ 47 ──"
  let p := #[10.0, 13.0, 18.0, 31.0, 7.0, 15.0]
  let w := #[11.0, 15.0, 20.0, 35.0, 10.0, 33.0]
  let knap : MILP.Problem := {
    nvars := 6
    obj := p
    constraints := #[⟨w, "<=", 47⟩]
    vars := (Array.range 6).map (fun _ => addBin)
  }
  showSol "knapsack" (MILP.solve knap)
  match MILP.solve knap with
  | .ok sol =>
    let picked := (Array.range 6).filterMap fun i =>
      if sol.x[i]! >= 0.99 then some i else none
    IO.println s!"selected items: {picked.toList}（應為 [0, 1, 2]，價值 41）"
  | .error e => IO.println s!"錯誤：{e}"
  IO.println ""

  IO.println "── 4. sat1（SAT 化約成 0/1 可行性）：x+y ≥ 1、x+z ≤ 1、x ≥ 1、y ≥ 1 ──"
  let sat : MILP.Problem := {
    nvars := 3
    obj := #[0, 0, 0]
    constraints := #[
      ⟨#[1, 1, 0], ">=", 1⟩,
      ⟨#[-1, 0, -1], ">=", -1⟩,
      ⟨#[1, 0, 0], ">=", 1⟩,
      ⟨#[0, 1, 0], ">=", 1⟩]
    vars := #[addBin, addBin, addBin]
  }
  showSol "sat" (MILP.solve sat)
  IO.println ""

  IO.println "── 5. queen1（n-Queens，n=6）：每行每列恰一、對角線至多一 ──"
  let n := 6
  let idx (i j : Nat) : Nat := i * n + j
  let mut qcons : Array LP.Constraint := #[]
  for i in [0:n] do
    let row := (Array.range (n * n)).map (fun v => if v / n == i then 1.0 else 0.0)
    qcons := qcons.push ⟨row, "=", 1⟩
  for j in [0:n] do
    let col := (Array.range (n * n)).map (fun v => if v % n == j then 1.0 else 0.0)
    qcons := qcons.push ⟨col, "=", 1⟩
  for k in [0:2 * n - 1] do
    -- 主對角線方向（i - j = k-(n-1)）至多一個
    let kk := (k: Int) - ((n - 1): Int)
    let row := (Array.range (n * n)).map fun v =>
      let i := v / n; let j := v % n
      if ((i: Int) - (j: Int)) == kk then 1.0 else 0.0
    qcons := qcons.push ⟨row, "<=", 1⟩
  for k in [1:2 * n - 2] do
    -- 反對角線方向（i + j = k）至多一個
    let row := (Array.range (n * n)).map fun v =>
      let i := v / n; let j := v % n
      if i + j == k then 1.0 else 0.0
    qcons := qcons.push ⟨row, "<=", 1⟩
  let queens : MILP.Problem := {
    nvars := n * n
    obj := Array.replicate (n * n) 0.0
    constraints := qcons
    vars := (Array.range (n * n)).map (fun _ => addBin)
  }
  showSol "queens" (MILP.solve queens (maxNodes := 4000))
  match MILP.solve queens (maxNodes := 4000) with
  | .ok sol =>
    for i in [0:n] do
      let mut line := ""
      for j in [0:n] do
        line := line ++ (if sol.x[idx i j]! >= 0.99 then "O " else ". ")
      IO.println line
    let ones := (Array.range (n * n)).filter (fun v => sol.x[v]! >= 0.99) |>.size
    IO.println s!"（皇后數 = {ones}，應為 {n}）"
  | .error e => IO.println s!"錯誤：{e}"
  IO.println ""

  IO.println "── 6. tsp1（MTZ 緊湊式，5 城市）：min 迴路距離 ──"
  -- 距離取自參考範例的前 5 城市（對稱矩陣）
  let dist : Array (Array Float) := #[
    #[0, 83, 81, 113, 52],
    #[83, 0, 161, 160, 39],
    #[81, 161, 0, 90, 125],
    #[113, 160, 90, 0, 123],
    #[52, 39, 125, 123, 0]]
  let nc := 5
  -- 變數：x[i][j]（i≠j，binary，idx = i*nc+j）＋ y[i]（連續，idx = nc*nc+i）
  let nv := nc * nc + nc
  let xIdx (i j : Nat) : Nat := i * nc + j
  let yIdx (i : Nat) : Nat := nc * nc + i
  let mut vars : Array MILP.VarSpec := (Array.range nv).map (fun _ => addCont)
  for i in [0:nc] do
    for j in [0:nc] do
      if i != j then vars := vars.set! (xIdx i j) addBin
  let mut tspCons : Array LP.Constraint := #[]
  for i in [0:nc] do
    -- x[i][i] = 0
    let diag := (Array.range nv).map (fun v => if v == xIdx i i then 1.0 else 0.0)
    tspCons := tspCons.push ⟨diag, "=", 0⟩
    -- 每城市恰離開一次
    let leave := (Array.range nv).map (fun v =>
      if v < nc * nc && v / nc == i && v % nc != i then 1.0 else 0.0)
    tspCons := tspCons.push ⟨leave, "=", 1⟩
    -- 每城市恰進入一次
    let enter := (Array.range nv).map (fun v =>
      if v < nc * nc && v % nc == i && v / nc != i then 1.0 else 0.0)
    tspCons := tspCons.push ⟨enter, "=", 1⟩
  -- MTZ 消除子迴圈：y[i] - y[j] - (n+1)·x[i][j] ≥ -n（i,j ≥ 1, i≠j）
  for i in [1:nc] do
    for j in [1:nc] do
      if i != j then
        let row := (Array.range nv).map (fun v =>
          if v == yIdx i then 1.0
          else if v == yIdx j then -1.0
          else if v == xIdx i j then -(nc.toFloat + 1.0)
          else 0.0)
        tspCons := tspCons.push ⟨row, ">=", -(nc.toFloat)⟩
  let tspObj := (Array.range nv).map fun v =>
    let i := v / nc; let j := v % nc
    if v < nc * nc && i != j then -(dist[i]![j]!) else 0.0
  let tsp : MILP.Problem := {
    nvars := nv
    obj := tspObj
    constraints := tspCons
    vars
  }
  showSol "tsp" (MILP.solve tsp (maxNodes := 4000))
  match MILP.solve tsp (maxNodes := 4000) with
  | .ok sol =>
    -- 由 x[i][j] 重組路徑
    let mut route := [0]
    let mut cur := 0
    for _ in [0:nc] do
      match (Array.range nc).find? (fun j => j != cur && sol.x[xIdx cur j]! >= 0.99) with
      | some j => route := route ++ [j]; cur := j
      | none => break
    -- 暴力法對照：列舉 12 條迴路
    let mut best := 1.0e18
    for pm in permsOf [1, 2, 3, 4] do
      let ta := ((0 :: pm) ++ [0]).toArray
      let d := (List.range (ta.size - 1)).foldl (fun acc k =>
        acc + dist[ta[k]!]![ta[k + 1]!]!) 0.0
      if d < best then best := d
    IO.println s!"route: {route}，距離 = {fmt (-sol.value)}，暴力法對照 = {fmt best}（應相同）"
  | .error e => IO.println s!"錯誤：{e}"
  IO.println ""

  IO.println "── 7. pack2d1（二維層裝箱，8 物、寬 10）：min 層高總和 ──"
  let wid := #[4.0, 3.0, 5.0, 2.0, 1.0, 4.0, 7.0, 3.0]
  let hgt := #[2.0, 4.0, 1.0, 5.0, 6.0, 3.0, 5.0, 4.0]
  let nn := 8
  let W := 10.0
  -- S[i] = 可與 i 同層的物品（h[j] ≤ h[i]），必含 i 本身
  let S := (Array.range nn).map fun i =>
    (Array.range nn).filter (fun j => hgt[j]! <= hgt[i]!)
  -- 變數 x[i][j]（j ∈ S[i]）壓縮編號；x[i][i] 為「i 是否自成一層的代表」
  let totalVars := (S.map (·.size)).foldl (· + ·) 0
  let mut varOf : Array (Array Nat) := Array.replicate nn #[]
  let mut obj2 : Array Float := Array.replicate totalVars 0.0
  let mut cnt := 0
  for i in [0:nn] do
    let mut row : Array Nat := #[]
    for j in S[i]! do
      row := row.push cnt
      if j == i then obj2 := obj2.set! cnt (-(hgt[i]!))
      cnt := cnt + 1
    varOf := varOf.set! i row
  let selfVar (i : Nat) : Nat :=
    (varOf[i]!)[(S[i]!).idxOf i]!
  let mut vars2 : Array MILP.VarSpec := (Array.range totalVars).map (fun _ => addBin)
  let mut p2cons : Array LP.Constraint := #[]
  -- 每個物品都屬於某層：Σ_{j: h[j] ≥ h[i]} x[j][i] == 1
  for i in [0:nn] do
    let mut row := Array.replicate totalVars 0.0
    for j in [0:nn] do
      if hgt[j]! >= hgt[i]! then
        let v := (varOf[j]!)[(S[j]!).idxOf i]!
        row := row.set! v 1.0
    p2cons := p2cons.push ⟨row, "=", 1⟩
  -- 層寬限制：Σ_{j ∈ S[i], j≠i} w[j]·x[i][j] − (W−w[i])·x[i][i] ≤ 0
  for i in [0:nn] do
    let mut row := Array.replicate totalVars 0.0
    for j in S[i]! do
      if j != i then
        row := row.set! ((varOf[i]!)[(S[i]!).idxOf j]!) (wid[j]!)
    row := row.set! (selfVar i) (-(W - wid[i]!))
    p2cons := p2cons.push ⟨row, "<=", 0⟩
  let pack : MILP.Problem := {
    nvars := totalVars
    obj := obj2
    constraints := p2cons
    vars := vars2
  }
  showSol "pack2d" (MILP.solve pack (maxNodes := 6000))
  match MILP.solve pack (maxNodes := 6000) with
  | .ok sol =>
    let levels := (Array.range nn).filter (fun i => sol.x[selfVar i]! >= 0.99)
    for i in levels do
      let mates := (S[i]!).filterMap (fun j =>
        if j != i && sol.x[(varOf[i]!)[(S[i]!).idxOf j]!]! >= 0.99 then some j else none)
      IO.println s!"Items grouped with {i} : {mates.toList}"
    IO.println s!"（參考輸出：最優層高總和 12）"
  | .error e => IO.println s!"錯誤：{e}"
