import Tensor.Typed

/-! ## Verifiable ML（roadmap8 #9）

形狀型別 Tensor（`Tensor.Typed`）證明了「維度正確」；本模組證明
「模型性質正確」：矩陣代數、啟動函數性質、softmax 正規化、
線性層/小型 MLP 的輸出界與擾動魯棒性（Lipschitz）、二次損失的
梯度公式與梯度下降收縮、量化誤差界。

**為什麼用 Int/Rat 而不是 Float**：Lean core 對 IEEE Float 沒有
代數引理（NaN 使序不全、加法不結合），Float 上的等式證明不可行。
因此驗證層建立在精確算術（`Int`/`Rat`）的同一套 `STensor` 運算上：
`STensor.matmul`、`map`、`zipWith`、`matvec` 都是泛型運算，
Int/Rat 版與 Float 版共用同一份實作程式碼，差別只在元素型別。
誠實邊界：本模組證明的是**精確算術語意**下的性質；Float 執行
另有捨入誤差，不在本模組證明範圍（量化誤差界一節量化的是
「格點量化」本身的誤差，不是浮點捨入）。

**依賴決策（D9）**：不依賴 lean-minilib。所需基礎（Rat 序/域、
有限和、絕對值）Lean core 已足夠，跨 repo path require 只會增加
維護成本；minilib 的譜定理等進階結果本模組用不到。

零 sorry、零自訂 axiom；`#print axioms` 足跡見檔尾與
`tests/VerifiedCheck.lean`。
-/

namespace Tensor
namespace Verified

open STensor

/-! ### 絕對值（core 無 `|·|` 記號，自定義） -/

/-- Int 絕對值。 -/
def absI (x : Int) : Int := if 0 ≤ x then x else -x

/-- Rat 絕對值。 -/
def absR (x : Rat) : Rat := if 0 ≤ x then x else -x

theorem absI_nonneg (x : Int) : 0 ≤ absI x := by
  unfold absI; by_cases h : 0 ≤ x <;> simp [h] <;> omega

theorem absI_of_nonneg {x : Int} (h : 0 ≤ x) : absI x = x := by
  unfold absI; simp [h]

theorem absI_of_neg {x : Int} (h : x < 0) : absI x = -x := by
  unfold absI; simp [show ¬ (0 ≤ x) by omega]

theorem le_absI (x : Int) : x ≤ absI x := by
  unfold absI; by_cases h : 0 ≤ x <;> simp [h] <;> omega

theorem neg_le_absI (x : Int) : -x ≤ absI x := by
  unfold absI; by_cases h : 0 ≤ x <;> simp [h] <;> omega

theorem absI_le {x b : Int} (h1 : -b ≤ x) (h2 : x ≤ b) : absI x ≤ b := by
  unfold absI; by_cases h : 0 ≤ x <;> simp [h] <;> omega

theorem absI_add_le (x y : Int) : absI (x + y) ≤ absI x + absI y := by
  unfold absI
  by_cases h1 : 0 ≤ x + y <;> by_cases h2 : 0 ≤ x <;> by_cases h3 : 0 ≤ y <;>
    simp [h1, h2, h3] <;> omega

theorem absI_eq_natAbs (x : Int) : absI x = (x.natAbs : Int) := by
  unfold absI
  by_cases h : 0 ≤ x
  · simp [h, Int.natAbs_of_nonneg h]
  · simp [h]; omega

theorem absI_mul (x y : Int) : absI (x * y) = absI x * absI y := by
  rw [absI_eq_natAbs, absI_eq_natAbs, absI_eq_natAbs, Int.natAbs_mul]
  simp

theorem absI_sub_le (x y : Int) : absI (x - y) ≤ absI x + absI y := by
  have h := absI_add_le x (-y)
  have h2 : absI (-y) = absI y := by
    unfold absI; by_cases hy : 0 ≤ y <;> simp [hy] <;> omega
  have h3 : x - y = x + -y := by omega
  rw [h3]; omega

theorem absR_nonneg (x : Rat) : 0 ≤ absR x := by
  unfold absR; by_cases h : 0 ≤ x <;> simp [h] <;> grind

theorem absR_of_nonneg {x : Rat} (h : 0 ≤ x) : absR x = x := by
  unfold absR; simp [h]

theorem absR_of_neg {x : Rat} (h : x < 0) : absR x = -x := by
  unfold absR; simp [show ¬ (0 ≤ x) by grind]

theorem le_absR (x : Rat) : x ≤ absR x := by
  unfold absR; by_cases h : 0 ≤ x <;> simp [h] <;> grind

theorem neg_le_absR (x : Rat) : -x ≤ absR x := by
  unfold absR; by_cases h : 0 ≤ x <;> simp [h] <;> grind

theorem absR_le {x b : Rat} (h1 : -b ≤ x) (h2 : x ≤ b) : absR x ≤ b := by
  unfold absR; by_cases h : 0 ≤ x <;> simp [h] <;> grind

theorem absR_neg (x : Rat) : absR (-x) = absR x := by
  unfold absR; by_cases h : 0 ≤ x <;> simp [h] <;> grind

theorem absR_add_le (x y : Rat) : absR (x + y) ≤ absR x + absR y := by
  unfold absR
  by_cases h1 : 0 ≤ x + y <;> by_cases h2 : 0 ≤ x <;> by_cases h3 : 0 ≤ y <;>
    simp [h1, h2, h3] <;> grind

theorem absR_mul (x y : Rat) : absR (x * y) = absR x * absR y := by
  by_cases h2 : 0 ≤ x <;> by_cases h3 : 0 ≤ y
  · rw [absR_of_nonneg (Rat.mul_nonneg h2 h3), absR_of_nonneg h2, absR_of_nonneg h3]
  · have hy : 0 ≤ -y := by grind
    have hxy : x * y ≤ 0 := by
      have := Rat.mul_nonneg h2 hy; grind
    by_cases hxy0 : x * y = 0
    · rw [hxy0]; simp [absR]; grind
    · rw [absR_of_neg (by grind), absR_of_nonneg h2, absR_of_neg (by grind)]; grind
  · have hx : 0 ≤ -x := by grind
    have hxy : x * y ≤ 0 := by
      have := Rat.mul_nonneg hx h3; grind
    by_cases hxy0 : x * y = 0
    · rw [hxy0]; simp [absR]; grind
    · rw [absR_of_neg (by grind), absR_of_neg (by grind), absR_of_nonneg h3]; grind
  · have hx : 0 ≤ -x := by grind
    have hy : 0 ≤ -y := by grind
    have hxy : 0 ≤ x * y := by
      have := Rat.mul_nonneg hx hy; grind
    rw [absR_of_nonneg hxy, absR_of_neg (by grind), absR_of_neg (by grind)]; grind

theorem absR_sub_le (x y : Rat) : absR (x - y) ≤ absR x + absR y := by
  have h := absR_add_le x (-y)
  rw [absR_neg] at h
  have : x - y = x + -y := by grind
  rw [this]; exact h

/-! ### Rat 除法輔助（core 引理名不齊，自證） -/

theorem div_nonneg_of_nonneg {a b : Rat} (ha : 0 ≤ a) (hb : 0 < b) :
    0 ≤ a / b := by
  rw [Rat.div_def]
  exact Rat.mul_nonneg ha (by have := Rat.inv_pos.mpr hb; grind)

