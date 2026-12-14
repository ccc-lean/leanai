# 第八章：次序與古典邏輯

> **執行本章完整程式**：`lake env lean doc/book/math/code/08-orders-classical.lean`
> **notebook**：[notebook/08-orders-classical.ipynb](notebook/08-orders-classical.ipynb)

用歸納型別定義 $\le$ ，證明它的重要性質；再引入排中律，
對比**建構式邏輯**與**古典邏輯**——這是 Lean 最深刻的一條界線。

## 1. 順序 $\le$ 也是歸納型別

兩條推論規則就是兩個建構子：

$$\overline{n \le n} \quad \text{(自反)} \qquad \frac{n \le m}{n \le m+1} \quad \text{(步進)}$$

```lean
inductive MyLe (n : MyNat) : MyNat → Prop where
  | refl : MyLe n n
  | step {m} (h : MyLe n m) : MyLe n (.succ m)
```

注意 $\le$ 是 `Prop` 值的歸納型別——**證明本身就是資料**：
$0 \le 2$ 的證明是一條證據鏈 `.step (.step .refl)`。

## 2. 基本性質

```lean
theorem leZero {n : MyNat} (h : MyLe n .zero) : n = .zero := by
  cases h          -- .step 情況：succ m ≠ zero，型別不匹配自動排除
  rfl

theorem leTrans {a b c : MyNat} (h1 : MyLe a b) (h2 : MyLe b c) : MyLe a c :=
  match h2 with
  | .refl => h1
  | .step h => .step (leTrans h1 h)
```

## 3. 對「證明」做歸納

加法單調性： $a \le b \Rightarrow k + a \le k + b$ 。
對 $b$ 歸納之前，注意到 $h : a \le b$ 本身依賴 $b$ ——
**對證明 h 做歸納**（證明的結構就是資料的結構）：

```lean
theorem addLeMono (k a b : MyNat) (h : MyLe a b) : MyLe (add k a) (add k b) := by
  induction h with
  | refl => exact .refl
  | step _ ih => exact MyLe.step ih
```

這是科里–霍華的另一層體現：不僅命題是型別，
**證明也可以是遞迴的輸入**。

## 4. 全序性

```lean
theorem zeroLe (b : MyNat) : MyLe .zero b := by
  induction b with
  | zero => exact .refl
  | succ k ih => exact .step ih

theorem leSuccSucc {k m : MyNat} (h : MyLe k m) : MyLe (.succ k) (.succ m) := by
  induction h with
  | refl => exact .refl
  | step _ ih => exact .step ih

theorem leTotal (a b : MyNat) : MyLe a b ∨ MyLe b a := by
  induction a with
  | zero => exact .inl (zeroLe b)
  | succ k ih =>
      -- ih : MyLe k b ∨ MyLe b k（b 任意）
      cases b with
      | zero => exact .inr (zeroLe (succ k))
      | succ j =>
        cases ih with
        | inl h =>
            -- k ≤ b：b = k（則 b ≤ k+1）或 b = m+1（則 k+1 ≤ b）
            cases h with
            | refl => exact .inr (.step .refl)
            | step h' => exact .inl (leSuccSucc h')
        | inr h => exact .inr (MyLe.step h)
```

## 5. 古典邏輯：排中律不是免費的

在建構式邏輯裡，證明 $P \lor \neg P$ 必須**指出**是哪一邊——
對不可判定的 $P$ 做不到。Lean 用選擇公理提供古典版：

```lean
#check @Classical.em   -- Classical.em : ∀ (p : Prop), p ∨ ¬p

/-- 雙重否定消除：$\neg\neg P \to P$（古典邏輯） -/
theorem dne (P : Prop) (h : ¬¬P) : P :=
  (Classical.em P).elim id (fun hnp => absurd hnp h)

/-- 反證法 -/
theorem byContradiction (P : Prop) (h : ¬P → False) : P :=
  dne P (fun hnp => h hnp)   -- ¬¬P 定義上就是 ¬P → False
```

有了排中律，`by_cases` 戰術對任何命題都能二分：

```lean
example (P : Prop) : P ∨ ¬P := by
  by_cases hP : P
  · exact Or.inl hP
  · exact Or.inr hP
```

## 6. 可判定性：什麼時候不需要古典公理

命題若是**可判定**的（有演算法能回答真假），就不需要相信排中律——
`Decidable` 型別類別把「能算」變成型別：

```lean
#check @Decidable
#check @decide
```

| 邏輯立場 | 需要什麼 | 例 |
|---|---|---|
| 建構式 | 直接給出見證 | `Even 4` 的 ⟨2, rfl⟩ |
| 古典 | 排中律（選擇公理） | 不可判定命題的二分 |
| 可判定 | `Decidable` 實例（演算法） | `n = m` 於 Nat |

## 練習

1. 證明 `leRefl` 的對稱形式：`MyLe n n` 的最小性——
   `MyLe m n → MyLe n m → m = n`（提示：對兩個證明歸納）
2. 證明 `succInjective`（第七章）在 $\le$ 上的類比：
   $\text{succ}(a) \le \text{succ}(b) \to a \le b$
3. 用 `by_cases` 證明： $\neg(P \land Q) \to (\neg P \lor \neg Q)$
   （注意：這需要古典邏輯！）

**下一章**：[09-groups.md](09-groups.md)——群論初步。
