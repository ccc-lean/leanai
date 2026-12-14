import CH.Core

/-!
# 程式的執行語意與示範

求值器以燃料限制遞迴深度。範例：從證明 A ∧ B → B ∧ A 抽取程式，並執行它。
-/

namespace CH

inductive Val where
  | unit
  | pair (a b : Val)
  | inl (a : Val)
  | inr (a : Val)
  | clo (body : Tm) (env : List Val)
  deriving Repr, BEq

def fstV : Val → Option Val
  | .pair a _ => some a
  | _ => none

def sndV : Val → Option Val
  | .pair _ b => some b
  | _ => none

/-- 大步語意求值（燃料 n）。環境以 de Bruijn 索引存取。 -/
def eval : Nat → List Val → Tm → Option Val
  | 0, _, _ => none
  | n + 1, env, t =>
    match t with
    | .var i => env[i]?
    | .unit => some .unit
    | .abort _ => none
    | .pair s u => (eval n env s).bind (fun a => (eval n env u).map (fun b => .pair a b))
    | .fst u => (eval n env u).bind fstV
    | .snd u => (eval n env u).bind sndV
    | .inl u => (eval n env u).map .inl
    | .inr u => (eval n env u).map .inr
    | .caseOf s l r =>
      (eval n env s).bind (fun v =>
        match v with
        | .inl a => eval n (a :: env) l
        | .inr b => eval n (b :: env) r
        | _ => none)
    | .lam u => some (.clo u env)
    | .app f a =>
      (eval n env f).bind (fun fv =>
        (eval n env a).bind (fun av =>
          match fv with
          | .clo body cenv => eval n (av :: cenv) body
          | _ => none))

/-- 從證明 A ∧ B → B ∧ A 抽取出的程式（自動產生，不是手寫）。 -/
def swapProof : Prv [] (.imp (.conj (.var 0) (.var 1)) (.conj (.var 1) (.var 0))) :=
  .impI (.conjI (.conjE2 (.ax 0 rfl)) (.conjE1 (.ax 0 rfl)))

def swapTerm : Tm := extract swapProof

#eval swapTerm
-- 型別正確性由定理 extract_typed 保證
#eval eval 100 [] (.app swapTerm (.pair (.unit) (.inl .unit)))

-- 驗證：抽取的程式交換數對的兩個分量
#guard eval 100 [] (.app swapTerm (.pair .unit (.inl .unit))) == some (.pair (.inl .unit) .unit)

-- 排中律的直覺主義版本沒有居住者：A ∨ ¬A 無法由空假設證明，這裡只示範 ∨ 的消去
def orComm : Prv [] (.imp (.disj (.var 0) (.var 1)) (.disj (.var 1) (.var 0))) :=
  .impI (.disjE (.ax 0 rfl)
    (.disjI2 (.ax 0 rfl))
    (.disjI1 (.ax 0 rfl)))

#eval extract orComm
#guard eval 100 [] (.app (extract orComm) (.inl .unit)) == some (.inr .unit)
#guard eval 100 [] (.app (extract orComm) (.inr .unit)) == some (.inl .unit)

end CH