theorem div_pos_of_pos {a b : Rat} (ha : 0 < a) (hb : 0 < b) :
    0 < a / b := by
  rw [Rat.div_def]
  exact Rat.mul_pos ha (Rat.inv_pos.mpr hb)

theorem div_le_one_of_le {a b : Rat} (hb : 0 < b) (h : a ≤ b) :
    a / b ≤ 1 := by
  have hb' : b ≠ 0 := by grind
  have h1 : a / b ≤ b / b := by
    rw [Rat.div_def, Rat.div_def]
    exact Rat.mul_le_mul_of_nonneg_right h
      (by have := Rat.inv_pos.mpr hb; grind)
  have h2 : b / b = 1 := by rw [Rat.div_def]; exact Rat.mul_inv_cancel b hb'
  rwa [h2] at h1

theorem div_lt_one_of_lt {a b : Rat} (hb : 0 < b) (h : a < b) :
    a / b < 1 := by
  rw [Rat.div_lt_iff hb]; grind

/-! ### 有限和（遞迴定義，歸納友善） -/

/-- `f 0 + f 1 + … + f (k-1)`（Int）。 -/
def sumI (f : Nat → Int) : Nat → Int
  | 0 => 0
  | k + 1 => sumI f k + f k

/-- `f 0 + f 1 + … + f (k-1)`（Rat）。 -/
def sumR (f : Nat → Rat) : Nat → Rat
  | 0 => 0
  | k + 1 => sumR f k + f k

theorem sumI_congr {f g : Nat → Int} {k : Nat}
    (h : ∀ p, p < k → f p = g p) : sumI f k = sumI g k := by
  induction k with
  | zero => rfl
  | succ k ih =>
    simp only [sumI]
    rw [ih (fun p hp => h p (by omega)), h k (by omega)]

theorem sumR_congr {f g : Nat → Rat} {k : Nat}
    (h : ∀ p, p < k → f p = g p) : sumR f k = sumR g k := by
  induction k with
  | zero => rfl
  | succ k ih =>
    simp only [sumR]
    rw [ih (fun p hp => h p (by omega)), h k (by omega)]

theorem sumI_eq_zero {f : Nat → Int} {k : Nat}
    (h : ∀ p, p < k → f p = 0) : sumI f k = 0 := by
  induction k with
  | zero => rfl
  | succ k ih =>
    simp only [sumI]
    rw [ih (fun p hp => h p (by omega)), h k (by omega)]; omega

theorem sumR_eq_zero {f : Nat → Rat} {k : Nat}
    (h : ∀ p, p < k → f p = 0) : sumR f k = 0 := by
  induction k with
  | zero => rfl
  | succ k ih =>
    simp only [sumR]
    rw [ih (fun p hp => h p (by omega)), h k (by omega)]; grind

theorem sumR_add (f g : Nat → Rat) (k : Nat) :
    sumR (fun p => f p + g p) k = sumR f k + sumR g k := by
  induction k with
  | zero => simp only [sumR]; grind
  | succ k ih => simp only [sumR]; rw [ih]; grind

theorem sumR_sub (f g : Nat → Rat) (k : Nat) :
    sumR (fun p => f p - g p) k = sumR f k - sumR g k := by
  induction k with
  | zero => simp only [sumR]; grind
  | succ k ih => simp only [sumR]; rw [ih]; grind

theorem sumR_mul_const (c : Rat) (f : Nat → Rat) (k : Nat) :
    sumR (fun p => c * f p) k = c * sumR f k := by
  induction k with
  | zero => simp [sumR]
  | succ k ih => simp only [sumR]; rw [ih]; grind

theorem sumR_div_const (c : Rat) (f : Nat → Rat) (k : Nat) :
    sumR (fun p => f p / c) k = sumR f k / c := by
  induction k with
  | zero => simp only [sumR]; rw [Rat.div_def]; simp
  | succ k ih =>
    simp only [sumR]; rw [ih]
    by_cases hc : c = 0
    · simp only [hc, Rat.div_def, Rat.inv_zero, Rat.mul_zero, Rat.zero_add]
    · rw [Rat.div_def, Rat.div_def, Rat.div_def]; grind

theorem sumR_nonneg {f : Nat → Rat} {k : Nat}
    (h : ∀ p, p < k → 0 ≤ f p) : 0 ≤ sumR f k := by
  induction k with
  | zero => simp [sumR]
  | succ k ih =>
    simp only [sumR]
    have h1 := ih (fun p hp => h p (by omega))
    have h2 := h k (by omega)
    grind

theorem sumR_pos {f : Nat → Rat} {k : Nat} (hk : 0 < k)
    (h : ∀ p, p < k → 0 < f p) : 0 < sumR f k := by
  induction k with
  | zero => omega
  | succ k ih =>
    simp only [sumR]
    by_cases hk0 : k = 0
    · subst hk0; simp only [sumR]; have := h 0 (by omega); grind
    · have h1 := ih (by omega) (fun p hp => h p (by omega))
      have h2 := h k (by omega)
      grind

/-- 和的絕對值 ≤ 絕對值的和（三角不等式，有限和版）。 -/
theorem absR_sumR_le (f : Nat → Rat) (k : Nat) :
    absR (sumR f k) ≤ sumR (fun p => absR (f p)) k := by
  induction k with
  | zero => simp [sumR, absR]
  | succ k ih =>
    simp only [sumR]
    exact Rat.le_trans (absR_add_le _ _) (by grind)

/-- 每項 ≤ c 則和 ≤ k·c。 -/
theorem sumR_le_const {f : Nat → Rat} {k : Nat} {c : Rat}
    (h : ∀ p, p < k → f p ≤ c) : sumR f k ≤ (k : Rat) * c := by
  induction k with
  | zero => simp [sumR]
  | succ k ih =>
    simp only [sumR]
    have h1 := ih (fun p hp => h p (by omega))
    have h2 := h k (by omega)
    have hk : ((k + 1 : Nat) : Rat) = (k : Rat) + 1 := by simp
    rw [hk]; grind

/-- 正項和 ≥ 單一項。 -/
theorem le_sumR {f : Nat → Rat} {k i : Nat} (hi : i < k)
    (h : ∀ p, p < k → 0 ≤ f p) : f i ≤ sumR f k := by
  induction k with
  | zero => omega
  | succ k ih =>
    simp only [sumR]
    by_cases hik : i = k
    · subst hik
      have h1 : 0 ≤ sumR f i := sumR_nonneg (fun p hp => h p (by omega))
      grind
    · have h1 := ih (by omega) (fun p hp => h p (by omega))
      have h2 := h k (by omega)
      grind

/-- `Array.range` foldl = 遞迴有限和（與 matmul 實作接軌）。 -/
theorem foldl_range_eq_sumI (f : Nat → Int) (k : Nat) :
    (Array.range k).foldl (fun acc p => acc + f p) 0 = sumI f k := by
  induction k with
  | zero => rfl
  | succ k ih =>
    simp only [Array.size_range] at ih
    rw [Array.range_succ, Array.foldl_append]
    simp [ih, sumI]

theorem foldl_range_eq_sumR (f : Nat → Rat) (k : Nat) :
    (Array.range k).foldl (fun acc p => acc + f p) 0 = sumR f k := by
  induction k with
  | zero => rfl
  | succ k ih =>
    simp only [Array.size_range] at ih
    rw [Array.range_succ, Array.foldl_append]
    simp [ih, sumR]


