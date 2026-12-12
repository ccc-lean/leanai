import Lean
import Lib.Rng

/-! ## 編譯期測試（pytest 的 Lean 版，roadmap7 #13）

`#test "名稱" 述詞` 在**編譯時**求值述詞，失敗即編譯錯誤——
測試與程式碼一起被型別檢查器把關，不必另外跑測試執行檔。
與既有的執行期測試（各 `tests/Check.lean` 的 `main`）並存：
純函數的檢查放這裡，需要 IO / FFI / 檔案的檢查留在執行期。

```lean
import Lib.Test
open Lib.Test

#test "加法" (expectEq (1 + 1) 2)
#test "浮點" (expectApprox (Float.sqrt 2.0) 1.41421356 1e-6)
#testCases "參數化" [("a", expectEq 1 1), ("b", expectTrue (2 > 1))]
#test "性質" (forAll (genNat 1000) 100 42 fun n => expectEq (n + 0) n)
#testSummary
```

### 求值機制與限制（誠實版）

述詞以 `Lean.Meta.evalExpr` 求值：elaborator 把述詞編譯成原生碼後執行，
與 `#eval` 相同機制。因此：

- **Float 全通**：`Float.sqrt`/`exp`/`log` 等 extern 函數可算。
  （kernel 的 whnf/decide 只 reduce Float 字面量的基本運算，
  `Float.sqrt 4.0 = 2.0` 用 `rfl` 證不出來——這是選 evalExpr 的原因。）
- **IO 不通**：述詞型別必須是 `Result`（或可 coercion 的 `Bool` /
  `Except String Unit`）。`IO` 動作不會被執行，型別檢查就會擋下；
  需要 IO 的測試請用執行期 `tests/Check.lean`。
- **panic**：述詞內 panic（如陣列越界 `a[i]!`）會印出 PANIC 訊息並
  回傳 `Inhabited` 預設值，本框架把預設值設為失敗，測試仍會報錯，
  但訊息不如正常斷言清楚——盡量用 `expectOk` 處理 `Except` 而非 `!`。
- **成本**：每個 `#test` 的述詞在編譯期實際執行一次，慢的計算
  （訓練模型、大搜尋）會直接拖慢編譯；這類檢查留給執行期測試。
- 失敗是編譯錯誤，但 Lean 會繼續 elaborating 後續指令，
  所以同一檔案多個 `#test` 失敗會一次全部列出（跨指令不 fail-fast）；
  `#testCases` 內部也收集全部失敗後一次報告。

### 靜音

通過訊息是 info 訊息。`set_option lib.test.quiet true` 可關閉逐項
PASS 訊息（`#testSummary` 的彙總不受影響）。
-/

namespace Lib.Test

/-- 單一測試結果。`message` 在失敗時說明原因（期望 vs 實際）。 -/
structure Result where
  passed : Bool
  message : String := ""
deriving Repr

/-- panic 時 evalExpr 回傳的預設值：視為失敗。 -/
instance : Inhabited Result := ⟨⟨false, "述詞 panic 或回傳預設值"⟩⟩

/-- 通過。 -/
def pass : Result := ⟨true, ""⟩

/-- 失敗，附說明。 -/
def fail (message : String) : Result := ⟨false, message⟩

/-- 斷言布林值為真。 -/
def expectTrue (b : Bool) (message : String := "expected true, got false") : Result :=
  if b then pass else fail message

/-- 斷言布林值為假。 -/
def expectFalse (b : Bool) (message : String := "expected false, got true") : Result :=
  if b then fail message else pass

/-- 斷言相等，失敗時顯示期望與實際（`expectEq actual expected`）。 -/
def expectEq [DecidableEq α] [Repr α] (actual expected : α) : Result :=
  if actual = expected then pass
  else fail s!"expected {repr expected}, got {repr actual}"

