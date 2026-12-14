import Ct.Turing
import Ct.Mu


/-!
# TmEqRecursive — 圖靈機與 μ-遞迴函數的等價性（雙向模擬）

對應 `sci/ct/MuEqTuring.md` 的說明。因為完整的形式化證明工程龐大，
此處以**可執行的雙向模擬**呈現核心機制：

- **方向一（μ-遞迴 ⇒ 圖靈機）**：把 `Ct.Mu.Code`（Kleene 語法樹）
  編譯成 `Ct.Turing.TM`——一進制編碼、# 分隔參數，
  逐建構子編譯（zero/succ/proj/comp/prec）。
- **方向二（圖靈機 ⇒ μ-遞迴函數）**：把圖靈機的**單步轉移**與
  **有限步演化**寫成 `Ct.Mu.Code`（帶子二進位編碼 +
  mod2/div2 原始遞迴 + 組態配對），並與 `TM.run` 微分校驗。
- 群論、λ 演算（`CH`，位於 `sci/ct/curryhoward/`）為相依的 lib。

此檔現為骨架：方向二的「無界 μ 對應不停機」、方向一的完整編譯器，
依 `sci/ct/MuEqTuring.md` 第 2、3 節的規格逐步補完。
-/
