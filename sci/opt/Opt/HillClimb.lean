import Opt.Random

/-! 爬山演算法：離散狀態版本（鄰居由使用者定義）與連續向量版本（常態隨機步長）、
    以及隨機重新啟動（random restart）版本，用來逃離區域最優。 -/

namespace Opt

/-- 爬山法結果。 -/
structure ClimbResult (α : Type) where
  state : α      -- 最佳解
  score : Float  -- 分數（越大越好）
  steps : Nat    -- 成功改進的步數

/-- 離散狀態爬山法（求最大值）：每步評估所有鄰居，移到分數最高者；
    沒有更高分的鄰居（區域最優）或達 `maxSteps` 時停止。 -/
def hillClimb {α : Type} (neighbors : α → Array α) (score : α → Float)
    (start : α) (maxSteps : Nat := 1000) : ClimbResult α :=
  Id.run do
    let mut cur := start
    let mut s := score start
    let mut k := 0
    while k < maxSteps do
      let best := (neighbors cur).foldl (fun acc n =>
        let sc := score n
        if sc > acc.2 then (n, sc) else acc) (cur, s)
      if best.2 > s then
        cur := best.1
        s := best.2
        k := k + 1
      else
        break
    return ⟨cur, s, k⟩

/-- 連續向量爬山法（求最大值）：以常態隨機步長產生候選；
    連續 `tries` 次都無法改進即視為收斂。回傳結果與終態亂數產生器。 -/
def hillClimbCont (score : Array Float → Float) (start : Array Float) (rng : Lib.Rng)
    (step : Float := 0.1) (maxSteps : Nat := 1000) (tries : Nat := 20) :
    ClimbResult (Array Float) × Lib.Rng :=
  Id.run do
    let mut rng := rng
    let mut cur := start
    let mut s := score start
    let mut k := 0
    while k < maxSteps do
      let mut improved := false
      for _ in [0:tries] do
        let mut cand := cur
        for i in [0:cur.size] do
          let (g, r) := rng.rnormWith
          rng := r
          cand := cand.set! i (cand[i]! + step * g)
        let sc := score cand
        if sc > s then
          cur := cand
          s := sc
          improved := true
          break
      if !improved then
        break
      k := k + 1
    return (⟨cur, s, k⟩, rng)

/-- 帶隨機重新啟動的連續爬山法（求最大值）：從盒子 `bounds` 內的隨機點重複爬山，
    回傳歷史最佳結果。多峰函式建議使用。 -/
def randomRestartHillClimb (score : Array Float → Float) (bounds : Array (Float × Float))
    (restarts : Nat := 10) (step : Float := 0.5) (maxSteps : Nat := 500) (tries : Nat := 20)
    (seed : UInt64 := 7) : ClimbResult (Array Float) :=
  Id.run do
    let mut rng := Lib.Rng.setSeed seed
    let mut best : Option (ClimbResult (Array Float)) := none
    for _ in [0:restarts] do
      let (x0, r) := randomInBox bounds rng
      let (res, r') := hillClimbCont score x0 r
        (step := step) (maxSteps := maxSteps) (tries := tries)
      rng := r'
      match best with
      | none => best := some res
      | some b => if res.score > b.score then best := some res
    return best.getD ⟨#[], 0.0, 0⟩

end Opt