/-- 斷言 `BEq` 相等（無 `DecidableEq` 的型別用，如含 Float 欄位的結構）。 -/
def expectBeq [BEq α] [Repr α] (actual expected : α) : Result :=
  if actual == expected then pass
  else fail s!"expected {repr expected}, got {repr actual}"

/-- 斷言不相等。 -/
def expectNe [DecidableEq α] [Repr α] (actual unexpected : α) : Result :=
  if actual = unexpected then fail s!"expected anything but {repr unexpected}"
  else pass

/-- 斷言浮點數在絕對誤差 `eps` 內相等。 -/
def expectApprox (actual expected : Float) (eps : Float := 1e-6) : Result :=
  if Float.abs (actual - expected) ≤ eps then pass
  else fail s!"expected {expected} ± {eps}, got {actual} (diff {Float.abs (actual - expected)})"

/-- 斷言命題成立（`Decidable` 實例決定，編譯期求值）。 -/
def expectProp (p : Prop) [Decidable p] : Result :=
  if decide p then pass else fail "proposition is false"

/-- 斷言 `Except` 為 `.ok`，並對其值繼續檢查。 -/
def expectOk [Repr ε] (e : Except ε α) (check : α → Result := fun _ => pass) : Result :=
  match e with
  | .ok v => check v
  | .error err => fail s!"expected ok, got error {repr err}"

/-- 斷言 `Except` 為 `.error`（pytest 的 `pytest.raises` 對應物）。 -/
def expectError (e : Except ε α) : Result :=
  match e with
  | .ok _ => fail "expected error, got ok"
  | .error _ => pass

/-- 斷言 `Except` 的錯誤值符合述詞。 -/
def expectErrorWhere [Repr ε] (e : Except ε α) (check : ε → Bool) : Result :=
  match e with
  | .ok _ => fail "expected error, got ok"
  | .error err =>
    if check err then pass else fail s!"error {repr err} does not satisfy predicate"

/-- 合併多個結果：全部通過才通過，失敗訊息全部列出。 -/
def all (rs : List Result) : Result :=
  let failures := rs.filter (fun r => !r.passed)
  if failures.isEmpty then pass
  else fail ("\n".intercalate (failures.map (·.message)))

/-- `#test` 可直接接受 `Bool` 述詞。 -/
instance : Coe Bool Result := ⟨fun b => expectTrue b⟩

/-- `#test` 可直接接受 `Except String Unit`（`.error msg` 即失敗訊息）。 -/
instance : Coe (Except String Unit) Result :=
  ⟨fun e => match e with | .ok () => pass | .error msg => fail msg⟩

/-! ### 性質測試（property-based，種子可重現）

產生器是 `Lib.Rng → α × Lib.Rng` 的純函數；`forAll` 以固定種子
跑 `count` 個案例，第一個反例即報告（附種子與輸入，可重現）。
-/

/-- 隨機輸入產生器。 -/
def Gen (α : Type) := Lib.Rng → α × Lib.Rng

