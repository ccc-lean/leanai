/-! # Game.Core：網頁遊戲的純函式核心（roadmap9 #1）

遊戲＝`state → input → state` 的純函式折疊：`Game` 型別類把
狀態（`State`）、輸入（`Input`）、單步推進（`step`，純函式）、
渲染（`view`，遊戲邏輯座標的形狀列表）與結束條件（`over`）鑄在同一介面上。
RNG 以 seeded 純函式（splitMix64）由狀態攜帶，使「同一 seed + 同一輸入序列 →
同一狀態」可定理化（roadmap9 #7 的基礎）。

IO（tick 迴圈）在 `Game.Loop`、網路（封套/回合分派）在 `Game.Net`、
JSON 編解碼與前端在 `Game.Canvas`——本模組不 import 任何 IO。
-/

/-! ## 玩家與計分 -/

/-- 玩家編號（0 起算；單人遊戲固定 0）。 -/
abbrev PlayerId := Nat

/-- 分數（非負）。 -/
abbrev Score := Nat

/-! ## 結束條件 -/

/-- 一局結束：勝者（無人勝出，如平手或純計分遊戲，為 `none`）與顯示訊息。 -/
structure GameOver where
  winner : Option PlayerId
  message : String

/-! ## 渲染原語（資料；JSON 編碼與 canvas 解讀在 Game.Canvas） -/

/-- 遊戲邏輯座標（格子/像素，原點左上、y 向下）的繪圖原語。
    顏色為 CSS 字串（如 `"#e8e8e8"`）。 -/
inductive Shape where
  | rect (x y w h : Nat) (color : String)
  | circle (x y r : Nat) (color : String)
  | line (x1 y1 x2 y2 : Nat) (color : String)
  | text (x y : Nat) (s : String) (color : String)
  | grid (cols rows cell : Nat) (color : String)
  | sprite (id : String) (x y : Nat)
  deriving BEq, DecidableEq

/-! ## Seeded RNG：splitMix64（純函式，由狀態攜帶） -/

/-- 純函式 RNG 狀態：splitMix64 的 64-bit 狀態。 -/
structure Rng where
  seed : UInt64
  deriving BEq, DecidableEq

namespace Rng

/-- 抽一個 64-bit 值：回傳（值，新狀態）。純函式——同一狀態必得同一值。 -/
def next (r : Rng) : Nat × Rng :=
  let s := r.seed + 0x9E3779B97F4A7C15
  let z1 := (s ^^^ (s >>> 30)) * 0xBF58476D1CE4E5B9
  let z2 := (z1 ^^^ (z1 >>> 27)) * 0x94D049BB133111EB
  let z3 := z2 ^^^ (z2 >>> 31)
  (z3.toNat, { seed := s })

/-- 抽一個 `[0, n)` 的值（`n > 0`）。以取模分佈（夠用於遊戲；
    嚴格均勻取樣非本套件需求）。 -/
def below (r : Rng) (n : Nat) : Nat × Rng :=
  let (v, r') := r.next
  (v % n, r')

/-- 連抽 `k` 個 `[0, n)` 的值。 -/
def belowMany (r : Rng) (n k : Nat) : List Nat × Rng :=
  go r n k []
where
  go (r : Rng) (n k : Nat) (acc : List Nat) : List Nat × Rng :=
    match k with
    | 0 => (acc.reverse, r)
    | k+1 =>
      let (v, r') := r.below n
      go r' n k (v :: acc)

end Rng

/-- 抽樣結果落在界內。 -/
theorem Rng.below_lt (r : Rng) {n : Nat} (hn : n > 0) : (r.below n).1 < n :=
  Nat.mod_lt _ hn

/-! ## Game 型別類 -/

/-- 遊戲的最小介面。`step`/`legal?` 必須是純函式——這是伺服器權威、
    重放與定理化（roadmap9 #7）的前提。 -/
class Game (α : Type) where
  /-- 遊戲狀態（含 seeded RNG）。 -/
  State : Type
  /-- 玩家輸入（按鍵、點擊、出子……）。 -/
  Input : Type
  /-- 由 seed 建立初始狀態。 -/
  initial : UInt64 → State
  /-- 單步推進：僅在 `legal?` 為真時被呼叫（權威伺服器先驗後套）。 -/
  step : State → Input → State
  /-- 無輸入的一步（即時遊戲的 tick；預設恆等）。 -/
  stepIdle : State → State := fun s => s
  /-- 輸入合法性（預設全合法；非法輸入由伺服器拒絕且不改變狀態）。 -/
  legal? : State → PlayerId → Input → Bool := fun _ _ _ => true
  /-- 目前畫面：遊戲邏輯座標的形狀列表。 -/
  view : State → List Shape
  /-- 結束條件。 -/
  over : State → Option GameOver

namespace Game

/-- 把輸入序列摺進狀態（錄製重放的基本操作）。 -/
def play [Game g] (ins : List (Game.Input g)) (s : Game.State g) : Game.State g :=
  ins.foldl (fun s i => Game.step s i) s

theorem play_cons [Game g] (i : Game.Input g) (ins : List (Game.Input g))
    (s : Game.State g) :
    play (i :: ins) s = play ins (Game.step s i) := by
  simp [play, List.foldl_cons]

/-- 決定性：同一初始狀態 + 同一輸入序列 → 同一狀態（#7 重放定理的起點）。 -/
theorem play_det [Game g] (s : Game.State g) (ins : List (Game.Input g)) :
    play ins s = play ins s := rfl

end Game
