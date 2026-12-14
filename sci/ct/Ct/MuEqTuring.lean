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
- λ 演算（`Ct.CurryHoward`，單檔）為相鄰模組。

此檔現為骨架：方向二的「無界 μ 對應不停機」、方向一的完整編譯器，
依同層 `MuEqTuring.md` 第 2、3 節的規格逐步補完。
-/

namespace Ct

/-! ## 方向一：μ-遞迴函數 ⇒ 圖靈機（規格）

把 `Ct.Mu.Code` 編譯成 `Ct.Turing.TM`：

- 帶上資料格式：`k` 個一進制數，以 `#` 分隔（每台編譯出的機器都維持此格式）
- `zero`：清掉第一段
- `succ`：走到第一段末尾，補一個 1
- `proj i`：複製第 i 段到帶首
- `comp f gs`：依序執行 g₁…g_k 的機器，再串接 f 的機器
- `prec f g`：遞迴計數器迴圈（先跑 f 得 R(x̄, 0)，
  每輪把遞迴變數 −1、套 g 一次）
- `mu f`：無界搜尋迴圈（y = 0, 1, 2, … 逐個套 f(x̄, y)，
  等於 0 就停機輸出 y）

待實作：`compile : Code → Except String TM`
-/

/-! ## 方向二：圖靈機 ⇒ μ-遞迴函數（規格）

把圖靈機的計算編碼成自然數（組態編碼）：

- 帶子二進位編碼：L（讀寫頭左半，反讀）、R（右半，正讀），
  讀取頭符號 = R mod 2
- 組態 c = ⟨L, ⟨R, q⟩⟩ = 2^L (2·(2^R (2q+1)) + 1)（2-adic 配對巢狀）
- 單步轉移 step(c) 是**原始遞迴**的：
  讀 = R mod 2、寫/移 = div2、×2、+1 的組合，
  轉移表的查找是有限個 ite 的巢狀
- t 步演化 = 對 t 的原始遞迴（conf(0) = 編碼初始帶、
  conf(t+1) = step(conf(t))）
- 停機時刻 = μt. state(conf(t)) ∈ accept
  （機器不停機 ⟺ μ 搜尋永不終止 ⟺ 函數無定義）

待實作：`tmSimRec (m : TM) (T : Nat) : Except String RecFn`
（產生「模擬 m 走 T 步」的 DSL 項）與微分校驗
（與 `TM.run` 的組態演化逐一比對）
-/

end Ct
