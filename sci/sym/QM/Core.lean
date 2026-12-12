import QM.Complex

/-!
# 量子力學核心：態、算符、測量、密度矩陣

- 態矢量 `Vec`（未必歸一化；機率與期望值會除以 ⟨ψ|ψ⟩）
- 算符 `Mat`；厄米、么正檢查
- 期望值 ⟨A⟩、變異數 ΔA²、測量機率、坍縮
- 密度矩陣 ρ = |ψ⟩⟨ψ|、純度、部分跡
- 常用算符：Pauli、CNOT、自旋 1/2 的 S_z、S_x、S_y
-/

namespace QM

open C

/-- 第 k 個基底態（維度 n）。 -/
def basisKet (n k : Nat) : Vec := (List.range n).map (fun i => if i == k then 1 else 0)

/-- 期望值 ⟨ψ|A|ψ⟩/⟨ψ|ψ⟩（取實部；對厄米算符為實數）。 -/
def expectation (ψ : Vec) (A : Mat) : Rat :=
  (vdot ψ (mapply A ψ)).re / vnormSq ψ

/-- 變異數 ⟨A²⟩ − ⟨A⟩²。 -/
def variance (ψ : Vec) (A : Mat) : Rat :=
  expectation ψ (mmul A A) - (expectation ψ A) * (expectation ψ A)

/-- 測量到基底態 φ 的機率 |⟨φ|ψ⟩|²/⟨ψ|ψ⟩。 -/
def probOf (ψ φ : Vec) : Rat := (vdot φ ψ).normSq / vnormSq ψ

/-- 坍縮後的（未歸一化）態：投影到 φ。 -/
def project (ψ φ : Vec) : Vec := φ.map (fun x => x * vdot φ ψ)

/-- 密度矩陣 ρ = |ψ⟩⟨ψ|。 -/
def density (ψ : Vec) : Mat := outer ψ ψ

/-- 歸一化純度 Tr(ρ²)/Tr(ρ)²。 -/
def purity (ρ : Mat) : Rat := (trace (mmul ρ ρ)).re / ((trace ρ).re * (trace ρ).re)

/-- 對第二個子系統（維度 dB）做部分跡，回傳 dA×dA 的約化密度矩陣。 -/
def partialTraceB (dA dB : Nat) (ρ : Mat) : Mat :=
  (List.range dA).map (fun a => (List.range dA).map (fun a' =>
    (List.range dB).foldl (fun acc b => acc + mget ρ (a * dB + b) (a' * dB + b)) 0))

/-! ## 常用算符 -/

def pauliI : Mat := [[1, 0], [0, 1]]
def pauliX : Mat := [[0, 1], [1, 0]]
def pauliY : Mat := [[0, -i], [i, 0]]
def pauliZ : Mat := [[1, 0], [0, -1]]

/-- 自旋 1/2 的 S = σ/2（精確有理數）。 -/
def spinHalf (σ : Mat) : Mat := mscale ⟨1/2, 0⟩ σ

/-- 受控非門 CNOT（第一位元為控制、第二位元為目標）。 -/
def cnot : Mat :=
  (List.range 4).map (fun i => (List.range 4).map (fun j =>
    let a := j / 2
    let b := j % 2
    let f := a * 2 + (b + a) % 2
    if i == f then 1 else 0))

/-- 基底態的字串標記，例如 ket 2 2 1 → "|01⟩"。 -/
def ketLabel (n k : Nat) : String := s!"|{k}⟩ (dim {n})"

end QM

namespace QM
/-- 向量的張量積。 -/
def kronVec (u v : Vec) : Vec := u.foldr (fun a acc => (v.map (fun b => a * b)) ++ acc) []
end QM
