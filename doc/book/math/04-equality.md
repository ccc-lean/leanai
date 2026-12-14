# 第四章：相等型別 Eq——替換原理與傳送

> **執行本章完整程式**：`lake env lean doc/book/math/code/04-equality.lean`
> **notebook**：[notebook/04-equality.ipynb](notebook/04-equality.ipynb)

$a = b$ 在 Lean 裡是歸納型別，只有一個建構子 `Eq.refl : a = a`。
「相等」的唯一規則就是自反性——其餘的一切（對稱、傳遞、代入）
都是從它**推導**出來的。這一章把這些推導親手寫一遍。

## 1. 最小的邏輯起點

```lean
#check @Eq          -- Eq : α → α → Prop
#check @Eq.refl     -- Eq.refl : ∀ (a : α), a = a
```

注意 `Eq` 對**任何型別** $\alpha$ 定義（包含型別層次 `Sort u`）——
連「型別之間的相等」都被涵蓋。

## 2. 對稱、傳遞、同餘——全部是 `cases` + `rfl`

關鍵技巧：`cases h` 把 $h : a = b$ 匹配成 `.refl` 後，
Lean 會把 $b$ 代換成 $a$ ，於是目標自動變成 $a = a$ ：

```lean
theorem mySymm {α : Type} {a b : α} (h : a = b) : b = a := by
  cases h    -- h 匹配成 .refl：b 被代換成 a
  rfl

theorem myTrans {α : Type} {a b c : α} (h1 : a = b) (h2 : b = c) : a = c := by
  cases h2   -- c 被代換成 b
  exact h1

/-- 同餘：等式的兩邊可以套同一個函數 -/
theorem myCong {α β : Type} (f : α → β) {a b : α} (h : a = b) : f a = f b := by
  cases h
  rfl
```

底層的形式是 `Eq.rec`（遞歸子）——`cases` 只是它的糖：

```lean
theorem mySubstRec {α : Type} {a b : α} {p : α → Prop} (h : a = b) (hp : p a) : p b :=
  Eq.rec (motive := fun x _ => p x) hp h
```

## 3. 替換原理（substitution）：性質沿著等式傳送

若 $P(a)$ 且 $a = b$ ，則 $P(b)$ ：

```lean
theorem mySubst {α : Type} {a b : α} {p : α → Prop} (h : a = b) (hp : p a) : p b := by
  cases h
  exact hp
```

這就是「傳送」（transport）：在 Lean 的型別論社群裡，
$a = b$ 被讀成「從 $a$ 到 $b$ 的一條路徑」，而替換原理說：
**任何性質都可以沿著路徑搬運**。同倫型別論（HoTT）把這個觀點
發展成整套數學——起點就是本章這幾行。

## 4. 用替換原理證：偶數沿等式傳送

```lean
def Even (n : Nat) : Prop := ∃ k, n = 2 * k

def twoIsEven : Even 2 := ⟨1, rfl⟩

theorem evenOfEq {m n : Nat} (h : m = n) (hm : Even m) : Even n :=
  mySubst h hm   -- 把「Even m」沿著 m = n 傳送到「Even n」
```

## 5. `rfl` 能算多遠？

`rfl` 只要求兩邊**定義上**（可計算地）相同：

```lean
example : 2 + 3 = 5 := rfl
example : [1, 2] ++ [3] = [1, 2, 3] := rfl
-- example : (n : Nat) → n + 0 = n := rfl   -- 編不過：0 在右邊，需歸納（第六章）
```

涉及變數的等式就得靠歸納（第六章）或戰術（第五章）——
`rfl` 是「免費的等式」，歸納是「賺來的等式」。

## 6. 證明項即遞迴

`cases h` 展開後的證明項就是 `Eq.rec`——**替換原理本身是一個遞歸子**。
這呼應了科里–霍華：邏輯的每一條規則，都對應程式語言的一個構件。

```mermaid
flowchart LR
    A["h : a = b"] -->|cases / Eq.rec| B["b 全部代換成 a"]
    B --> C["目標變成可由 rfl / 既有證明關閉"]
    C --> D["證明完成"]
```

## 練習

1. 用 `cases` 證明 `myTrans`（本章已給）的相反方向： $b = c \to a = b \to a = c$
2. 證明同餘的二元版： $a = b \to c = d \to a + c = b + d$
3. 用 `mySubst` 證明： $\text{Even}(n) \to \text{Even}(n + 2)$

**下一章**：[05-tactics.md](05-tactics.md)——戰術模式，證明也是程式設計。
