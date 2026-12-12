import QM.Numeric
open QM QM.C

/-! 精確恆等式：全部用 #guard 檢驗，不符即編譯失敗。 -/

-- Pauli 代數
#guard mmul pauliX pauliX == pauliI
#guard mmul pauliY pauliY == pauliI
#guard mmul pauliZ pauliZ == pauliI
#guard mmul pauliX pauliY == mscale i pauliZ                 -- σxσy = iσz
#guard comm pauliX pauliY == mscale ⟨0, 2⟩ pauliZ            -- [σx,σy] = 2iσz
#guard comm pauliY pauliZ == mscale ⟨0, 2⟩ pauliX
#guard comm pauliZ pauliX == mscale ⟨0, 2⟩ pauliY
#guard acomm pauliX pauliZ == mscale 0 pauliI                -- {σx,σz} = 0
#guard acomm pauliX pauliX == mscale 2 pauliI                -- {σx,σx} = 2I

-- 厄米與么正
#guard isHermitian pauliX && isHermitian pauliY && isHermitian pauliZ
#guard isUnitary pauliX && isUnitary pauliY && isUnitary pauliZ && isUnitary cnot
#guard !isHermitian (mscale i pauliY)                        -- iσy 不是厄米

-- 跡與張量積
#guard trace pauliZ == 0 && trace pauliX == 0 && trace (ident 4) == 4
#guard mapply (kron pauliZ pauliZ) (basisKet 4 0) == basisKet 4 0
#guard mapply (kron pauliZ pauliZ) (basisKet 4 1) == (basisKet 4 1).map (fun x => (-1 : C) * x)

-- CNOT：|10⟩ ↦ |11⟩，|00⟩ 不變
#guard mapply cnot (basisKet 4 2) == basisKet 4 3
#guard mapply cnot (basisKet 4 0) == basisKet 4 0

-- 期望值、測量機率、變異數（精確有理數）
#guard expectation (basisKet 2 0) pauliZ == 1
#guard expectation (basisKet 2 1) pauliZ == -1
#guard expectation [1, 1] pauliX == 1                         -- |+⟩（未歸一化亦正確）
#guard expectation [1, 2] pauliZ == (-3 : Rat) / 5            -- (1 − 4)/5
#guard probOf [1, 2] (basisKet 2 0) == (1 : Rat) / 5
#guard variance (basisKet 2 0) pauliZ == 0                    -- 本徵態
#guard variance [1, 1] pauliZ == 1                            -- |+⟩

-- 密度矩陣：Bell 態 |00⟩+|11⟩
def bell : Vec := [1, 0, 0, 1]
#guard purity (density bell) == 1                             -- 整體為純態
#guard partialTraceB 2 2 (density bell) == ident 2            -- 約化態 ∝ I
#guard purity (partialTraceB 2 2 (density bell)) == (1 : Rat) / 2  -- 最大糾纏

-- 乘積態的約化態仍為純態：|0⟩⊗|+⟩
def prodState : Vec := kronVec [1, 0] [1, 1]
#guard purity (partialTraceB 2 2 (density prodState)) == 1

-- 數值 Rabi 振盪：H = (Ω/2)σx，Ω = 1，ψ(0) = |0⟩，P₁(t) = sin²(t/2)
def rabiH : FMat := [[⟨0, 0⟩, ⟨0.5, 0⟩], [⟨0.5, 0⟩, ⟨0, 0⟩]]
/-- 用 1000 步、步長 T/1000，終點精確落在 T。 -/
def rabiPsi (T : Float) : FVec := evolve rabiH (T / 1000) 1000 [⟨1, 0⟩, ⟨0, 0⟩]

-- P₁(π/2) = 1/2（RK4 誤差應小於 1e-8）
#eval Float.abs (fprob (rabiPsi (3.141592653589793 / 2)) 1 - 0.5) < 1e-8
-- P₁(π) = 1（π 脈衝）
#eval Float.abs (fprob (rabiPsi 3.141592653589793) 1 - 1.0) < 1e-8
-- 範數守恆
#eval Float.abs (fnormSq (rabiPsi 2.0) - 1.0) < 1e-10
