import Minilib
import Prover

/-! # llm_prove × lean-minilib：以 minilib 定理為題庫

定理陳述由人類撰寫，證明由 LLM 產生；prompt 會附上檢索到的
minilib 相關定理（名稱+陳述），模型可直接引用。

離線 mock（不需金鑰，驗證管線與檢索）：

```bash
cd ai/prover/examples/minilib
LLM_PROVER_PROVIDER=mock \
LLM_PROVER_MOCK_FILE=mock-responses.txt \
lake env lean MinilibExamples.lean
```

真實 API（先 `sh ../../../web/tls/build.sh` 建 TLS shim）：

```bash
NVIDIA_API_KEY=... lake env lean MinilibExamples.lean
# 成功證明自動寫回本檔（備份 .bak）：
LLM_PROVER_WRITEBACK=1 NVIDIA_API_KEY=... lake env lean MinilibExamples.lean
```

注意：寫回後 `llm_prove` 被實際 tactic 取代，mock 佇列順序隨之改變；
要重跑 mock 請先還原檔案（或用 .bak）。 -/

open Minilib Minilib.NumberTheory

-- Bertrand 假設的直接應用：10 與 20 之間有質數
example : ∃ p, Prime p ∧ 10 < p ∧ p ≤ 20 := by
  llm_prove

-- 四平方和：7 = 2²+1²+1²+1²（或引用 four_squares）
example : IsSumFourSquares 7 := by
  llm_prove

-- π 無理數：7π ≠ 22
example : natCast 7 * Minilib.Trig.pi ≠ natCast 22 := by
  llm_prove
