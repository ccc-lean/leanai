import CH.SR

/-!
# Subject reduction 的具體示範

X = tt ∧ (tt ∨ tt)，Y = (tt ∨ tt) ∧ tt。
函數 λp. (snd p, fst p) 的型別為 X → Y。把它套用到 (unit, inl unit)，
每一步化簡後都用 subject_reduction 確認型別仍是 Y。
-/

namespace CH

open Fm Tm

def X : Fm := conj tt (disj tt tt)
def Y : Fm := conj (disj tt tt) tt

def swapLam : Tm := lam (pair (snd (var 0)) (fst (var 0)))
def arg : Tm := pair unit (inl unit)

-- 函數的型別判斷
def ex_fun : HasType [] swapLam (imp X Y) :=
  .lam (.pair (.snd (.var rfl)) (.fst (.var rfl)))

-- 引數的型別判斷
def ex_arg : HasType [] arg X :=
  .pair .unit (.inl .unit)

-- 應用的型別判斷
def ex_app : HasType [] (app swapLam arg) Y := .app ex_fun ex_arg

-- 第一步：β 化簡（替換後得到 pair (snd arg) (fst arg)）
def step1 : Step (app swapLam arg) (pair (snd arg) (fst arg)) := Step.beta _ _

-- 第二步：第一個分量的 snd 化簡為 inl unit
def step2 : Step (pair (snd arg) (fst arg)) (pair (inl unit) (fst arg)) :=
  Step.cPairL _ (Step.sndβ _ _)

-- 第三步：第二個分量的 fst 化簡為 unit
def step3 : Step (pair (inl unit) (fst arg)) (pair (inl unit) unit) :=
  Step.cPairR _ (Step.fstβ _ _)

-- 每一步之後，型別仍是 Y（由 subject reduction 保證）
def t1 : HasType [] (pair (snd arg) (fst arg)) Y := subject_reduction step1 ex_app
def t2 : HasType [] (pair (inl unit) (fst arg)) Y := subject_reduction step2 t1
def t3 : HasType [] (pair (inl unit) unit) Y := subject_reduction step3 t2

#print axioms subject_reduction
#print axioms t3

end CH