/-! ### 張量外延性與逐元素代數（Int） -/

theorem getFlat_ofFn {s : List Nat} (f : Fin (prod s) → Int)
    (i : Fin (prod s)) : (ofFn f).getFlat i = f i := by
  simp [getFlat, ofFn, ofData]

theorem getFlat_map {s : List Nat} (a : STensor s Int) (f : Int → Int)
    (i : Fin (prod s)) : (a.map f).getFlat i = f (a.getFlat i) := by
  simp [STensor.map, getFlat, ofData]

theorem getFlat_zipWith {s : List Nat} (a b : STensor s Int)
    (f : Int → Int → Int) (i : Fin (prod s)) :
    (zipWith f a b).getFlat i = f (a.getFlat i) (b.getFlat i) := by
  simp [zipWith, getFlat_ofFn]

theorem getFlat_add {s : List Nat} (a b : STensor s Int)
    (i : Fin (prod s)) : (a + b).getFlat i = a.getFlat i + b.getFlat i :=
  getFlat_zipWith a b _ i

theorem getFlat_mul {s : List Nat} (a b : STensor s Int)
    (i : Fin (prod s)) : (a * b).getFlat i = a.getFlat i * b.getFlat i :=
  getFlat_zipWith a b _ i

theorem getFlat_zeros {s : List Nat} (i : Fin (prod s)) :
    (zeros s : STensor s Int).getFlat i = 0 := by
  simp [zeros, full, getFlat_ofFn]

theorem getFlat_neg {s : List Nat} (a : STensor s Int)
    (i : Fin (prod s)) : (-a).getFlat i = -a.getFlat i :=
  getFlat_map a Neg.neg i

/-- 外延性：逐元素相等 ⇒ 張量相等（證明欄位由 proof irrelevance 處理）。 -/
theorem ext {s : List Nat} {a b : STensor s Int}
    (h : ∀ i, a.getFlat i = b.getFlat i) : a = b := by
  obtain ⟨⟨sh1, d1⟩, hsh1, hv1⟩ := a
  obtain ⟨⟨sh2, d2⟩, hsh2, hv2⟩ := b
  have hsh : sh1 = sh2 := by simpa using hsh1.trans hsh2.symm
  subst hsh
  congr 1
  congr 1
  apply Array.ext
  · rw [hv1, hv2]
  · intro i hi1 hi2
    have hi : i < prod s := by rw [← hv1]; exact hi1
    have := h ⟨i, hi⟩
    simpa [getFlat] using this

theorem map_id {s : List Nat} (a : STensor s Int) : a.map id = a := by
  apply ext; intro i; simp [getFlat_map]

theorem map_map {s : List Nat} (a : STensor s Int) (f g : Int → Int) :
    (a.map f).map g = a.map (g ∘ f) := by
  apply ext; intro i; simp [getFlat_map]

theorem add_comm {s : List Nat} (a b : STensor s Int) : a + b = b + a := by
  apply ext; intro i; rw [getFlat_add, getFlat_add]; omega

theorem add_assoc {s : List Nat} (a b c : STensor s Int) :
    a + b + c = a + (b + c) := by
  apply ext; intro i
  rw [getFlat_add, getFlat_add, getFlat_add, getFlat_add]; omega

theorem add_zero {s : List Nat} (a : STensor s Int) :
    a + zeros s = a := by
  apply ext; intro i; rw [getFlat_add, getFlat_zeros]; omega

theorem zero_add {s : List Nat} (a : STensor s Int) :
    zeros s + a = a := by
  apply ext; intro i; rw [getFlat_add, getFlat_zeros]; omega

theorem neg_add_cancel {s : List Nat} (a : STensor s Int) :
    -a + a = zeros s := by
  apply ext; intro i
  rw [getFlat_add, getFlat_neg, getFlat_zeros]; omega

theorem mul_comm {s : List Nat} (a b : STensor s Int) : a * b = b * a := by
  apply ext; intro i; rw [getFlat_mul, getFlat_mul, Int.mul_comm]

theorem mul_assoc {s : List Nat} (a b c : STensor s Int) :
    a * b * c = a * (b * c) := by
  apply ext; intro i
  rw [getFlat_mul, getFlat_mul, getFlat_mul, getFlat_mul, Int.mul_assoc]

theorem mul_add_distrib {s : List Nat} (a b c : STensor s Int) :
    a * (b + c) = a * b + a * c := by
  apply ext; intro i
  rw [getFlat_mul, getFlat_add, getFlat_add, getFlat_mul, getFlat_mul,
    Int.mul_add]

/-! ### 矩陣取值與 matmul 代數（Int） -/

theorem div_mul_add {i j n : Nat} (hj : j < n) :
    (i * n + j) / n = i := by
  have hn : 0 < n := by omega
  rw [Nat.mul_comm i n, Nat.add_comm, Nat.add_mul_div_left _ _ hn, Nat.div_eq_of_lt hj,
    Nat.zero_add]

theorem mod_mul_add {i j n : Nat} (hj : j < n) :
    (i * n + j) % n = j := by
  rw [Nat.mul_comm i n, Nat.add_comm, Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt hj]

/-- 矩陣外延性（逐項）。 -/
theorem mat_ext {m n : Nat} {a b : Mat m n Int}
    (h : ∀ i j, a.get i j = b.get i j) : a = b := by
  apply ext
  intro idx
  by_cases hn : n = 0
  · subst hn
    have hlt := idx.isLt
    simp [prod] at hlt
  · have hi : idx.val / n < m := by
      apply Nat.div_lt_of_lt_mul
      have hlt := idx.isLt
      simp only [prod, Nat.mul_one] at hlt
      rw [Nat.mul_comm m n] at hlt
      exact hlt
    have hj : idx.val % n < n := Nat.mod_lt _ (by omega)
    have hidx : idx.val / n * n + idx.val % n = idx.val := by
      rw [Nat.mul_comm]; exact Nat.div_add_mod _ _
    have hba : idx.val < a.val.data.size := by
      rw [a.valid]; exact idx.isLt
    have hbb : idx.val < b.val.data.size := by
      rw [b.valid]; exact idx.isLt
    have e1 : a.getFlat idx = a.get ⟨idx.val / n, hi⟩ ⟨idx.val % n, hj⟩ := by
      simp [getFlat, Mat.get, hidx, getElem!_pos a.val.data idx.val hba]
    have e2 : b.getFlat idx = b.get ⟨idx.val / n, hi⟩ ⟨idx.val % n, hj⟩ := by
      simp [getFlat, Mat.get, hidx, getElem!_pos b.val.data idx.val hbb]
    rw [e1, e2]; exact h _ _

