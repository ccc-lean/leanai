import Graph.Algorithms

/-
  Graph.Proofs — BFS 正確性的一條真定理（roadmap7 驗收項）：

  BFS 造訪順序中的每個節點，都真的從起點可達（沿鄰接邊）。
  證明方式：對 bfsLoop 的 fuel 歸納，維護不變量
  「queue 與 order 中的節點皆可達」；bfsEnqueue 入列新節點時，
  該節點經由隊首節點的一條邊可達。
  無 sorry、無額外 axiom（見檔尾 #print axioms）。
-/

namespace Graph

/-- `v` 從 `s` 沿鄰接邊可達（歸納定義）。 -/
inductive Reachable (g : Graph) (s : Nat) : Nat → Prop where
  | refl : Reachable g s s
  | step {u v : Nat} {w : Float} :
      Reachable g s u → (v, w) ∈ g.adjList u → Reachable g s v

/-- BFS 不變量：queue 與 order 中的節點皆從 `s` 可達。 -/
def BfsInv (g : Graph) (s : Nat) (st : BfsState) : Prop :=
  (∀ x ∈ st.queue, Reachable g s x) ∧ (∀ x ∈ st.order, Reachable g s x)

private theorem bfsEnqueue_inv (g : Graph) (s u : Nat)
    (hu : Reachable g s u) :
    ∀ (nbrs : List (Nat × Float)) (st : BfsState),
      (∀ e ∈ nbrs, e ∈ g.adjList u) → BfsInv g s st →
      BfsInv g s (bfsEnqueue g u st nbrs)
  | [], _, _, hst => hst
  | (v, w) :: rest, st, hedge, hst => by
    have hv : Reachable g s v :=
      Reachable.step hu (hedge (v, w) List.mem_cons_self)
    have hrest : ∀ e ∈ rest, e ∈ g.adjList u :=
      fun e he => hedge e (List.mem_cons_of_mem _ he)
    by_cases hcond : v < g.n ∧ v ∉ st.visited
    · simp only [bfsEnqueue, hcond]
      apply bfsEnqueue_inv g s u hu rest _ hrest
      constructor
      · intro x hx
        simp only [List.mem_append, List.mem_singleton] at hx
        rcases hx with hx | rfl
        · exact hst.1 x hx
        · exact hv
      · intro x hx
        simp only [List.mem_append, List.mem_singleton] at hx
        rcases hx with hx | rfl
        · exact hst.2 x hx
        · exact hv
    · simp only [bfsEnqueue, hcond, ite_false]
      exact bfsEnqueue_inv g s u hu rest st hrest hst

private theorem bfsStep_inv (g : Graph) (s : Nat) (st : BfsState)
    (hst : BfsInv g s st) : BfsInv g s (bfsStep g st) := by
  match hq : st.queue with
  | [] =>
    simp [bfsStep, hq, hst]
  | u :: rest =>
    have hu : Reachable g s u := hst.1 u (by rw [hq]; exact List.mem_cons_self)
    have hst' : BfsInv g s { st with queue := rest } := by
      constructor
      · intro x hx
        exact hst.1 x (by rw [hq]; exact List.mem_cons_of_mem _ hx)
      · exact hst.2
    simp only [bfsStep, hq]
    exact bfsEnqueue_inv g s u hu (g.adjList u) _ (fun _ he => he) hst'

private theorem bfsLoop_inv (g : Graph) (s : Nat) :
    ∀ (fuel : Nat) (st : BfsState), BfsInv g s st →
      BfsInv g s (bfsLoop g fuel st)
  | 0, _, hst => hst
  | fuel + 1, st, hst => by
    by_cases hq : st.queue.isEmpty
    · simp [bfsLoop, hq, hst]
    · simp only [bfsLoop, hq]
      exact bfsLoop_inv g s fuel _ (bfsStep_inv g s st hst)

/-- **BFS 造訪的每個節點都從起點可達。** -/
theorem bfs_order_reachable (g : Graph) (s v : Nat)
    (hv : v ∈ (g.bfs s).order) : Reachable g s v := by
  by_cases hs : s < g.n
  · have hmem : v ∈ (bfsLoop g (g.n + 1)
        { queue := [s], visited := [s], order := [s]
          dist := (Array.replicate g.n none).set! s (some 0)
          parent := Array.replicate g.n none }).order := by
      have h := hv
      simp only [bfs, hs, ite_true] at h
      exact List.mem_toArray.mp h
    have hinv : BfsInv g s
        { queue := [s], visited := [s], order := [s]
          dist := (Array.replicate g.n none).set! s (some 0)
          parent := Array.replicate g.n none } := by
      constructor <;> intro x hx <;> simp at hx <;> rw [hx] <;> exact Reachable.refl
    exact (bfsLoop_inv g s _ _ hinv).2 v hmem
  · simp [bfs, hs] at hv

/-- 起點必在 BFS 造訪順序中（起點合法時）。 -/
theorem bfs_source_mem_order (g : Graph) (s : Nat) (hs : s < g.n) :
    s ∈ (g.bfs s).order := by
  -- order 只會 append，初始 [s] 的元素永遠保留：
  -- 以「s ∈ order」為不變量重跑一次歸納。
  have key : ∀ (fuel : Nat) (st : BfsState), s ∈ st.order →
      s ∈ (bfsLoop g fuel st).order := by
    intro fuel
    induction fuel with
    | zero => intro st h; exact h
    | succ fuel ih =>
      intro st h
      by_cases hq : st.queue.isEmpty
      · simp [bfsLoop, hq, h]
      · simp only [bfsLoop, hq]
        apply ih
        -- bfsStep 只 append order
        match hqueue : st.queue with
        | [] => simp [bfsStep, hqueue, h]
        | u :: rest =>
          have henq : ∀ (nbrs : List (Nat × Float)) (st' : BfsState),
              s ∈ st'.order → s ∈ (bfsEnqueue g u st' nbrs).order := by
            intro nbrs
            induction nbrs with
            | nil => intro st' h'; exact h'
            | cons e rest ih2 =>
              intro st' h'
              obtain ⟨v, w⟩ := e
              by_cases hcond : v < g.n ∧ v ∉ st'.visited
              · simp only [bfsEnqueue, hcond]
                apply ih2
                simp [List.mem_append, h']
              · simp only [bfsEnqueue, hcond, ite_false]
                exact ih2 st' h'
          simp only [bfsStep, hqueue]
          exact henq (g.adjList u) _ h
  have h := key (g.n + 1)
    { queue := [s], visited := [s], order := [s]
      dist := (Array.replicate g.n none).set! s (some 0)
      parent := Array.replicate g.n none } (List.mem_singleton_self s)
  simp only [bfs, hs, ite_true]
  exact List.mem_toArray.mpr h

end Graph

#print axioms Graph.bfs_order_reachable
#print axioms Graph.bfs_source_mem_order
