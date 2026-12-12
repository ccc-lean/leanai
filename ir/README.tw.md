# ir：可編譯的張量程式圖（含加速後端）

[English](README.md) | [繁體中文](README.tw.md)

`ir` 是 `leanai` 的加速層：一種可以「編譯」的張量程式表示——編成原生碼（Cranelift JIT）、
GPU（Apple Metal / MPS）、或文字 IR（LLVM `.ll`）——而非逐 op 直譯。它不依賴其他 `leanai` 套件。

## 模組與功能

| 模組 | 內容 |
|---|---|
| `IR.Tensor` | 連續 f32 張量（形狀 + row-major 資料）：索引、stride、`map1`/`map2`、`matmul`、沿軸縮減 |
| `IR.Graph` | SSA 圖：`input`/`const`/`bin`/`un`/`matmul`/`reduce` 節點、形狀推導、驗證器 |
| `IR.Eval` | 純 Lean 參考求值器（所有後端的語意黃金標準） |
| `IR.Json` | 圖 ↔ JSON 序列化（Rust 後端的線上協定） |
| `IR.Jit` | Cranelift CPU JIT：逐元素核心編成原生機器碼（`IR.Jit.runBin`/`runUn`；add/sub/mul/div、relu/sigmoid/tanh/exp/neg） |
| `IR.Mps` | Apple MPS GPU matmul（`IR.Mps.matmulFF`）——M1–M3 上的 Metal Performance Shaders，dlsym 動態載入 framework、獨立 pthread 隔離 |
| `IR.LLVM` | LLVM IR 文字輸出：逐元素直線碼 + matmul 呼叫 `@mlr_matmul`；已用 `llc` 驗證（AArch64） |

## 加速後端

```sh
sh ir/build.sh        # 建置兩個後端（Rust/Cargo + Metal 部分的 clang）
lake build irtest && ./.lake/build/bin/irtest   # 11 項測試全過
```

| 後端 | 用途 | 備註 |
|---|---|---|
| Cranelift JIT（Rust，`ir/rs`） | 逐元素運算 | 永遠啟用；失敗時退回純 Lean |
| MPS GPU（Obj-C++，`ir/metal`） | `m·n·k ≥ 門檻` 的 matmul | 僅 macOS；`-Wl,-undefined,dynamic_lookup` + dlsym 載入 |
| LLVM `.ll` 文字 | 經 `llc`/`lli` 做 AOT 編譯 | 使用時需 LLVM 工具鏈 |

連結備註：`irtest` 類執行檔以
`-Lir/rs/target/release -lleanai_ir -Lir/metal/build -lleanai_ir_mps -Wl,-undefined,dynamic_lookup`
連結（Lean 內建 lld 無法解析 macOS framework 的 TBD；Metal runtime 自行載入 framework）。

## 使用範例

```lean
import IR
open IR

-- 建圖：relu(x·B + C)
def g : Graph :=
  { nodes := #[
      .input "x" #[2, 2],
      .const #[1.0, 0.0, 0.0, 1.0] #[2, 2],
      .matmul 0 1,
      .const #[0.5, 0.0, 0.0, -0.5] #[2, 2],
      .bin .add 2 3,
      .un .relu 4 ],
    inputs := #["x"],
    output := 5 }

#eval g.eval #[Tensor.mk #[2, 2] #[1.0, 2.0, 3.0, 4.0]]   -- 參考求值
#eval g.toJson                                            -- 給 Rust 後端的協定
#eval g.toLLVM                                            -- .ll 文字
```

要建構在這些後端上的神經網路，請見 [`model/irnn/`](../model/irnn/README.md)。