/-- `ofFn` 矩陣的逐項公式。 -/
theorem get_ofFn {m n : Nat} (f : Fin (prod [m, n]) → Int)
    (i : Fin m) (j : Fin n) :
    Mat.get (ofFn f) i j = f ⟨i.val * n + j.val, by
      simp only [prod, Nat.mul_one]
      have hi := i.isLt; have hj := j.isLt
      have h1 : (i.val + 1) * n ≤ m * n :=
        Nat.mul_le_mul_right n (by omega)
      have h2 : (i.val + 1) * n = i.val * n + n := by
        rw [Nat.add_mul, Nat.one_mul]
      omega⟩ := by
  have hlt : i.val * n + j.val < prod [m, n] := by
    simp only [prod, Nat.mul_one]
    have hi := i.isLt; have hj := j.isLt
    have h1 : (i.val + 1) * n ≤ m * n := Nat.mul_le_mul_right n (by omega)
    have h2 : (i.val + 1) * n = i.val * n + n := by
      rw [Nat.add_mul, Nat.one_mul]
    omega
  simp [Mat.get, ofFn, ofData, hlt]

/-- matmul 逐項公式：`(A·B)ᵢⱼ = Σₚ Aᵢₚ·Bₚⱼ`。 -/
theorem get_matmul {m k n : Nat} (a : Mat m k Int) (b : Mat k n Int)
    (i : Fin m) (j : Fin n) :
    (a.matmul b).get i j = sumI (fun p =>
      if hp : p < k then a.get i ⟨p, hp⟩ * b.get ⟨p, hp⟩ j else 0) k := by
  unfold STensor.matmul
  rw [get_ofFn]
  have e1 : (i.val * n + j.val) / n = i.val := div_mul_add j.isLt
  have e2 : (i.val * n + j.val) % n = j.val := mod_mul_add j.isLt
  simp only [e1, e2]
  rw [foldl_range_eq_sumI]
  apply sumI_congr
  intro p hp
  simp [hp, Mat.get]

/-- 轉置逐項公式。 -/
theorem get_transpose {m n : Nat} (a : Mat m n Int)
    (i : Fin n) (j : Fin m) :
    a.transpose.get i j = a.get j i := by
  unfold STensor.transpose
  rw [get_ofFn]
  have e1 : (i.val * m + j.val) % m = j.val := mod_mul_add j.isLt
  have e2 : (i.val * m + j.val) / m = i.val := div_mul_add j.isLt
  simp [Mat.get, e1, e2]

theorem transpose_transpose {m n : Nat} (a : Mat m n Int) :
    a.transpose.transpose = a := by
  apply mat_ext; intro i j
  rw [get_transpose, get_transpose]

/-- `(AB)ᵀ = BᵀAᵀ`。 -/
theorem transpose_matmul {m k n : Nat} (a : Mat m k Int) (b : Mat k n Int) :
    (a.matmul b).transpose = b.transpose.matmul a.transpose := by
  apply mat_ext; intro i j
  rw [get_transpose, get_matmul, get_matmul]
  apply sumI_congr
  intro p hp
  simp only [hp, dite_eq_left]
  rw [get_transpose, get_transpose, Int.mul_comm]

theorem get_zeros {m n : Nat} (i : Fin m) (j : Fin n) :
    Mat.get (zeros [m, n] : Mat m n Int) i j = 0 := by
  have hlt : i.val * n + j.val < prod [m, n] := by
    simp only [prod, Nat.mul_one]
    have hi := i.isLt; have hj := j.isLt
    have h1 : (i.val + 1) * n ≤ m * n := Nat.mul_le_mul_right n (by omega)
    have h2 : (i.val + 1) * n = i.val * n + n := by
      rw [Nat.add_mul, Nat.one_mul]
    omega
  show (zeros [m, n]).val.data[i.val * n + j.val]! = 0
  simp [zeros, full, ofFn, ofData, hlt]

theorem matmul_zero_right {m k n : Nat} (a : Mat m k Int) :
    a.matmul (zeros [k, n]) = zeros [m, n] := by
  apply mat_ext; intro i j
  rw [get_matmul]
  rw [get_zeros]
  apply sumI_eq_zero
  intro p hp
  simp only [hp, dite_eq_left]
  rw [get_zeros]; omega

theorem matmul_zero_left {m k n : Nat} (b : Mat k n Int) :
    (zeros [m, k]).matmul b = zeros [m, n] := by
  apply mat_ext; intro i j
  rw [get_matmul]
  rw [get_zeros]
  apply sumI_eq_zero
  intro p hp
  simp only [hp, dite_eq_left]
  rw [get_zeros]; omega

/-- Int 單位矩陣（`STensor.eye` 是 Float 版，這是精確算術版）。 -/
def eyeI (n : Nat) : Mat n n Int :=
  ofFn fun idx => if idx.val / n = idx.val % n then 1 else 0