/-- `[0, bound)` 的 Nat。 -/
def genNat (bound : Nat) : Gen Nat := fun r =>
  let (x, r') := r.nextBounded bound
  (x, r')

/-- `[lo, hi]` 的 Int（含端點）。 -/
def genInt (lo hi : Int) : Gen Int := fun r =>
  let span := (hi - lo + 1).toNat
  let (x, r') := r.nextBounded span
  (lo + x, r')

/-- 布林值。 -/
def genBool : Gen Bool := fun r =>
  let (x, r') := r.nextBounded 2
  (x == 1, r')

/-- `[lo, hi)` 的 Float。 -/
def genFloat (lo hi : Float) : Gen Float := fun r =>
  let (u, r') := r.nextFloat
  (lo + (hi - lo) * u, r')

/-- 長度至多 `maxLen` 的串列。 -/
def genList (g : Gen α) (maxLen : Nat) : Gen (List α) := fun r =>
  let (len, r) := r.nextBounded (maxLen + 1)
  let rec go : Nat → Lib.Rng → List α → List α × Lib.Rng
    | 0, r, acc => (acc.reverse, r)
    | n + 1, r, acc =>
      let (x, r') := g r
      go n r' (x :: acc)
  go len r []

/-- 以 `seed` 跑 `count` 個隨機案例檢查性質 `p`；
    失敗時報告種子、案例編號與反例輸入。 -/
def forAll [Repr α] (g : Gen α) (count : Nat) (seed : UInt64)
    (p : α → Result) : Result :=
  let rec go : Nat → Nat → Lib.Rng → Result
    | _, 0, _ => pass
    | i, n + 1, r =>
      let (x, r') := g r
      let res := p x
      if res.passed then go (i + 1) n r'
      else fail s!"counterexample at case {i} (seed {seed}): input {repr x}: {res.message}"
  go 0 count (Lib.Rng.setSeed seed)

/-! ### `#test` 指令 -/

open Lean Elab Command Meta

/-- 關閉逐項 PASS info 訊息（彙總不受影響）。 -/
register_option lib.test.quiet : Bool := {
  defValue := false
  descr := "suppress per-test PASS info messages from Lib.Test #test"
}

/-- 本次編譯累計的（通過數, 總數）。每個檔案的編譯各算一份。 -/
initialize testCounter : IO.Ref (Nat × Nat) ← IO.mkRef (0, 0)

private def recordResult (passed : Bool) : CommandElabM Unit := do
  testCounter.modify fun (p, t) => (if passed then p + 1 else p, t + 1)

private def evalTerm (α : Type) (ty : Expr) (t : Term) : CommandElabM α := do
  let e ← liftTermElabM do
    let e ← Term.elabTermEnsuringType t ty
    Term.synthesizeSyntheticMVars (postpone := .no)
    instantiateMVars e
  liftTermElabM <| unsafe Meta.evalExpr α ty e

private def evalResult (t : Term) : CommandElabM Result :=
  evalTerm Result (mkConst ``Result) t

private def runTest (name : String) (t : Term) : CommandElabM Unit := do
  let r ← evalResult t
  recordResult r.passed
  if r.passed then
    unless lib.test.quiet.get (← getOptions) do
      logInfo m!"PASS  {name}"
  else
    throwError "FAIL  {name}: {r.message}"

/-- `#test "名稱" 述詞`：編譯期求值述詞（`Result` / `Bool` /
    `Except String Unit`），失敗即編譯錯誤。名稱可省略。 -/
syntax "#test " (str)? term : command

elab_rules : command
  | `(#test $name:str $t:term) => runTest name.getString t
  | `(#test $t:term) => runTest "(unnamed)" t

/-- `#testCases "名稱" [("案例", 結果), ...]`：參數化案例，
    收集全部失敗後一次報告。 -/
syntax "#testCases " str term : command

elab_rules : command
  | `(#testCases $name:str $t:term) => do
    let ty := mkApp (mkConst ``List [Level.zero])
      (mkApp2 (mkConst ``Prod [Level.zero, Level.zero]) (mkConst ``String) (mkConst ``Result))
    let cases ← evalTerm (List (String × Result)) ty t
    let failures := cases.filter (fun c => !c.2.passed)
    for _ in cases do recordResult true  -- 先記總數，下面修正通過數
    testCounter.modify fun (p, t) => (p - failures.length, t)
    if failures.isEmpty then
      unless lib.test.quiet.get (← getOptions) do
        logInfo m!"PASS  {name.getString} ({cases.length} cases)"
    else
      let lines := failures.map fun c => s!"  FAIL  {c.1}: {c.2.message}"
      throwError "{name.getString}: {failures.length}/{cases.length} cases failed\n{"\n".intercalate lines}"

/-- `#testSummary`：印出本檔案至今的編譯期測試彙總（info 訊息）。 -/
syntax "#testSummary" : command

elab_rules : command
  | `(#testSummary) => do
    let (p, t) ← testCounter.get
    logInfo m!"compile-time tests: {p}/{t} passed"

end Lib.Test
