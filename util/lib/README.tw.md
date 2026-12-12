# lib：通用工具庫（亂數、ZIP、複數）

[English](README.md) | [繁體中文](README.tw.md)

其他套件共用的通用工具。`lib` **沒有依賴**，可以獨立使用。所有亂數都是 PCG32 且可重現：相同種子必得相同序列。

## 模組與功能

| 模組 | 內容 |
|---|---|
| `Lib.Rng` | PCG32 偽亂數產生器：`setSeed`、`next`／`nextFloat`／`nextBounded`、`r*With` 分佈抽樣（`runifWith`、`rnormWith`、`rexpWith`、`rpoisWith`、`rbinomWith`、`rgeomWith`、`rmultinomWith`）、`sampleWith`、`shuffledIndicesWith`／`shuffledIndices` |
| `Lib.Zip` | 極簡 ZIP 讀寫（僅支援 STORED 無壓縮條目）：`crc32`、`read`／`slice`（含 CRC 驗證）、`write`；供 nn 的 PyTorch `.pt` 讀寫使用。不支援 DEFLATE 與 ZIP64 |
| `Lib.Complex` | 複數型別與運算：四則、共軛、模長、幅角、指數（尤拉公式）、平方根、極座標 |

## 目錄結構

```
util/lib/
├── Lib.lean           # 總入口（import Rng / Zip / Complex）
├── Lib/
│   ├── Rng.lean       # PCG32 可重現亂數與抽樣
│   ├── Zip.lean       # 極簡 ZIP（STORED）讀寫與 CRC32
│   └── Complex.lean   # 複數（原 complex/ 套件併入）
├── RngDemo.lean       # 亂數示範
├── ZipDemo.lean       # ZIP 示範（寫檔、讀回、CRC 驗證）
└── ComplexDemo.lean   # 複數示範
```

## 使用範例

```lean
import Lib
open Lib

-- 可重現亂數
let r := Rng.setSeed 42
let (u, r) := r.nextFloat        -- u = 0.381379（同種子 → 同值）
let (k, r) := r.nextBounded 10   -- [0, 10) 的整數
let perm := (Rng.shuffledIndicesWith r 8).1   -- 0..7 的隨機排列

-- 複數
open Complex
#eval (⟨1.0, 2.0⟩ * ⟨3.0, -1.0⟩ : Complex)     -- 5.0+5.0i
#eval Complex.exp ⟨0.0, 3.141592653589793⟩     -- ≈ -1.0（尤拉公式）
#eval Complex.sqrt ⟨-1.0, 0.0⟩                 -- ≈ i
```

## 執行方式

```bash
# 在儲存庫根目錄執行
lake env lean --run util/lib/RngDemo.lean      # 亂數示範
lake env lean --run util/lib/ZipDemo.lean      # ZIP 示範（會寫 /tmp/lib_zip_demo.zip，Python zipfile 可讀）
lake env lean util/lib/ComplexDemo.lean        # 複數示範
```

## 備註

- `nextFloat` 為 32 位元精度（約 2.3e-7）；`nextBounded` 照 `pcg32_boundedrand_r` 以拒絕取樣避免模數偏差。
- `Lib.Zip` 只處理無壓縮條目——足以應付 PyTorch 的 `.pt`（全部無壓縮存放），不是通用 ZIP 工具。
- 複數程式碼原本是獨立的 `complex/` 套件；tensor 依賴它做複數特徵分解（`eigC`）。
