/-! 線性規劃（兩階段單形法）。

解決如下形式的問題：

  最大化 `obj·x`
  滿足 `A₁x ≤ b₁`、`A₂x ≥ b₂`、`A₃x = b₃`，且 `x ≥ 0`

先將約束標準化（右端非負），加入鬆弛／剩餘／人工變數，再以兩階段單形法求解：
第一階段最小化人工變數之和以判定可行性，第二階段在可行基底上極大化目標。
轉軸規則採 Bland 法則（選最小索引的負縮減成本行），可避免循環。 -/

namespace Opt
namespace LP

/-- 一條線性約束：`coeff·x op rhs`，`op` 為 "<="、">=" 或 "="。 -/
structure Constraint where
  coeff : Array Float
  op : String
  rhs : Float
  deriving Inhabited

/-- 線性規劃問題：在 `constraints` 與 `x ≥ 0` 之下最大化 `obj·x`。 -/
structure Problem where
  nvars : Nat
  obj : Array Float          -- 目標係數 c（最大化）
  constraints : Array Constraint

/-- 求解狀態。 -/
inductive Status where
  | optimal    -- 找到最優解
  | infeasible -- 無可行解
  | unbounded  -- 目標函數在可行域上無上界
  deriving BEq, Repr

/-- 狀態的中文名稱。 -/
def Status.toString : Status → String
  | .optimal => "最優解"
  | .infeasible => "不可行"
  | .unbounded => "無界"

instance : ToString Status := ⟨Status.toString⟩

/-- 求解結果。 -/
structure Solution where
  status : Status
  x : Array Float   -- 最優解（不可行／無界時為全零）
  value : Float     -- 目標值
  message : String

/-- 對 tableau 執行轉軸：以第 `r` 列（0 為成本列，約束列自 1 起）與第 `j` 行為主軸。 -/
def pivotAt (t : Array (Array Float)) (r j : Nat) : Array (Array Float) :=
  let rowR := t[r]!.map (· / t[r]![j]!)
  let t := t.set! r rowR
  (Array.range t.size).foldl (fun acc i =>
    if i == r then acc
    else
      let f := acc[i]![j]!
      acc.set! i ((acc[i]!.zip rowR).map fun p => p.1 - p.2 * f)) t

/-- 單形法主迴圈（Bland 法則）：反覆選入行、以比率測試選出列並轉軸，
    直到所有縮減成本非負（最優）或入選行無正係數（無界）。 -/
def simplexLoop (t0 : Array (Array Float)) (basis0 : Array Nat)
    (eps : Float := 1.0e-9) (maxIter : Nat := 10000) :
    Status × Array (Array Float) × Array Nat :=
  Id.run do
    let mut t := t0
    let mut basis := basis0
    let mut status := Status.optimal
    let ncols := t[0]!.size - 1  -- 不含右端行的行數
    for _ in [0:maxIter] do
      -- Bland 法則：取最小索引且縮減成本為負的行
      let mut enter := ncols
      for j in [0:ncols] do
        if t[0]![j]! < -eps then
          enter := j
          break
      if enter == ncols then
        break  -- 最優
      -- 比率測試：取最小比值者離開；平手時取基底變數索引最小者
      let mut leave := none
      let mut bestRatio := 0.0
      for i in [1:t.size] do
        let a := t[i]![enter]!
        if a > eps then
          let ratio := t[i]![ncols]! / a
          if leave.isNone then
            leave := some i
            bestRatio := ratio
          else if ratio < bestRatio - eps
              || (Float.abs (ratio - bestRatio) <= eps && basis[i - 1]! < basis[leave.get! - 1]!) then
            leave := some i
            bestRatio := ratio
      if leave.isNone then
        status := Status.unbounded
        break
      let r := leave.get!
      t := pivotAt t r enter
      basis := basis.set! (r - 1) enter
    return (status, t, basis)

