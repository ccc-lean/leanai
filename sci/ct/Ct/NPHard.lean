/-!
# NP 困難與 NP-完全問題框架

以「見證 + 驗證器」表述 NP：一個問題屬於 NP，若候選解（見證）能在多項式時間內被檢查。
本框架的 `NPProblem` 即為「驗證器 + 見證空間的完整枚舉」；配合 `solve`（暴力搜尋）
即可在小型實例上完整求解，見證空間大小隨實例呈指數成長——這正是 NP 的本質。

三個核心概念：

* **NP**：`NPProblem`——存在見證 `w` 使 `verify x w` 成立（yes 實例）。
* **NP-困難（NP-hard）**：所有 NP 問題都可多項式歸約到它；框架以
  `NPHardEntry`（已知 NP-完全問題 → 本問題的歸約 + 文獻註記）表述。
  由 Cook–Levin 定理，SAT 是 NP-完全，是整條歸約鏈的源頭。
* **NP-完全（NP-complete）**：屬於 NP 且 NP-困難。`NPProblem` 依定義皆有驗證器，
  故帶有 `NPHardEntry` 的問題即為 NP-完全（`NPCompleteEntry`）。

歸約（`PolyRed`）提供兩種使用層級：

* `PolyRed`：僅給出實例映射 `map`，搭配 `check` 在有限實例集上執行期抽查保持性；
* `ProvenRed`：另附 `preserves` 證明（x 是 P 的 yes 實例 ↔ map x 是 Q 的 yes 實例）。

內建問題：SAT（CNF 可滿足性）、0/1 整數規劃、TSP（判定版）、頂點覆蓋、
子集合和、圖 3-著色；並示範 SAT ≤p 整數規劃與子集合和 ≤p 整數規劃。
-/

namespace Ct

/-! ## NP 問題的抽象 -/

/-- 見證位元（0/1）對應的整數。 -/
def bit (b : Bool) : Int := if b then 1 else 0

/-- NP 問題：實例型別 `I`、見證型別 `W`、（多項式時間）驗證器 `verify`，
    以及見證空間的完整枚舉 `witnesses`（大小隨實例指數成長，使搜尋完備）。 -/
structure NPProblem (I W : Type) where
  /-- 驗證器：`verify x w = true` 表示 `w` 是實例 `x` 的有效解見證。 -/
  verify : I → W → Bool
  /-- 見證空間的完整枚舉。 -/
  witnesses : I → List W

/-- yes 實例：見證空間中存在會被接受的見證（可判定地表述）。 -/
def NPProblem.isYes (p : NPProblem I W) (x : I) : Bool :=
  (p.witnesses x).any (p.verify x)

/-- 暴力搜尋求解：回傳第一個被接受的見證（小型實例用；一般為指數時間）。 -/
def NPProblem.solve (p : NPProblem I W) (x : I) : Option W :=
  (p.witnesses x).find? (p.verify x)

