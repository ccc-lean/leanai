# tensor: A NumPy-like Multi-dimensional Array Library

[English](README.md) | [繁體中文](README.tw.md)

Pure-Lean `NDArray` (row-major flat storage) with broadcasting, reductions, linear algebra, decompositions, autodiff, sparse matrices, zero-copy views, and reproducible random arrays — an API aligned with NumPy/SciPy. Depends only on `lib` (RNG core for `Tensor.Random`, complex numbers for `eigC`).

## Modules and Features

| Module | Contents |
|---|---|
| `Tensor.Core` | `NDArray` structure (shape + flat data), indexing, `reshape`, `map`, `strides` |
| `Tensor.Ops` | broadcasting element-wise ops, axis reductions (`sumAxis`, `meanAxis`…), statistics (`var`, `std`, `cov`) |
| `Tensor.Linalg` | `matmul`, `dot`, `transpose`, `matvec` |
| `Tensor.Shape` | creation (`linspace`, `eye`, `diag`, `arange`), `sliceAxis`, `concatenate`, `squeeze`/`expandDims`, `permuteAxes`, `tile`, `repeatAxis`, `flip`, `roll`, `triu`/`tril`, `pad` |
| `Tensor.UFunc` | NumPy-ufunc style: comparisons (`gt`/`lt`/`eqCmp`…, broadcast to `NDArray Bool`), `logicalAnd/Or/Not`, `anyAll`/`allAll`/axis variants, `nonzero`, `whereMask`, `tanh`/`sigmoid`, `maximum`/`minimum`, `arctan2`, … |
| `Tensor.Matrix` | `det`, `inv`, `solve` (Gaussian elimination with partial pivoting), `Cholesky`, `eye`/`diagFlat` |
| `Tensor.Decomp` | `qr`, `lu`, `svd`, `eig` (general eigenvalues via QR + inverse iteration), `eigSym` (symmetric) |
| `Tensor.CMatrix` | complex matrices: `toComplex`, arithmetic, `cMatvec`, `eigC` (general complex eigendecomposition, Wilkinson-shifted QR) |
| `Tensor.Numerics` | SciPy-flavored numerics: `convolve`, FFT (`fft`/`ifft`), integration (`trapezoid`/`simpson`), distances (euclidean/cosine/…), polynomials (`polyfit`/`polyval`), interpolation (`interp`) |
| `Tensor.AutoDiff` | reverse-mode autodiff: build expressions in the `AD.ADM` monad, `grad out xs` computes gradients (broadcast gradients shrink back automatically) |
| `Tensor.Sparse` | CSR sparse matrices: construction from dense, dense↔CSR, `csrMatvec`/`csrMatmat` |
| `Tensor.View` | zero-copy strided views: `View.ofDense`, chained `slice`, `transpose`, `broadcast`; materialize back with `toDense` |
| `Tensor.Random` | PCG32-backed random arrays (pure, state-threading): `rand` (U[0,1)), `uniform`, `randn`, `bernoulliMask`, `randPerm`, `xavierUniform`, `heNormal` |

## Usage Examples

```lean
import Tensor
open Tensor

def a : NDArray Float := (NDArray.ofList2D [[1.0, 2.0], [3.0, 4.0]]).toOption.get!

-- Broadcasting and reductions
#eval a.add (NDArray.scalar 10.0)  -- Except.ok [[11,12],[13,14]]（無 + 運算子多載）
#eval a.sumAxis 0                   -- column sums [4, 6]
#eval a.matmul a                    -- matrix product

-- Linear algebra
#eval NDArray.det a                 -- Except.ok (-2)
#eval NDArray.inv a                 -- Except.ok [[-2,1],[1.5,-0.5]]

-- Random arrays (reproducible)
#eval (rand #[3] (Lib.Rng.setSeed 42)).1
```

## How to Run

```bash
# from the repository root
lake env lean --run sci/tensor/Demo.lean   # full demo: shapes, broadcasting, linalg, decompositions, eigC, autodiff, sparse, views, random
```

## Notes

- All operations are naive implementations (dense loops) — far slower than NumPy, aimed at learning and small models.
- Decompositions and solvers are Float-only; complex support covers what `eigC` needs.
- Views are metadata-only (strides); mutate the base array and views reflect the change.

## Verifiable ML (`Tensor.Verified`, roadmap8 #9)

Proofs about the shape-typed tensor ops in exact arithmetic (Int/Rat —
Lean core has no algebraic lemmas for IEEE Float, so Float rounding is
explicitly out of scope; the generic `STensor` ops are shared code):
matmul algebra (`(AB)ᵀ = BᵀAᵀ`, identity/zero), elementwise ring laws,
ReLU properties (nonneg, idempotent, `relu x + relu (-x) = |x|`,
1-Lipschitz), softmax normalization (positive weights ⇒ outputs
positive, ≤ 1, sum exactly 1), linear-layer output/perturbation bounds,
two-layer MLP output bound and Lipschitz robustness
(`|Δout| ≤ m·w₂·(n·w₁·ε)`), exact gradient expansions for quadratic
and linear-regression losses with gradient-descent contraction, and
quantization error bounds (`|x - q| ≤ s/2` for round-to-nearest).
Zero `sorry`, zero custom axioms — `#print axioms` shows only
propext/Classical.choice/Quot.sound. No lean-minilib dependency
(core suffices; decision D9).

```bash
lake env lean --run sci/tensor/tests/VerifiedCheck.lean  # numeric checks + axiom audit
```
