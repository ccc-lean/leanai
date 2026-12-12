import Prover

/-! # `llm_prove` 範例

定理陳述由人類撰寫，LLM 只負責產生 tactic。

真實 API（在 leanai 根目錄）：

```bash
NVIDIA_API_KEY=... lake env lean ai/prover/examples/Examples.lean
# 或 MiniMax：
MINIMAX_API_KEY=... lake env lean ai/prover/examples/Examples.lean
```

離線 mock（不需金鑰，驗證管線）：

```bash
LLM_PROVER_PROVIDER=mock \
LLM_PROVER_MOCK_FILE=ai/prover/examples/mock-responses.txt \
lake env lean ai/prover/examples/Examples.lean
```

本檔不在 `Prover` lib 的建置範圍內，`lake build` 不需要金鑰。 -/

example (p q : Prop) (hp : p) (hq : q) : p ∧ q := by
  llm_prove

example (p q : Prop) : p ∧ q → q ∧ p := by
  llm_prove

example (a b : Nat) : a + b = b + a := by
  llm_prove

example (xs : List Nat) : (xs ++ []).length = xs.length := by
  llm_prove