/-- 以兩階段單形法解線性規劃。 -/
def solve (p : Problem) : Except String Solution := do
  unless p.obj.size == p.nvars do
    throw s!"solve: obj 長度 {p.obj.size} 與 nvars {p.nvars} 不符"
  for c in p.constraints do
    unless c.coeff.size == p.nvars do
      throw s!"solve: 約束係數長度 {c.coeff.size} 與 nvars {p.nvars} 不符"
    unless c.op == "<=" || c.op == ">=" || c.op == "=" do
      throw s!"solve: 未知的約束關係 {c.op}（可選 <= / >= / =）"
  -- 標準化：右端改為非負（必要時整列變號、關係翻轉）
  let cons := p.constraints.map fun c =>
    if c.rhs < 0 then
      { coeff := c.coeff.map (· * -1.0)
        op := match c.op with | "<=" => ">=" | ">=" => "<=" | o => o
        rhs := -c.rhs }
    else c
  let m := cons.size
  -- 統計鬆弛／剩餘變數與人工變數的數量
  let mut nSlack := 0
  let mut nArt := 0
  for c in cons do
    if c.op == "<=" then nSlack := nSlack + 1
    else if c.op == ">=" then nSlack := nSlack + 1; nArt := nArt + 1
    else nArt := nArt + 1
  let nStruct := p.nvars + nSlack
  let ncols := nStruct + nArt + 1
  -- 建立初始 tableau：行序為 [結構變數 | 鬆弛/剩餘 | 人工 | 右端]
  let mut slackCol := p.nvars
  let mut artCol := nStruct
  let mut t : Array (Array Float) := Array.replicate (m + 1) (Array.replicate ncols 0.0)
  let mut basis : Array Nat := Array.replicate m 0
  for i in [0:m] do
    let c := cons[i]!
    let mut row := Array.replicate ncols 0.0
    for j in [0:p.nvars] do
      row := row.set! j c.coeff[j]!
    row := row.set! (ncols - 1) c.rhs
    if c.op == "<=" then
      row := row.set! slackCol 1.0
      basis := basis.set! i slackCol
      slackCol := slackCol + 1
    else if c.op == ">=" then
      row := row.set! slackCol (-1.0)
      row := row.set! artCol 1.0
      basis := basis.set! i artCol
      slackCol := slackCol + 1
      artCol := artCol + 1
    else
      row := row.set! artCol 1.0
      basis := basis.set! i artCol
      artCol := artCol + 1
    t := t.set! (i + 1) row
  -- ── 第一階段：最小化人工變數之和 ──
  if nArt > 0 then
    let mut row0 : Array Float := Array.replicate ncols 0.0
    for k in [0:nArt] do
      row0 := row0.set! (nStruct + k) 1.0
    let t1 := t.set! 0 row0
    let t1 := (Array.range m).foldl (fun acc i =>
      if basis[i]! >= nStruct then
        acc.set! 0 ((acc[0]!.zip acc[i + 1]!).map fun q => q.1 - q.2)
      else acc) t1
    let (st, t2, basis2) := simplexLoop t1 basis
    unless st == Status.optimal do
      throw "solve: 第一階段單形法異常（階段目標有下界，不應無界）"
    let w := -t2[0]![ncols - 1]!
    if w > 1.0e-7 then
      let sol : Solution :=
        { status := .infeasible, x := Array.replicate p.nvars 0.0, value := 0.0,
          message := s!"第一階段最小人工變數和 = {w} > 0，問題不可行" }
      return sol
    -- 採用第一階段結束時的 tableau 與基底
    t := t2
    basis := basis2
    -- 驅離仍為基本的人工變數；無法驅離者該列冗餘，予以刪除
    let mut dropRows : Array Nat := #[]
    for i in [0:m] do
      if basis[i]! >= nStruct then
        let mut found := false
        for j in [0:nStruct] do
          if !found && Float.abs (t[i + 1]![j]!) > 1.0e-7 then
            t := pivotAt t (i + 1) j
            basis := basis.set! i j
            found := true
        unless found do
          dropRows := dropRows.push i
    -- 重建 tableau：刪除冗餘列、移除人工變數行，補上空成本列
    let mut kept : Array (Array Float) := #[Array.replicate (nStruct + 1) 0.0]
    let mut keptBasis : Array Nat := #[]
    for i in [0:m] do
      unless dropRows.contains i do
        let row := t[i + 1]!
        kept := kept.push (row.extract 0 nStruct ++ #[row[ncols - 1]!])
        keptBasis := keptBasis.push basis[i]!
    t := kept
    basis := keptBasis
  -- ── 第二階段：最小化 -obj（即最大化 obj）──
  let ncols2 := t[0]!.size
  let mut row0 : Array Float := Array.replicate ncols2 0.0
  for j in [0:p.nvars] do
    row0 := row0.set! j (-p.obj[j]!)
  let mut t4 := t.set! 0 row0
  for i in [0:basis.size] do
    let f := t4[0]![basis[i]!]!
    if Float.abs f > 1.0e-12 then
      t4 := t4.set! 0 ((t4[0]!.zip t4[i + 1]!).map fun q => q.1 - q.2 * f)
  let (st, t5, basis5) := simplexLoop t4 basis
  if st == Status.unbounded then
    let sol : Solution :=
      { status := .unbounded, x := Array.replicate p.nvars 0.0, value := 0.0,
        message := "目標函數在可行域上無上界" }
    return sol
  -- 由基底讀出最優解（夾掉數值誤差的微小負值）
  let mut x : Array Float := Array.replicate p.nvars 0.0
  for i in [0:basis5.size] do
    let b := basis5[i]!
    if b < p.nvars then
      let v := t5[i + 1]![t5[i + 1]!.size - 1]!
      x := x.set! b (if v < 0.0 && v > -1.0e-9 then 0.0 else v)
  let value := (Array.range p.nvars).foldl (fun acc j => acc + p.obj[j]! * x[j]!) 0.0
  return { status := .optimal, x, value, message := "找到最優解" }

end LP
end Opt
