import Complex

open Complex

-- 四則運算
#eval (⟨1.0, 2.0⟩ + ⟨3.0, -1.0⟩ : Complex)   -- 4.0+1.0i
#eval (⟨1.0, 2.0⟩ * ⟨3.0, -1.0⟩ : Complex)   -- 5.0+5.0i
#eval (⟨1.0, 2.0⟩ / ⟨1.0, 1.0⟩ : Complex)    -- 1.5+0.5i
#eval (Complex.inv ⟨1.0, 1.0⟩ : Complex)     -- 0.5-0.5i

-- 共軛、模長、幅角
#eval Complex.conj ⟨3.0, -4.0⟩               -- 3.0+4.0i
#eval Complex.abs ⟨3.0, -4.0⟩                -- 5.0
#eval Complex.arg ⟨0.0, 1.0⟩                 -- π/2 ≈ 1.570796

-- 尤拉公式：exp(iθ) = cos θ + i sin θ
#eval (Complex.exp ⟨0.0, 3.141592653589793⟩ : Complex)  -- ≈ -1.0+0.0i
#eval (Complex.exp (Complex.i * ⟨2.0, 0.0⟩) : Complex)  -- ≈ cos 2 + i sin 2

-- 負實數的平方根
#eval (Complex.sqrt ⟨-1.0, 0.0⟩ : Complex)   -- ≈ 0.0+1.0i
#eval (Complex.sqrt ⟨-4.0, 0.0⟩ : Complex)   -- ≈ 0.0+2.0i

-- 極座標
#eval (Complex.ofPolar 2.0 0.5 : Complex)    -- 2e^{i·0.5}
#eval (Complex.ofPolar 1.0 1.5707963267948966 : Complex)  -- ≈ i
