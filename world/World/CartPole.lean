namespace World.CartPole

/-- 動作：向左或向右推車。 -/
inductive Action where
  | left | right
deriving Repr, DecidableEq, Inhabited

/-- 狀態：車位置、車速度、竿角度（弧度，0 為直立，正角向右倒）、竿角速度。 -/
structure State where
  x : Float
  xDot : Float
  theta : Float
  thetaDot : Float
deriving Repr, Inhabited

def absF (v : Float) : Float := if v < 0 then -v else v

def fmin (a b : Float) : Float := if a < b then a else b
def fmax (a b : Float) : Float := if a < b then b else a

/-- 初始狀態：全部歸零。 -/
def init : State := ⟨0.0, 0.0, 0.0, 0.0⟩

-- gym CartPole-v1 的物理參數
def gravity : Float := 9.8
def cartMass : Float := 1.0
def poleMass : Float := 0.1
def totalMass : Float := cartMass + poleMass
def poleLen : Float := 0.5                          -- 轉軸到竿心（半長）
def forceMag : Float := 10.0                        -- 每次推力大小
def tau : Float := 0.02                             -- 每步時間間隔（秒）
def xLimit : Float := 2.4                           -- 軌道半長
def thetaLimit : Float := 12.0 * 3.141592653589793 / 180.0   -- 竿倒超過 12 度結束
def maxSteps : Nat := 500                           -- 步數上限

/-- 給定推力（正為向右）的力學更新（gym 經典 Euler 離散化）。 -/
def dynamics (s : State) (force : Float) : State :=
  let cosθ := Float.cos s.theta
  let sinθ := Float.sin s.theta
  let temp := (force + poleMass * poleLen * s.thetaDot * s.thetaDot * sinθ) / totalMass
  let thetaAcc := (gravity * sinθ - cosθ * temp) /
                  (poleLen * (4.0 / 3.0 - poleMass * cosθ * cosθ / totalMass))
  let xAcc := temp - poleMass * poleLen * thetaAcc * cosθ / totalMass
  { x := s.x + tau * s.xDot
    xDot := s.xDot + tau * xAcc
    theta := s.theta + tau * s.thetaDot
    thetaDot := s.thetaDot + tau * thetaAcc }

/-- 單步轉移。 -/
def step (s : State) (a : Action) : State :=
  dynamics s (match a with | .left => -forceMag | .right => forceMag)

/-- 每存活一步得 1 分。 -/
def reward (_s : State) : Float := 1.0

/-- 終止條件：車出軌、竿倒超過 12 度，或步數達上限。 -/
def isDone (s : State) (steps : Nat) : Bool :=
  absF s.x > xLimit || absF s.theta > thetaLimit || steps >= maxSteps

/-- 簡單平衡策略：竿往哪邊倒（含角速度趨勢）就往反方向推。 -/
def policyBalance (s : State) : Action :=
  if s.theta + s.thetaDot > 0 then .right else .left

/-- 把實數座標轉成畫面欄位（0 到 width-1）。 -/
def colOf (width : Nat) (v : Float) : Nat :=
  let scale := (width - 1).toFloat / (2.0 * xLimit)
  let c := ((v + xLimit) * scale).round.toUInt32.toNat
  min c (width - 1)

def mkRow (width : Nat) (marks : List (Nat × Char)) : String :=
  let base : Array Char := Array.replicate width ' '
  String.ofList ((marks.foldl (fun a p => a.set! p.1 p.2) base).toList)

/-- 文字渲染：上排是竿尖 o，下排是軌道與車 C。 -/
def render (s : State) (steps : Nat) (width : Nat := 41) : String :=
  let tip := colOf width (s.x + 2.0 * poleLen * Float.sin s.theta)
  let cart := colOf width s.x
  let top := mkRow width [(tip, 'o')]
  let bottom := mkRow width [(0, '|'), (width - 1, '|'), (cart, 'C')]
  top ++ "\n" ++ bottom ++ "\n" ++
    s!"x = {s.x}  θ = {s.theta}  步數 {steps}"

end World.CartPole
