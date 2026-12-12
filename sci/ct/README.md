# Ct — 計算理論 (Computational Theory)

計算理論的經典模型：有限狀態機、生成文法、圖靈機與 Lambda calculus。

| 模組 | 內容 |
|------|------|
| `Ct.Fsm` | 有限狀態機（DFA）與 accept |
| `Ct.Grammar` | 生成文法：隨機推導出句子 |
| `Ct.Turing` | 圖靈機與 run |
| `Ct.Lambda` | Church encoding（布林、數字、pair、組合子） |

說明：

* 隨機推導用線性同餘亂數（由 `seed` 決定），結果可重現。
* 可能不停機的計算（文法推導、圖靈機）用 `fuel` 限制步數，
  超過時回傳 `none` 表示「未能判定」。
* `Ct.Lambda` 直接用 Lean 原生 `fun` 寫出 Church encoding，讓 Lean 的
  定義性相等（反覆 β-reduction）來規約，並以 `rfl` 驗證。

## 使用

```sh
lake build Ct   # 建置；#eval 範例會在建置時輸出
```

```lean
import Ct
open Ct

#eval even0.accept "010".toList   -- true
#eval (anbn.gen (seed := 42)).map Grammar.show
#eval tmAnbncn.run "aabbcc"       -- some true
```