theorem get_eyeI {n : Nat} (i j : Fin n) :
    (eyeI n).get i j = if i = j then 1 else 0 := by
  unfold eyeI
  rw [get_ofFn]
  have e1 : (i.val * n + j.val) / n = i.val := div_mul_add j.isLt
  have e2 : (i.val * n + j.val) % n = j.val := mod_mul_add j.isLt
  simp only [e1, e2]
  by_cases h : i = j
  · subst h; simp
  · have h' : i.val ≠ j.val := fun hv => h (Fin.ext hv)
    simp [h, h']

/-- δ 求和：`Σₚ δᵢₚ·f p = f i`。 -/
theorem sumI_delta_mul {k : Nat} (i : Fin k) (f : Nat → Int) :
    sumI (fun p => (if i.val = p then 1 else 0) * f p) k = f i.val := by
  induction k with
  | zero => exact absurd i.isLt (by omega)
  | succ k ih =>
    simp only [sumI]
    by_cases hik : i.val = k
    · have hz : sumI (fun p => (if i.val = p then (1:Int) else 0) * f p) k = 0 := by
        apply sumI_eq_zero
        intro p hp
        simp [show i.val ≠ p by omega]
      rw [hz]
      simp [hik]
    · have hi : i.val < k := by have := i.isLt; omega
      rw [ih ⟨i.val, hi⟩]
      simp [hik]

theorem sumI_mul_delta {k : Nat} (j : Fin k) (f : Nat → Int) :
    sumI (fun p => f p * (if p = j.val then 1 else 0)) k = f j.val := by
  have h := sumI_delta_mul j f
  rw [← h]
  apply sumI_congr
  intro p _
  by_cases hp : p = j.val
  · simp [hp]
  · simp [hp, show ¬ (j.val = p) from fun h => hp h.symm]

theorem matmul_eyeI {m n : Nat} (a : Mat m n Int) :
    a.matmul (eyeI n) = a := by
  apply mat_ext; intro i j
  rw [get_matmul]
  have h := sumI_mul_delta j (fun p =>
    if hp : p < n then a.get i ⟨p, hp⟩ else 0)
  simp only [j.isLt, dite_eq_left] at h
  rw [← h]
  apply sumI_congr
  intro p hp
  simp only [hp, dite_eq_left, get_eyeI]
  by_cases hpj : ⟨p, hp⟩ = j
  · simp [show p = j.val from congrArg Fin.val hpj]
  · have h' : p ≠ j.val := fun hv => hpj (Fin.ext hv)
    simp [hpj, h']

theorem eyeI_matmul {m n : Nat} (a : Mat m n Int) :
    (eyeI m).matmul a = a := by
  apply mat_ext; intro i j
  rw [get_matmul]
  have h := sumI_delta_mul i (fun p =>
    if hp : p < m then a.get ⟨p, hp⟩ j else 0)
  simp only [i.isLt, dite_eq_left] at h
  rw [← h]
  apply sumI_congr
  intro p hp
  simp only [hp, dite_eq_left, get_eyeI]
  by_cases hip : i = ⟨p, hp⟩
  · simp [hip]
  · have h' : i.val ≠ p := fun hv => hip (Fin.ext hv)
    simp [hip, h']


/-! ### 啟動函數（精確算術版）

`STensor.relu` 是 Float 版；這裡是同一形狀的 Int/Rat 版，
性質可完整證明。 -/

/-- Int ReLU：`max x 0`。 -/
def reluI (x : Int) : Int := if 0 < x then x else 0

/-- Rat ReLU。 -/
def reluR (x : Rat) : Rat := if 0 < x then x else 0

theorem reluI_nonneg (x : Int) : 0 ≤ reluI x := by
  unfold reluI; by_cases h : 0 < x <;> simp [h] <;> omega

theorem reluI_idempotent (x : Int) : reluI (reluI x) = reluI x := by
  unfold reluI
  by_cases h : 0 < x <;> simp [h]

theorem reluI_add_reluI_neg (x : Int) :
    reluI x + reluI (-x) = absI x := by
  unfold reluI absI
  by_cases h1 : 0 < x <;> by_cases h2 : 0 < -x <;> by_cases h3 : 0 ≤ x <;>
    simp [h1, h2, h3] <;> omega

theorem reluI_sub_reluI_neg (x : Int) :
    reluI x - reluI (-x) = x := by
  unfold reluI
  by_cases h1 : 0 < x <;> by_cases h2 : 0 < -x <;> simp [h1, h2] <;> omega

theorem reluI_mono {x y : Int} (h : x ≤ y) : reluI x ≤ reluI y := by
  unfold reluI
  by_cases h1 : 0 < x <;> by_cases h2 : 0 < y <;> simp [h1, h2] <;> omega

/-- ReLU 是 1-Lipschitz：`|relu x - relu y| ≤ |x - y|`。 -/
theorem reluI_lipschitz (x y : Int) :
    absI (reluI x - reluI y) ≤ absI (x - y) := by
  unfold reluI absI
  by_cases h1 : 0 < x <;> by_cases h2 : 0 < y <;>
    by_cases h3 : 0 ≤ (if 0 < x then x else 0) - (if 0 < y then y else 0) <;>
    by_cases h4 : 0 ≤ x - y <;> simp [h1, h2, h3, h4] <;> omega

theorem reluR_nonneg (x : Rat) : 0 ≤ reluR x := by
  unfold reluR; by_cases h : 0 < x <;> simp [h] <;> grind

theorem reluR_idempotent (x : Rat) : reluR (reluR x) = reluR x := by
  unfold reluR; by_cases h : 0 < x <;> simp [h]

theorem reluR_add_reluR_neg (x : Rat) :
    reluR x + reluR (-x) = absR x := by
  unfold reluR absR
  by_cases h1 : 0 < x <;> by_cases h2 : 0 < -x <;> by_cases h3 : 0 ≤ x <;>
    simp [h1, h2, h3] <;> grind

theorem reluR_le_absR (x : Rat) : reluR x ≤ absR x := by
  unfold reluR
  by_cases h : 0 < x
  · simp [h]; exact le_absR x
  · simp [h]; exact absR_nonneg x

theorem absR_reluR (x : Rat) : absR (reluR x) = reluR x :=
  absR_of_nonneg (reluR_nonneg x)

theorem reluR_mono {x y : Rat} (h : x ≤ y) : reluR x ≤ reluR y := by
  unfold reluR
  by_cases h1 : 0 < x <;> by_cases h2 : 0 < y <;> simp [h1, h2] <;> grind

/-- Rat ReLU 1-Lipschitz。 -/
theorem reluR_lipschitz (x y : Rat) :
    absR (reluR x - reluR y) ≤ absR (x - y) := by
  unfold reluR absR
  by_cases h1 : 0 < x <;> by_cases h2 : 0 < y <;>
    by_cases h3 : 0 ≤ (if 0 < x then x else 0) - (if 0 < y then y else 0) <;>
    by_cases h4 : 0 ≤ x - y <;> simp [h1, h2, h3, h4] <;> grind

/-- 張量版 ReLU（Int）：逐元素非負、冪等。 -/
def reluTensor {s : List Nat} (a : STensor s Int) : STensor s Int :=
  a.map reluI

theorem reluTensor_nonneg {s : List Nat} (a : STensor s Int)
    (i : Fin (prod s)) : 0 ≤ (reluTensor a).getFlat i := by
  unfold reluTensor; rw [getFlat_map]; exact reluI_nonneg _

theorem reluTensor_idempotent {s : List Nat} (a : STensor s Int) :
    reluTensor (reluTensor a) = reluTensor a := by
  apply ext; intro i
  unfold reluTensor
  rw [getFlat_map, getFlat_map, reluI_idempotent]

/-- Clip：限制在 [lo, hi]，輸出界可證。 -/
def clipR (lo hi x : Rat) : Rat := max lo (min x hi)

theorem clipR_le {lo hi x : Rat} (h : lo ≤ hi) : clipR lo hi x ≤ hi := by
  unfold clipR; grind

theorem le_clipR {lo hi x : Rat} (_h : lo ≤ hi) : lo ≤ clipR lo hi x := by
  unfold clipR; grind

theorem clipR_of_mem {lo hi x : Rat} (h1 : lo ≤ x) (h2 : x ≤ hi) :
    clipR lo hi x = x := by
  unfold clipR; grind

/-! ### Softmax 正規化（Rat）

真正的 softmax 權重是 `exp xᵢ > 0`；exp 在 Rat 上不存在，
但 softmax 的核心性質——輸出為正、總和為 1、每項 ≤ 1——
只依賴「權重為正」這一點。`normalize` 把這層抽象出來證明；
Float 版 `softmaxRows` 的 exp 權重滿足正性前提（執行期事實），
故性質在精確算術語意下成立。 -/

/-- 向量元素和（Rat）。 -/
def vecSum {n : Nat} (v : Vec n Rat) : Rat :=
  sumR (fun p => if hp : p < n then v.getVec ⟨p, hp⟩ else 0) n

/-- 正權重正規化：`wᵢ / Σw`。 -/
def normalize {n : Nat} (w : Vec n Rat) : Vec n Rat :=
  Vec.ofFn fun i => w.getVec i / vecSum w

theorem getVec_ofFn {n : Nat} (f : Fin n → Rat) (i : Fin n) :
    (Vec.ofFn f).getVec i = f i := by
  simp [Vec.ofFn, getVec, getFlat, ofData]

theorem vecSum_pos {n : Nat} (hn : 0 < n) (w : Vec n Rat)
    (h : ∀ i, 0 < w.getVec i) : 0 < vecSum w := by
  unfold vecSum
  apply sumR_pos hn
  intro p hp
  simp [hp, h ⟨p, hp⟩]

theorem normalize_pos {n : Nat} (hn : 0 < n) (w : Vec n Rat)
    (h : ∀ i, 0 < w.getVec i) (i : Fin n) :
    0 < (normalize w).getVec i := by
  unfold normalize
  rw [getVec_ofFn]
  exact div_pos_of_pos (h i) (vecSum_pos hn w h)

theorem normalize_le_one {n : Nat} (hn : 0 < n) (w : Vec n Rat)
    (h : ∀ i, 0 < w.getVec i) (i : Fin n) :
    (normalize w).getVec i ≤ 1 := by
  unfold normalize
  rw [getVec_ofFn]
  apply div_le_one_of_le (vecSum_pos hn w h)
  unfold vecSum
  have hle := le_sumR (f := fun p =>
    if hp : p < n then w.getVec ⟨p, hp⟩ else 0) (k := n) (i := i.val)
    i.isLt (fun p hp => by simp [hp]; exact Rat.le_of_lt (h ⟨p, hp⟩))
  simp [i.isLt] at hle
  exact hle

/-- **Softmax 核心性質**：正規化後總和恰為 1。 -/
theorem vecSum_normalize {n : Nat} (hn : 0 < n) (w : Vec n Rat)
    (h : ∀ i, 0 < w.getVec i) : vecSum (normalize w) = 1 := by
  unfold vecSum normalize
  have hcong : sumR (fun p =>
        (if hp : p < n then (Vec.ofFn fun i => w.getVec i / vecSum w).getVec ⟨p, hp⟩
         else 0)) n
      = sumR (fun p =>
        (if hp : p < n then w.getVec ⟨p, hp⟩ else 0) / vecSum w) n := by
    apply sumR_congr
    intro p hp
    simp [hp, getVec_ofFn]
  rw [hcong, sumR_div_const]
  have hpos := vecSum_pos hn w h
  have hne : vecSum w ≠ 0 := by grind
  have hsum : sumR (fun p => if hp : p < n then w.getVec ⟨p, hp⟩ else 0) n
      = vecSum w := rfl
  rw [hsum, Rat.div_def, Rat.mul_inv_cancel _ hne]

/-! ### 代數 sigmoid 界

`σ(x) = x / (1 + |x|)` 是無 exp 的 sigmoid 形函數：
值域 (-1, 1)、σ(0)=0、保號。 -/

def sigmoidR (x : Rat) : Rat := x / (1 + absR x)

theorem sigmoidR_zero : sigmoidR 0 = 0 := by
  unfold sigmoidR absR; simp [Rat.div_def]

theorem sigmoidR_lt_one (x : Rat) : sigmoidR x < 1 := by
  unfold sigmoidR
  apply div_lt_one_of_lt (by have := absR_nonneg x; grind)
  have h1 := le_absR x
  grind

theorem neg_one_lt_sigmoidR (x : Rat) : -1 < sigmoidR x := by
  unfold sigmoidR
  have hden : (0:Rat) < 1 + absR x := by
    have := absR_nonneg x; grind
  rw [show (-1 : Rat) = -(1 + absR x) / (1 + absR x) by
    rw [Rat.div_def]
    have hne : (1 + absR x) ≠ 0 := by grind
    grind [Rat.mul_inv_cancel (1 + absR x) hne]]
  rw [Rat.div_lt_iff hden]
  have hne : (1 + absR x) ≠ 0 := by grind
  have hcancel : x / (1 + absR x) * (1 + absR x) = x := by
    rw [Rat.div_def, Rat.mul_assoc, Rat.inv_mul_cancel _ hne, Rat.mul_one]
  rw [hcancel]
  have h1 := neg_le_absR x
  grind

theorem sigmoidR_nonneg_of_nonneg {x : Rat} (h : 0 ≤ x) :
    0 ≤ sigmoidR x := by
  unfold sigmoidR
  exact div_nonneg_of_nonneg h (by have := absR_nonneg x; grind)


/-! ### 線性層輸出界與 MLP 魯棒性（Rat）

旗艦案例：小型網路的輸出範圍與輸入擾動魯棒性。
`matvec` 是與 Float 版共用的泛型實作，這裡在 Rat 上證明。 -/

/-- matvec 逐項公式（Rat）。 -/
theorem getVec_matvec {m n : Nat} (a : Mat m n Rat) (v : Vec n Rat)
    (i : Fin m) :
    (a.matvec v).getVec i = sumR (fun p =>
      if hp : p < n then a.get i ⟨p, hp⟩ * v.getVec ⟨p, hp⟩ else 0) n := by
  unfold STensor.matvec
  rw [getVec_ofFn, foldl_range_eq_sumR]
  apply sumR_congr
  intro p hp
  have hb : p < v.val.data.size := by
    rw [v.valid]; simp [prod]; exact hp
  simp [hp, Mat.get, getVec, getFlat, getElem!_pos v.val.data p hb]

/-- 線性層輸出界：`|Wᵢⱼ| ≤ w`、`|xⱼ| ≤ B` ⇒ `|(Wx)ᵢ| ≤ n·w·B`。 -/
theorem matvec_abs_le {m n : Nat} (a : Mat m n Rat) (v : Vec n Rat)
    {w B : Rat} (hw : 0 ≤ w) (_hB : 0 ≤ B)
    (hW : ∀ i j, absR (a.get i j) ≤ w)
    (hv : ∀ j, absR (v.getVec j) ≤ B) (i : Fin m) :
    absR ((a.matvec v).getVec i) ≤ (n : Rat) * w * B := by
  rw [getVec_matvec]
  refine Rat.le_trans (absR_sumR_le _ _) ?_
  refine Rat.le_trans (sumR_le_const (c := w * B) ?_) ?_
  · intro p hp
    simp only [hp, dite_eq_left]
    rw [absR_mul]
    have h1 := hW i ⟨p, hp⟩
    have h2 := hv ⟨p, hp⟩
    have ha := absR_nonneg (a.get i ⟨p, hp⟩)
    have hb := absR_nonneg (v.getVec ⟨p, hp⟩)
    have step1 : absR (a.get i ⟨p, hp⟩) * absR (v.getVec ⟨p, hp⟩)
        ≤ w * absR (v.getVec ⟨p, hp⟩) :=
      Rat.mul_le_mul_of_nonneg_right h1 hb
    have step2 : w * absR (v.getVec ⟨p, hp⟩) ≤ w * B :=
      Rat.mul_le_mul_of_nonneg_left h2 hw
    exact Rat.le_trans step1 step2
  · grind

/-- 線性層擾動界：輸入每座標差 ≤ ε ⇒ 輸出差 ≤ n·w·ε。 -/
theorem matvec_perturb_le {m n : Nat} (a : Mat m n Rat)
    (x y : Vec n Rat) {w ε : Rat} (hw : 0 ≤ w) (_hε : 0 ≤ ε)
    (hW : ∀ i j, absR (a.get i j) ≤ w)
    (hxy : ∀ j, absR (x.getVec j - y.getVec j) ≤ ε) (i : Fin m) :
    absR ((a.matvec x).getVec i - (a.matvec y).getVec i)
      ≤ (n : Rat) * w * ε := by
  rw [getVec_matvec, getVec_matvec, ← sumR_sub]
  refine Rat.le_trans (absR_sumR_le _ _) ?_
  refine Rat.le_trans (sumR_le_const (c := w * ε) ?_) ?_
  · intro p hp
    have hterm : (if hp : p < n then a.get i ⟨p, hp⟩ * x.getVec ⟨p, hp⟩ else 0)
        - (if hp : p < n then a.get i ⟨p, hp⟩ * y.getVec ⟨p, hp⟩ else 0)
        = a.get i ⟨p, hp⟩ * (x.getVec ⟨p, hp⟩ - y.getVec ⟨p, hp⟩) := by
      simp only [hp, dite_eq_left]; grind
    rw [hterm, absR_mul]
    have h1 := hW i ⟨p, hp⟩
    have h2 := hxy ⟨p, hp⟩
    have hb := absR_nonneg (x.getVec ⟨p, hp⟩ - y.getVec ⟨p, hp⟩)
    exact Rat.le_trans
      (Rat.mul_le_mul_of_nonneg_right h1 hb)
      (Rat.mul_le_mul_of_nonneg_left h2 hw)
  · grind

/-- 向量版 ReLU（Rat）。 -/
def reluVec {n : Nat} (v : Vec n Rat) : Vec n Rat :=
  Vec.ofFn fun i => reluR (v.getVec i)

theorem getVec_reluVec {n : Nat} (v : Vec n Rat) (i : Fin n) :
    (reluVec v).getVec i = reluR (v.getVec i) := by
  unfold reluVec; rw [getVec_ofFn]

/-- 兩層 MLP（無 bias）：`W₂ · relu(W₁ · x)`。 -/
def mlp2 {n m k : Nat} (w1 : Mat m n Rat) (w2 : Mat k m Rat)
    (x : Vec n Rat) : Vec k Rat :=
  w2.matvec (reluVec (w1.matvec x))


theorem reluVec_matvec_abs_le {n m : Nat} (w1 : Mat m n Rat) (x : Vec n Rat)
    {a B : Rat} (ha : 0 ≤ a) (hB : 0 ≤ B)
    (hW1 : ∀ i j, absR (w1.get i j) ≤ a)
    (hx : ∀ j, absR (x.getVec j) ≤ B) (j : Fin m) :
    absR ((reluVec (w1.matvec x)).getVec j) ≤ (n : Rat) * a * B := by
  calc absR ((reluVec (w1.matvec x)).getVec j)
      = absR (reluR ((w1.matvec x).getVec j)) := by rw [getVec_reluVec]
    _ = reluR ((w1.matvec x).getVec j) := absR_reluR _
    _ ≤ absR ((w1.matvec x).getVec j) := reluR_le_absR _
    _ ≤ (n : Rat) * a * B := matvec_abs_le w1 x ha hB hW1 hx j

theorem reluVec_matvec_perturb_le {n m : Nat} (w1 : Mat m n Rat)
    (x y : Vec n Rat) {a ε : Rat} (ha : 0 ≤ a) (hε : 0 ≤ ε)
    (hW1 : ∀ i j, absR (w1.get i j) ≤ a)
    (hxy : ∀ j, absR (x.getVec j - y.getVec j) ≤ ε) (j : Fin m) :
    absR ((reluVec (w1.matvec x)).getVec j
      - (reluVec (w1.matvec y)).getVec j) ≤ (n : Rat) * a * ε := by
  calc absR ((reluVec (w1.matvec x)).getVec j
        - (reluVec (w1.matvec y)).getVec j)
      = absR (reluR ((w1.matvec x).getVec j)
          - reluR ((w1.matvec y).getVec j)) := by
        rw [getVec_reluVec, getVec_reluVec]
    _ ≤ absR ((w1.matvec x).getVec j - (w1.matvec y).getVec j) :=
        reluR_lipschitz _ _
    _ ≤ (n : Rat) * a * ε := matvec_perturb_le w1 x y ha hε hW1 hxy j

/-- **MLP 輸出界**：輸入界 B、權重界 w₁/w₂ ⇒
    輸出每座標 `≤ m·w₂·(n·w₁·B)`。 -/
theorem mlp2_abs_le {n m k : Nat} (w1 : Mat m n Rat) (w2 : Mat k m Rat)
    (x : Vec n Rat) {a b B : Rat} (ha : 0 ≤ a) (hb : 0 ≤ b) (hB : 0 ≤ B)
    (hW1 : ∀ i j, absR (w1.get i j) ≤ a)
    (hW2 : ∀ i j, absR (w2.get i j) ≤ b)
    (hx : ∀ j, absR (x.getVec j) ≤ B) (i : Fin k) :
    absR ((mlp2 w1 w2 x).getVec i)
      ≤ (m : Rat) * b * ((n : Rat) * a * B) := by
  have hn : (0:Rat) ≤ (n : Rat) := Rat.natCast_nonneg
  have hbound : 0 ≤ (n : Rat) * a * B :=
    Rat.mul_nonneg (Rat.mul_nonneg hn ha) hB
  exact matvec_abs_le w2 (reluVec (w1.matvec x)) hb hbound hW2
    (fun j => reluVec_matvec_abs_le w1 x ha hB hW1 hx j) i

/-- **MLP 魯棒性**：輸入擾動每座標 ≤ ε ⇒ 輸出變化
    `≤ m·w₂·(n·w₁·ε)`（Lipschitz 界，L = m·w₂·n·w₁）。 -/
theorem mlp2_perturb_le {n m k : Nat} (w1 : Mat m n Rat) (w2 : Mat k m Rat)
    (x y : Vec n Rat) {a b ε : Rat} (ha : 0 ≤ a) (hb : 0 ≤ b) (hε : 0 ≤ ε)
    (hW1 : ∀ i j, absR (w1.get i j) ≤ a)
    (hW2 : ∀ i j, absR (w2.get i j) ≤ b)
    (hxy : ∀ j, absR (x.getVec j - y.getVec j) ≤ ε) (i : Fin k) :
    absR ((mlp2 w1 w2 x).getVec i - (mlp2 w1 w2 y).getVec i)
      ≤ (m : Rat) * b * ((n : Rat) * a * ε) := by
  have hn : (0:Rat) ≤ (n : Rat) := Rat.natCast_nonneg
  have hbound : 0 ≤ (n : Rat) * a * ε :=
    Rat.mul_nonneg (Rat.mul_nonneg hn ha) hε
  exact matvec_perturb_le w2 (reluVec (w1.matvec x)) (reluVec (w1.matvec y))
    hb hbound hW2
    (fun j => reluVec_matvec_perturb_le w1 x y ha hε hW1 hxy j) i

/-! ### 梯度正確性與訓練一步收縮（Rat） -/

/-- 二次損失 `L(w) = (w - a)²`。 -/
def quadLoss (a w : Rat) : Rat := (w - a) * (w - a)

/-- 梯度公式的精確展開：`L(w+h) = L(w) + 2(w-a)h + h²`
    （一階係數即梯度 `2(w-a)`，無近似）。 -/
theorem quadLoss_expand (a w h : Rat) :
    quadLoss a (w + h) = quadLoss a w + 2 * (w - a) * h + h * h := by
  unfold quadLoss; grind

theorem quadLoss_nonneg (a w : Rat) : 0 ≤ quadLoss a w := by
  unfold quadLoss
  by_cases h : 0 ≤ w - a
  · exact Rat.mul_nonneg h h
  · have h' : 0 ≤ -(w - a) := by grind
    have := Rat.mul_nonneg h' h'
    grind

/-- 梯度下降一步（步長 η=1/4）：損失恰縮為 1/4。
    `w' = w - (1/4)·∇L(w)`，`∇L(w) = 2(w-a)`。 -/
theorem quadLoss_gd_step (a w : Rat) :
    quadLoss a (w - (1/4) * (2 * (w - a))) = (1/4) * quadLoss a w := by
  unfold quadLoss; grind

/-- 一般步長：`L(w - η·∇L) = (1-2η)²·L(w)`，故 `0<η<1` 時嚴格下降
    （除非已在最優點）。 -/
theorem quadLoss_gd_general (a w η : Rat) :
    quadLoss a (w - η * (2 * (w - a)))
      = (1 - 2 * η) * (1 - 2 * η) * quadLoss a w := by
  unfold quadLoss; grind

theorem quadLoss_gd_descent {a w η : Rat} (hη1 : 0 < η) (hη2 : η < 1)
    (hw : w ≠ a) :
    quadLoss a (w - η * (2 * (w - a))) < quadLoss a w := by
  rw [quadLoss_gd_general]
  have hpos : 0 < quadLoss a w := by
    unfold quadLoss
    by_cases h : 0 < w - a
    · exact Rat.mul_pos h h
    · have h' : 0 < -(w - a) := by grind
      have := Rat.mul_pos h' h'
      grind
  have hcoef : (1 - 2 * η) * (1 - 2 * η) < 1 := by
    have h1 : (1 - 2 * η) * (1 - 2 * η) - 1 = -4 * η * (1 - η) := by grind
    have h2 : 0 < η * (1 - η) := Rat.mul_pos hη1 (by grind)
    grind
  have hcoef0 : 0 ≤ (1 - 2 * η) * (1 - 2 * η) := by
    by_cases h : 0 ≤ 1 - 2 * η
    · exact Rat.mul_nonneg h h
    · have h' : 0 ≤ -(1 - 2 * η) := by grind
      have := Rat.mul_nonneg h' h'
      grind
  calc (1 - 2 * η) * (1 - 2 * η) * quadLoss a w
      < 1 * quadLoss a w :=
        Rat.mul_lt_mul_of_pos_right hcoef hpos
    _ = quadLoss a w := by grind

/-- 線性迴歸損失（單參數）：`L(w) = Σᵢ (w·xᵢ - yᵢ)²`。 -/
def linRegLoss {n : Nat} (xs ys : Vec n Rat) (w : Rat) : Rat :=
  sumR (fun p => if hp : p < n then
    (w * xs.getVec ⟨p, hp⟩ - ys.getVec ⟨p, hp⟩)
      * (w * xs.getVec ⟨p, hp⟩ - ys.getVec ⟨p, hp⟩) else 0) n

/-- 線性迴歸梯度的精確展開：
    `L(w+h) = L(w) + h·G + h²·H`，其中
    `G = 2·Σ xᵢ(w·xᵢ - yᵢ)`（梯度）、`H = Σ xᵢ²`（Hessian/2）。 -/
theorem linRegLoss_expand {n : Nat} (xs ys : Vec n Rat) (w h : Rat) :
    linRegLoss xs ys (w + h)
      = linRegLoss xs ys w
        + h * (2 * sumR (fun p => if hp : p < n then
            xs.getVec ⟨p, hp⟩ * (w * xs.getVec ⟨p, hp⟩ - ys.getVec ⟨p, hp⟩)
            else 0) n)
        + h * h * sumR (fun p => if hp : p < n then
            xs.getVec ⟨p, hp⟩ * xs.getVec ⟨p, hp⟩ else 0) n := by
  unfold linRegLoss
  have hterm : ∀ p, p < n →
      (if hp : p < n then
        ((w + h) * xs.getVec ⟨p, hp⟩ - ys.getVec ⟨p, hp⟩)
          * ((w + h) * xs.getVec ⟨p, hp⟩ - ys.getVec ⟨p, hp⟩) else 0)
      = (if hp : p < n then
          (w * xs.getVec ⟨p, hp⟩ - ys.getVec ⟨p, hp⟩)
            * (w * xs.getVec ⟨p, hp⟩ - ys.getVec ⟨p, hp⟩) else 0)
        + h * (2 * (if hp : p < n then
            xs.getVec ⟨p, hp⟩ * (w * xs.getVec ⟨p, hp⟩ - ys.getVec ⟨p, hp⟩)
            else 0))
        + h * h * (if hp : p < n then
            xs.getVec ⟨p, hp⟩ * xs.getVec ⟨p, hp⟩ else 0) := by
    intro p hp
    simp only [hp, dite_eq_left]
    grind
  rw [sumR_congr hterm, sumR_add, sumR_add, ← sumR_mul_const,
    ← sumR_mul_const, ← sumR_mul_const]

/-! ### 量化誤差界（Rat，連動 roadmap8 #4b int8） -/

/-- 格點量化（floor 版）：`q = s·⌊x/s⌋`，格距 s。 -/
def quantizeFloor (s x : Rat) : Rat := s * ((x / s).floor : Rat)

/-- **量化誤差界**：`0 ≤ x - q < s`（誤差小於一格）。 -/
theorem quantizeFloor_error {s x : Rat} (hs : 0 < s) :
    0 ≤ x - quantizeFloor s x ∧ x - quantizeFloor s x < s := by
  unfold quantizeFloor
  have h1 : ((x / s).floor : Rat) ≤ x / s := Rat.floor_le _
  have h2 : x / s < ((x / s).floor + 1 : Int) := Rat.lt_floor_add_one _
  have h2' : x / s < (x / s).floor + 1 := by
    have hcast : (((x / s).floor + 1 : Int) : Rat)
        = ((x / s).floor : Rat) + 1 := by simp
    rwa [hcast] at h2
  have hs' : s ≠ 0 := by grind
  have hx : s * (x / s) = x := by
    rw [Rat.div_def]
    have hcomm : s * (x * s⁻¹) = x * (s * s⁻¹) := by grind
    rw [hcomm, Rat.mul_inv_cancel _ hs', Rat.mul_one]
  constructor
  · have := Rat.mul_le_mul_of_nonneg_left h1 (by grind : (0:Rat) ≤ s)
    grind
  · have hlt : s * (x / s) < s * ((x / s).floor + 1) :=
      Rat.mul_lt_mul_of_pos_left h2' hs
    grind

/-- 格點量化（round-to-nearest 版）：`q = s·⌊x/s + 1/2⌋`。 -/
def quantizeRound (s x : Rat) : Rat :=
  s * ((x / s + 1 / 2).floor : Rat)

/-- **round 量化誤差界**：`|x - q| ≤ s/2`（半格）。 -/
theorem quantizeRound_error {s x : Rat} (hs : 0 < s) :
    absR (x - quantizeRound s x) ≤ s / 2 := by
  have h := quantizeFloor_error (s := s) (x := x + s / 2) hs
  have heq : quantizeFloor s (x + s / 2) = quantizeRound s x := by
    unfold quantizeFloor quantizeRound
    have hs' : s ≠ 0 := by grind
    have hdiv : (x + s / 2) / s = x / s + 1 / 2 := by
      rw [Rat.div_def, Rat.div_def]
      have h1 : (s / 2) * s⁻¹ = 1 / 2 := by
        rw [Rat.div_def, Rat.div_def]
        grind [Rat.mul_inv_cancel s hs']
      grind
    rw [hdiv]
  rw [heq] at h
  apply absR_le <;> grind

end Verified
end Tensor

/-! ## Axiom 足跡（2026-12-12 量測，見 tests/VerifiedCheck.lean）

`#print axioms` 實測僅標準公理子集（propext / Classical.choice /
Quot.sound），無 sorryAx、無自訂 axiom。完整輸出由
VerifiedCheck 執行時印出。
-/