/-- 產生所有 `2^n` 個布林賦值（長度 n 的位元陣列）。 -/
def allAssignments : Nat → List (Array Bool)
  | 0 => [#[]]
  | n + 1 => (allAssignments n).flatMap fun a => [a.push false, a.push true]

/-- 產生所有顏色編號 0..2 的長度 n 著色。 -/
def allColorings : Nat → List (Array Nat)
  | 0 => [#[]]
  | n + 1 => (allColorings n).flatMap fun c => [c.push 0, c.push 1, c.push 2]

/-! ## 多項式時間歸約 -/

/-- 多項式時間歸約的映射部分：把問題 P 的實例轉成問題 Q 的實例。 -/
structure PolyRed (P : NPProblem I W) (Q : NPProblem J V) where
  map : I → J

/-- 已證明保持 yes/no 的歸約：x 是 P 的 yes 實例 ↔ `map x` 是 Q 的 yes 實例。 -/
structure ProvenRed (P : NPProblem I W) (Q : NPProblem J V) extends PolyRed P Q where
  preserves : ∀ x, P.isYes x ↔ Q.isYes (map x)

/-- 歸約合成：P ≤p Q 且 Q ≤p R 則 P ≤p R（歸約的傳遞性）。 -/
def PolyRed.comp (r₁ : PolyRed P Q) (r₂ : PolyRed Q R) : PolyRed P R :=
  ⟨fun x => r₂.map (r₁.map x)⟩

/-- 在實例集 `xs` 上抽查歸約是否保持 yes/no（執行期檢驗；
    完整正確性應另以 `ProvenRed.preserves` 證明）。 -/
def PolyRed.check {I W J V : Type} {P : NPProblem I W} {Q : NPProblem J V}
    (r : PolyRed P Q) (xs : List I) : Bool :=
  xs.all fun x => P.isYes x == Q.isYes (r.map x)

/-- NP-困難條目：已知 NP-完全問題 `Q` 可多項式歸約到本問題 `P`
    （附歸約思路與文獻註記）。由歸約的傳遞性與 Cook–Levin 定理，
    目錄中每個問題皆 NP-困難；又 `NPProblem` 自帶見證驗證器（屬 NP），
    故同時為 NP-完全。 -/
structure NPHardEntry (P : NPProblem I W) (Q : NPProblem J V) where
  red : PolyRed Q P
  note : String

/-- NP-完全條目：`NPProblem` 依定義屬 NP，故 NP-困難條目即 NP-完全條目。 -/
abbrev NPCompleteEntry (P : NPProblem I W) (Q : NPProblem J V) :=
  NPHardEntry P Q

/-! ## SAT（CNF 可滿足性；Cook–Levin 定理：NP-完全的源頭） -/

/-- 文字：`(變數編號, 是否為否定)`。 -/
abbrev Literal := Nat × Bool

/-- 字句：文字的析取（OR）。 -/
abbrev Clause := List Literal

/-- CNF 公式：字句的合取（AND）。 -/
abbrev CNF := List Clause

/-- 文字在賦值下的真值。 -/
def litSat (a : Array Bool) (l : Literal) : Bool :=
  if l.2 then !a[l.1]! else a[l.1]!

/-- 字句可滿足：存在真文字。 -/
def clauseSat (a : Array Bool) (c : Clause) : Bool := c.any (litSat a)

/-- CNF 可滿足：所有字句皆可滿足。 -/
def cnfSat (a : Array Bool) (f : CNF) : Bool := f.all (clauseSat a)

/-- 公式用到的最大變數編號。 -/
def cnfMaxVar (f : CNF) : Nat := f.foldl (fun m c => c.foldl (fun m l => max m l.1) m) 0

/-- SAT 問題。 -/
def SAT : NPProblem CNF (Array Bool) :=
  ⟨fun f a => cnfSat a f, fun f => allAssignments (cnfMaxVar f + 1)⟩

/-! ## 0/1 整數規劃（Karp 1972：SAT ≤p ILP，NP-完全） -/

/-- 0/1 整數規劃（可行性判定版）：`nvars` 個 0/1 變數，
    每條約束為稀疏線性式 `Σ aᵢ·xᵥᵢ ≤ b`。 -/
structure ILP where
  nvars : Nat
  constraints : List (List (Nat × Int) × Int)

/-- 稀疏線性式在 0/1 賦值下的取值 `Σ aᵢ·xᵥᵢ`。 -/
def conSum (x : Array Bool) : List (Nat × Int) → Int
  | [] => 0
  | (v, c) :: t => c * bit x[v]! + conSum x t

/-- 0/1 賦值是否滿足整數規劃的所有約束。 -/
def ilpFeasible (x : Array Bool) (ilp : ILP) : Bool :=
  ilp.constraints.all fun (terms, b) => conSum x terms ≤ b

/-- 0/1 整數規劃（可行性）問題。 -/
def ILP0 : NPProblem ILP (Array Bool) :=
  ⟨fun ilp x => ilpFeasible x ilp, fun ilp => allAssignments ilp.nvars⟩

/-- 連續編號 0..n-1 對應係數 `nums[i]` 的稀疏項。 -/
def sumTerms (n : Nat) (nums : Array Int) : List (Nat × Int) :=
  (Array.range n).toList.map fun i => (i, nums[i]!)

/-- 把各項係數變號。 -/
def negTerms : List (Nat × Int) → List (Nat × Int)
  | [] => []
  | (v, c) :: t => (v, -c) :: negTerms t

theorem conSum_neg (x : Array Bool) : ∀ ts, conSum x (negTerms ts) = -conSum x ts := by
  intro ts
  induction ts with
  | nil => rfl
  | cons p t ih =>
    cases p with
    | mk v c =>
      show (-c) * bit x[v]! + conSum x (negTerms t) = -(c * bit x[v]! + conSum x t)
      rw [ih, Int.neg_add, ← Int.neg_mul]

/-- 以等式 `Σ numsᵢ·xᵢ = target` 表述的子集合和，改寫成兩條不等式。 -/
theorem intEq_dec (S t : Int) : (S == t) = (decide (S ≤ t) && decide (-S ≤ -t)) := by
  by_cases h : S = t
  · subst h; simp
  · by_cases hA : S ≤ t
    · have hB : ¬(-S ≤ -t) := by omega
      simp [h, hA, hB]
    · simp [hA, h]

/-- 字句中的負文字數。 -/
def clauseNegCount (c : Clause) : Nat := c.countP (fun l => l.2)

/-- SAT 實例 → 0/1 整數規劃：字句 (l₁∨…∨lₖ) 對應約束「真文字個數 ≥ 1」，
    即 `Σ (負文字取 +1、正文字取 -1)·xᵥ ≤ 負文字數 − 1`（Karp 1972）。 -/
def clauseCon (c : Clause) : List (Nat × Int) × Int :=
  (c.map fun l => (l.1, if l.2 then 1 else -1),
   (clauseNegCount c : Int) - 1)

/-- SAT ≤p 0/1 整數規劃。 -/
def satToILP (f : CNF) : ILP :=
  { nvars := cnfMaxVar f + 1, constraints := f.map clauseCon }

def satToILPRed : PolyRed SAT ILP0 := ⟨satToILP⟩

/-! ## 子集合和（Karp 1972：NP-完全） -/

/-- 子集合和實例：整數陣列 `nums` 與目標值 `target`。 -/
structure SubsetSumInstance where
  nums : Array Int
  target : Int

/-- 子集合和的驗證：選取位元使 `Σ numsᵢ·xᵢ = target`。 -/
def subsetSumVerify (s : SubsetSumInstance) (pick : Array Bool) : Bool :=
  conSum pick (sumTerms s.nums.size s.nums) == s.target

/-- 子集合和問題。 -/
def SubsetSum : NPProblem SubsetSumInstance (Array Bool) :=
  ⟨subsetSumVerify, fun s => allAssignments s.nums.size⟩

/-- 子集合和實例 → 0/1 整數規劃：等式約束改寫為兩條不等式。 -/
def subsetSumToILP (s : SubsetSumInstance) : ILP :=
  { nvars := s.nums.size
    constraints :=
      [(sumTerms s.nums.size s.nums, s.target),
       (negTerms (sumTerms s.nums.size s.nums), -s.target)] }

/-- 歸約在驗證器層面的逐點一致性。 -/
theorem subsetSum_verify_eq (s : SubsetSumInstance) (x : Array Bool) :
    SubsetSum.verify s x = ILP0.verify (subsetSumToILP s) x := by
  have hneg : conSum x (negTerms (List.map (fun i => (i, s.nums[i]!)) (Array.range s.nums.size).toList))
      = -conSum x (List.map (fun i => (i, s.nums[i]!)) (Array.range s.nums.size).toList) := by
    simpa only [sumTerms] using conSum_neg x _
  simp only [SubsetSum, ILP0, subsetSumVerify, ilpFeasible, subsetSumToILP,
    sumTerms, List.all_cons, List.all_nil, Bool.and_true]
  rw [hneg]
  exact intEq_dec _ _

/-- 子集合和 ≤p 0/1 整數規劃（附完整證明）。 -/
def subsetSumRed : ProvenRed SubsetSum ILP0 :=
  { map := subsetSumToILP
    preserves := by
      intro s
      simp only [NPProblem.isYes]
      rw [List.any_eq_true, List.any_eq_true]
      refine ⟨fun ⟨x, hx⟩ => ⟨x, ?_⟩, fun ⟨x, hx⟩ => ⟨x, ?_⟩⟩
      · rw [← subsetSum_verify_eq s x]; exact hx
      · rw [subsetSum_verify_eq s x]; exact hx }

/-! ## 頂點覆蓋（Karp 1972：3-SAT ≤p 頂點覆蓋，NP-完全） -/

/-- 無向邊（兩端點編號）。 -/
abbrev Edge := Nat × Nat

/-- 頂點覆蓋實例：n 個頂點、邊集 `edges`、覆蓋大小上限 `k`。 -/
structure VCInstance where
  n : Nat
  edges : List Edge
  k : Nat

/-- 頂點覆蓋的驗證：選取集合大小 ≤ k 且涵蓋所有邊。 -/
def vcVerify (g : VCInstance) (pick : Array Bool) : Bool :=
  pick.size == g.n &&
  pick.foldl (fun s b => s + (if b then 1 else 0)) 0 ≤ g.k &&
  g.edges.all fun (u, v) => pick[u]! || pick[v]!

/-- 頂點覆蓋問題。 -/
def VC : NPProblem VCInstance (Array Bool) :=
  ⟨vcVerify, fun g => allAssignments g.n⟩

/-! ## 圖 3-著色（Garey–Johnson–Stockmeyer 1976：3-SAT ≤p 3-著色，NP-完全） -/

/-- 3-著色實例：n 個頂點、邊集 `edges`。 -/
structure ColorInstance where
  n : Nat
  edges : List Edge

/-- 3-著色的驗證：相鄰頂點異色（顏色 0..2）。 -/
def colorVerify (g : ColorInstance) (col : Array Nat) : Bool :=
  col.size == g.n &&
  (Array.range col.size).all (fun i => col[i]! < 3) &&
  g.edges.all fun (u, v) => col[u]! != col[v]!

/-- 圖 3-著色問題。 -/
def Colors3 : NPProblem ColorInstance (Array Nat) :=
  ⟨colorVerify, fun g => allColorings g.n⟩

/-! ## TSP（旅行推銷員，判定版；Karp 1972：漢密爾頓迴路 ≤p TSP，NP-完全） -/

/-- TSP 判定版實例：距離矩陣 `dist`（n×n）與門檻 `bound`。 -/
structure TSPInstance where
  dist : Array (Array Int)
  bound : Int

/-- 城市數。 -/
def TSPInstance.n (t : TSPInstance) : Nat := t.dist.size

/-- 巡迴長度：`tour` 為 0 起點的造訪順序，最後一步回到起點。 -/
def tourLength (t : TSPInstance) (tour : Array Nat) : Int :=
  (Array.range tour.size).foldl (fun s i =>
    s + t.dist[tour[i]!]![tour[(i + 1) % tour.size]!]!) 0

/-- tour 是否為 0..n-1 的排列。 -/
def tourIsPerm (n : Nat) (tour : Array Nat) : Bool :=
  tour.size == n &&
  (Array.range n).all (fun v => tour.contains v) &&
  (Array.range n).all (fun i => tour[i]! < n)

/-- TSP 判定版驗證：合法排列且長度 ≤ bound。 -/
def tspVerify (t : TSPInstance) (tour : Array Nat) : Bool :=
  tourIsPerm t.n tour && tourLength t tour ≤ t.bound

/-- 列表的所有排列（`fuel` 至少為列表長度；以燃料避免停機性證明）。 -/
def permsFuel : Nat → List Nat → List (List Nat)
  | _, [] => [[]]
  | 0, _ => [[]]
  | fuel + 1, xs => xs.flatMap fun x => (permsFuel fuel (xs.erase x)).map (x :: ·)

/-- 0 起點的所有巡迴。 -/
def tspTours (n : Nat) : List (Array Nat) :=
  (permsFuel n ((Array.range n).toList.erase 0)).map fun p =>
    ((#[] : Array Nat).push 0).append p.toArray

/-- TSP（判定版）問題。 -/
def TSP : NPProblem TSPInstance (Array Nat) :=
  ⟨tspVerify, fun t => tspTours t.n⟩

end Ct
