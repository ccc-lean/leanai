# lib: General Utilities (RNG, ZIP, Complex Numbers)

[English](README.md) | [繁體中文](README.tw.md)

General-purpose utilities shared by the other packages. `lib` has **no dependencies** and can be used standalone. All randomness is PCG32 and reproducible: the same seed always yields the same sequence.

## Modules and Features

| Module | Contents |
|---|---|
| `Lib.Rng` | PCG32 pseudo-random number generator: `setSeed`, `next`/`nextFloat`/`nextBounded`, `r*With` distributions (`runifWith`, `rnormWith`, `rexpWith`, `rpoisWith`, `rbinomWith`, `rgeomWith`, `rmultinomWith`), `sampleWith`, `shuffledIndicesWith`/`shuffledIndices` |
| `Lib.Zip` | Minimal ZIP read/write (STORED entries only): `crc32`, `read`/`slice` (with CRC verification), `write`; used by nn's PyTorch `.pt` reader/writer. DEFLATE and ZIP64 are not supported |
| `Lib.Complex` | Complex number type and operations: arithmetic, conjugate, modulus, argument, exponential (Euler's formula), square root, polar coordinates |
| `Lib.Zlib` | DEFLATE / zlib (RFC 1951/1950) decompress and compress: puff-style canonical Huffman decoding, LZ77 + fixed/dynamic Huffman encoding, Adler-32; used by image's PNG codec (moved in from the former Image/Codec/Inflate, Deflate modules) |

## Directory Layout

```
util/lib/
├── Lib.lean           # entry module (imports Rng / Zip / Complex / Zlib)
├── Lib/
│   ├── Rng.lean       # PCG32 reproducible RNG and sampling
│   ├── Zip.lean       # minimal ZIP (STORED) read/write with CRC32
│   ├── Complex.lean   # complex numbers (moved in from the former complex/ package)
│   └── Zlib.lean      # DEFLATE/zlib compress & decompress (moved in from the former image Image/Codec)
├── RngDemo.lean       # RNG demo
├── ZipDemo.lean       # ZIP demo (write, read back, CRC check)
└── ComplexDemo.lean   # complex number demo
```

## Usage Examples

```lean
import Lib
open Lib

-- Reproducible RNG
let r := Rng.setSeed 42
let (u, r) := r.nextFloat        -- u = 0.381379 (same seed → same value)
let (k, r) := r.nextBounded 10   -- integer in [0, 10)
let perm := (Rng.shuffledIndicesWith r 8).1   -- permutation of 0..7

-- Complex numbers
open Complex
#eval (⟨1.0, 2.0⟩ * ⟨3.0, -1.0⟩ : Complex)     -- 5.0+5.0i
#eval Complex.exp ⟨0.0, 3.141592653589793⟩     -- ≈ -1.0 (Euler's formula)
#eval Complex.sqrt ⟨-1.0, 0.0⟩                 -- ≈ i
```

## How to Run

```bash
# from the repository root
lake env lean --run util/lib/RngDemo.lean      # RNG demo
lake env lean --run util/lib/ZipDemo.lean      # ZIP demo (also writes /tmp/lib_zip_demo.zip, readable by Python zipfile)
lake env lean util/lib/ComplexDemo.lean        # complex number demo
```

## Notes

- `nextFloat` has 32-bit precision (~2.3e-7); `nextBounded` uses rejection sampling to avoid modulo bias (same as `pcg32_boundedrand_r`).
- `Lib.Zip` only handles uncompressed entries — sufficient for PyTorch `.pt` files, which store everything uncompressed; it is not a general-purpose ZIP replacement.
- The complex number code was previously the standalone `complex/` package; tensor depends on it for complex eigendecomposition (`eigC`).
