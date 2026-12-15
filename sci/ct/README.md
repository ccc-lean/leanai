# Ct — 計算理論 (Computational Theory)

`Ct` 是一個用 **Lean 4（純核心，不用 Mathlib）** 寫成的計算理論／程式語言理論／
形式化驗證教學庫。三條主軸：

1. **可計算性**——從有限狀態機到圖靈機、μ-遞迴函數、停機問題、NP-完全
   （經典層級：正規 ⊂ 內容自由 ⊂ 可判定 ⊂ 可枚舉）。
2. **λ 演算與型別理論**——Church encoding、Curry–Howard、
   帶**機器檢驗的型別安全證明**的型別 λ 演算（STLC、資料型別、`fix`、System F）。
3. **形式化驗證**——Kripke 結構、LTL 歸納不變式、CTL 有限模型檢查
   （模型檢查器對語意的正確性定理已證明）。

```mermaid
flowchart LR
    subgraph 自動機與語言
        FSM["Fsm<br/>DFA"] --> NFA["Automata<br/>NFA + 子集構造（附證明）"]
        RE["Regex<br/>Brzozowski 導數"] --- FSM
        GR["Grammar<br/>生成文法（Chomsky）"]
    end
    subgraph 可計算性
        TM["Turing<br/>單帶/多帶/通用機"] --> HALT["Halting<br/>對角化（定理）"]
        MU["Mu<br/>μ-遞迴函數"] --- TM
        MUQ["MuEqTuring<br/>等價性說明"] --- MU
        NP["NPHard<br/>SAT→ILP 化約等"]
    end
    subgraph λ 演算與型別理論
        LAM["Lambda<br/>Church encoding（宿主版）"]
        CH["CurryHoward<br/>命題即型別"]
        STLC["Stlc<br/>progress + preservation"]
        DATA["StlcData<br/>bool/積/和"]
        FIX["StlcFix<br/>let/fix，良型發散"]
        SF["SystemF<br/>∀ 型別（progress）"]
        STLC --> DATA & FIX
        STLC --> SF
    end
    subgraph 形式化驗證
        LTL["Temporal<br/>LTL + 歸納不變式"]
        CTL["ModelChecking<br/>CTL + sat_iff 定理"]
    end
    FSM ==>|"Chomsky 階層"| TM
    LAM --- CH
    STLC -.->|"型別安全 vs 終止"| FIX
    LTL --- CTL
```

## 目錄

- [設計原則](#設計原則)
- [1. 自動機與正規語言](#1-自動機與正規語言)
- [2. 圖靈機與可計算性](#2-圖靈機與可計算性)
- [3. λ 演算與 Curry–Howard](#3-λ-演算與-curryhoward)
- [4. 型別理論：機器檢驗的型別安全](#4-型別理論機器檢驗的型別安全)
- [5. 形式化驗證：LTL 與 CTL](#5-形式化驗證ltl-與-ctl)
- [6. 模組總表](#6-模組總表)
- [7. 建置與使用](#7-建置與使用)
- [8. 理論地圖與延伸](#8-理論地圖與延伸)

## 設計原則

| 原則 | 做法 |
|---|---|
| 只用 Lean 核心 | 不依賴 Mathlib；線性算術用 `omega`，其餘靠 `simp`／`induction`／`rw` |
| 可能不停機的計算 | 一律帶 `fuel` 參數；超過步數回傳 `none`（「未能判定」而非「否定」） |
| 亂數可重現 | 文法推導用線性同餘亂數（`seed` 決定一切） |
| 語法表示 | 型別 λ 演算全部用 **de Bruijn 索引**（無具名變數的捕獲問題） |
| 證明完整性 | 核心定理**無 `sorry`**；每檔尾以 `#print axioms` 公開公理依賴 |

每個模組 `Ct/X.lean` 都有對應的說明文件 `Ct/X.md`（理論背景、數學記號、
證明結構、mermaid 圖、練習），本 README 是它們的總覽與理論串連。

## 1. 自動機與正規語言

### 1.1 DFA 與 NFA —— [`Fsm.lean`](Ct/Fsm.lean)／[`Fsm.md`](Ct/Fsm.md)、[`Automata.lean`](Ct/Automata.lean)／[`Automata.md`](Ct/Automata.md)

有限狀態機是 Chomsky 階層的起點（正規語言）。`Fsm.lean` 用 assoc-list
表示轉移函數，`step`／`runFrom`／`accept` 是「辨識」觀點的最小實作；
範例 `even0`（偶數個 0）、`an`（$a^n b^n$ 的近似）、`anbm`。

`Automata.lean` 則是**附證明**的版本：

- `DFA α σ`：確定有限自動機，`run` 對輸入摺疊轉移函數
- `NFA α`：非確定自動機，`Reach N k w q` 是「$k$ 步讀完 $w$ 可到狀態 $q$」
  的歸納定義——**語意**；`runSet` 是子集構造的**實作**
- `toDFA`：Rabin–Scott（1959）子集構造，狀態是 NFA 狀態的**集合**

核心定理（機器檢驗）：

```lean
theorem toDFA_accepts_iff (N : NFA α) (w : List α) :
    (toDFA N).accepts w = true ↔ Lang N w
```

「實作接受 ⟺ 語意上存在接受路徑」——模擬器正確性的完整證明。

### 1.2 正規表達式 —— [`Regex.lean`](Ct/Regex.lean)／[`Regex.md`](Ct/Regex.md)

Kleene（1956）：正規表達式 ≡ 有限自動機。本檔用 **Brzozowski 導數**（1964）
直接給出匹配演算法，完全不必先轉成 NFA：

- `nullable r`：$r$ 能否匹配空字串（$\varepsilon \in L(r)$）
- `deriv a r`：導數 $\partial_a(r)$，滿足 $L(\partial_a r) = \{w \mid aw \in L(r)\}$

匹配 $w$ 對 $r$ 就等價於沿字串逐字取導數，最後問 `nullable`。
「語意即演算法」：匹配的正確性由 nullable/deriv 的定義性等式直接給出。

### 1.3 生成文法 —— [`Grammar.lean`](Ct/Grammar.lean)／[`Grammar.md`](Ct/Grammar.md)

文法是「生成」觀點：從起始符號反覆改寫非終端符號，長出字串。
本檔實作**隨機推導**（線性同餘亂數選規則，`seed` 可重現），
附 Chomsky 階層各層的範例文法：$a^n b^n$（內容自由）、
$a^n b^n c^n$（上下文有關）、指數成長、小英文片段。
與自動機的對照正是 Chomsky 階層：**Type-3 文法 ≡ 正規語言 ≡ DFA/NFA**，
而 $a^n b^n$ 已經超出 DFA 的表達能力（pumping lemma）。

## 2. 圖靈機與可計算性

### 2.1 圖靈機 —— [`Turing.lean`](Ct/Turing.lean)／[`Turing.md`](Ct/Turing.md)

Turing（1936）為回答 Entscheidungsproblem 設計的計算模型：
無限帶子 + 讀寫頭 + 有限控制。實作：

- `TM`：單帶圖靈機（`delta` 動作表、`fuel` 限制步數），範例 `tmAnbncn`
  辨識 $a^n b^n c^n$——正規語言**做不到**、圖靈機輕鬆做到的例子
- `MTM`：多帶圖靈機（模擬的真實硬體模型）
- `UTM`：通用圖靈機——把機器與輸入 **Gödel 編碼**成字串
  （`encode`／`stateTable`／`symTable`），再用一台固定的 `MTM` 解釋執行。
  「一台機器跑所有機器」是可計算性一切對角化論證的物質基礎

### 2.2 μ-遞迴函數與等價性 —— [`Mu.lean`](Ct/Mu.lean)／[`Mu.md`](Ct/Mu.md)、[`MuEqTuring.md`](Ct/MuEqTuring.md)

Gödel–Kleene 的可計算性刻劃：從 `zero`／`succ`／`proj` 出發，
用**合成**（`comp`）、**原始遞迴**（`prec`）與 **μ 最小化**（`mu`）封閉。
`Code` 是語法樹，`eval fuel` 是燃料解釋器（μ 搜尋可能不終止）；
範例含 `isqrt`（用 μ 搜尋整數平方根）。

**Church–Turing 論題的具體形式**：圖靈機可計算 ＝ μ-遞迴可計算。
[`MuEqTuring.md`](Ct/MuEqTuring.md) 詳述雙向模擬的構造——
方向一：逐建構子把 `Code` 編譯成圖靈機；方向二：Gödel 編碼配置
+ μ 搜尋模擬圖靈機的每一步。兩個模型在表達力上重合，
這就是「演算法」可以被數學定義的原因。

### 2.3 停機問題 —— [`Halting.lean`](Ct/Halting.lean)／[`Halting.md`](Ct/Halting.md)

Turing（1936）：**不存在**判定任意程式是否停機的演算法。
本檔把論證的邏輯骨架抽成純函數版本並**完整證明**：

```lean
theorem halting_undecidable (φ : Nat → Nat → Option Nat) (h : Nat → Nat → Bool)
    (hspec : ∀ e x, h e x = true ↔ (φ e x).isSome = true)
    (hclosed : ∃ k, ∀ x, φ k x = diagonal h x) : False
```

對角線構造 $d(x) = $ 「若 $x$ 在 $x$ 上停機則發散，否則輸出 0」；
假設停機判定器 $h$ 存在且 $d$ 可被某程式 $k$ 實現，則 $h\,k\,k$ 真假皆矛盾。
與 Cantor 對角線、Gödel 不完備是同一個套路。

### 2.4 NP 與化約 —— [`NPHard.lean`](Ct/NPHard.lean)／[`NPHard.md`](Ct/NPHard.md)

Cook（1971）／Karp（1972）框架的實作：

- `NPProblem I W`：實例、**見證**、多項式驗證器 `verify`——
  NP 的定義就是「證明短、驗證快」
- `PolyRed P Q`：多項式時間化約（可合成、可檢查），
  `ProvenRed` 額外帶「化約保持答案」的**機器檢驗證明**
- 問題集：`SAT`、整數線性規劃 `ILP0`（SAT→ILP 化約已證）、
  `SubsetSum`（→ILP 已證）、`VC`（頂點覆蓋）、`Colors3`、`TSP`——
  全部用暴力列舉見證空間當基準求解器

理論意義：一個已證明的化約鏈讓「$Q$ 是 NP-hard」從口號變成定理——
若有人給 $Q$ 多項式演算法，則整條鏈上的問題全部多項式可解。

## 3. λ 演算與 Curry–Howard

### 3.1 Church encoding —— [`Lambda.lean`](Ct/Lambda.lean)／[`Lambda.md`](Ct/Lambda.md)

λ 演算（Church, 1930s）是「一切都是函數」的計算模型。
本檔**不寫直譯器**，直接用 Lean 自己的 `fun` 當宿主，
讓 Lean 的定義性相等（反覆 β-規約）當規約引擎，以 `rfl` 驗證：

- 組合子 `I`／`K`／`S`／`B`／`C`
- Church 布林 `ctrue`／`cfalse`／`cif`（布林就是「選擇函數」）
- Church 數字 `c0`／`succ`／`add`／`mul`／`pow`／`pred`（數字是「迭代次數」）
- pair／fst／snd、`fact 5 = 120`（遞迴用不動點組合子）

理論重點：**資料 = 高階函數**。布林、自然數、pair 全部可以在
只有函數的世界裡重建——這是 λ 演算圖靈完備的具體展示。

### 3.2 Curry–Howard —— [`CurryHoward.lean`](Ct/CurryHoward.lean)／[`CurryHoward.md`](Ct/CurryHoward.md)

**命題即型別，證明即程式**。直覺主義命題邏輯（`→`／`∧`／`∨`／`⊥`）
與型別 λ 演算（`arr`／`pair`／`sum`）是同一個數學結構的兩面：

| 邏輯 | 程式 |
|---|---|
| 命題 $A$ | 型別 $A$ |
| 證明 $p : A$ | 項 $t : A$ |
| $A \to B$ 的證明 | 函數 |
| 消去（modus ponens） | 函數套用 |
| 化簡（normalization） | β-歸約 |

實作三個方向的往返：

- `extract : Prv Γ A → Tm`——從證明抽出程式（附 `extract_typed` 證明抽出的程式良型）
- `erase : HasType Γ t A → Prv Γ A`——從程式讀回證明
- `curry_howard`：兩個範疇等價的往返合成恆等（`extract_erase`）
- `subject_reduction`：β-歸約保持型別——「證明化簡後仍是同一命題的證明」

## 4. 型別理論：機器檢驗的型別安全

這一族模組共用同一套方法論：**de Bruijn 索引 + call-by-value 小步語意 +
歸納定義的型別判斷 `HasTy`**，並證明兩個基石定理
（Wright–Felleisen, 1994）：

> **progress**：封閉良型項要不是值，就能再走一步
> → 良型程式不會「卡住」（stuck：既不是值也不能歸約）
>
> **preservation**（subject reduction）：歸約保持型別
> → 良型程式歸約後仍是良型的

兩者合起來＝**型別安全**：良型封閉程式的執行永遠有意義。

### 4.1 證明的共同骨架

所有 `Stlc*`／`SystemF` 模組的證明結構相同，值得整體理解：

```mermaid
flowchart TD
    P["progress<br/>對 HasTy 歸納"] --> CF["canonical forms<br/>值的形狀由型別決定"]
    PR["preservation<br/>對 Step 歸納"] --> SUB["替換引理<br/>subst_typed / subst0"]
    SUB --> SH["弱化引理<br/>shift_typed"]
    CF --> P
```

- **de Bruijn 基礎建設**：`shift`（索引 ≥ c 加一）、`subst`（代入並 decrement），
  加上列表引理（`getElem?_append_lt/mid/gt`）處理「環境中段插入假設」
- **弱化引理 `shift_typed`**：插入一個假設後判斷仍成立（結構規則）
- **替換引理 `subst_typed`／`subst0`**：$\Gamma, x{:}A \vdash t : B$ 且
  $\Gamma \vdash s : A$ 則 $\Gamma \vdash t[s] : B$——β 步 preservation 的核心
- **典型形式（canonical forms）**：型別為 `arr` 的值必是 `lam`、
  型別為 `bool` 的值必是 `tru`/`fls`……progress 在消除子處
  靠它把「值」還原成「引入形式」

### 4.2 各模組 —— [`Stlc.lean`](Ct/Stlc.lean)／[`Stlc.md`](Ct/Stlc.md)、[`StlcData.lean`](Ct/StlcData.lean)／[`StlcData.md`](Ct/StlcData.md)、[`StlcFix.lean`](Ct/StlcFix.lean)／[`StlcFix.md`](Ct/StlcFix.md)、[`SystemF.lean`](Ct/SystemF.lean)／[`SystemF.md`](Ct/SystemF.md)

| 模組 | 加入什麼 | 已證 | 理論重點 |
|---|---|---|---|
| [`Stlc`](Ct/Stlc.md) | `unit`、`arr` | progress、preservation、`infer` 健全+完備 | 最小完整案例；型別推演演算法與邏輯系統恰好一致 |
| [`StlcData`](Ct/StlcData.md) | `bool`/`ite`、積、和 | progress、preservation | 每種消除子配一個 canonical form；`case` 分支是函式的 de Bruijn 技巧 |
| [`StlcFix`](Ct/StlcFix.md) | `let`、`fix` | progress、preservation | **型別安全 ≠ 終止**：`fix` 是不動點規則 `t : A → A ⟹ fix t : A` |
| [`SystemF`](Ct/SystemF.md) | `Λα.`、`t [B]`、`∀α.` | progress（第 1 版） | 型別變數 de Bruijn + 型別深度 `Δ`；`tapp` 的 result 型別是型別替換 |

**`StlcFix` 的教訓**：`loop := fix (λx:unit. x) : unit` 是良型的，卻永不停
（call-by-value 下 `(λx.x) loop` 必須先求值發散的參數，項不斷長大）。
型別安全只保證**不會卡住**，不保證**會停**——要終止就得刪掉 `fix`
（正規化是另一個定理，見 [§8](#8-理論地圖與延伸)）。

**System F** 的關鍵設計：型別判斷帶型別深度 `Δ`，
`tlam` 規則同時做兩件事——`Δ+1`（新增作用中型別變數）與
環境全體 `shiftTy 0`（既有自由型別變數讓位）：

```lean
| tlam : HasTy (Δ+1) (Γ.map (shiftTy 0)) t A → HasTy Δ Γ (.tlam t) (.all A)
| tapp : HasTy Δ Γ t (.all A) → HasTy Δ Γ (.tapp t B) (substTy 0 B A)
```

`progress` 已證（`axioms: [propext]`）；`preservation` 需要**型別替換引理**
（`substTyTm 0 B t` 保持型別），其證明需要 `shiftTy`／`substTy` 的
composition 引理，尚待補上——見 [`SystemF.md`](Ct/SystemF.md) §5。

### 4.3 公理依賴

每檔尾都有 `#print axioms`，例如：

| 定理 | axioms |
|---|---|
| `Stlc.progress`、`StlcFix.progress`、`SystemF.progress` | `propext` |
| `Stlc.preservation`、`StlcData.preservation`、`StlcFix.preservation` | `propext, Classical.choice, Quot.sound` |

`Classical.choice` 只出現在證明內部用到古典推理的地方（如反證），
**不影響**定義的可計算性——所有 `def` 都是純粹的結構遞迴。

## 5. 形式化驗證：LTL 與 CTL

### 5.1 轉移系統與 LTL —— [`Temporal.lean`](Ct/Temporal.lean)／[`Temporal.md`](Ct/Temporal.md)

形式化驗證的第一步是把系統與規格分開：**系統**是 Kripke 結構
（狀態 + 轉移關係 + 標記），**規格**是時序邏輯公式。

- `Kripke S`：初始狀態 + 關係 `rel`；`IsPath` 是無限路徑
- `LTL S`：`X`（下一刻）、`U`（until）、由它們定義 `eventually`（`F`）與
  `always`（`G`）；`Sat tr i f` 是路徑語意
- `invariant_holds`／`safety_of_invariant`：**歸納不變式**方法——
  找到 $I$ 使「初始 ⊆ $I$」且「$I$ 對 `rel` 封閉」，則 $I$ 恆真
- 互斥範例：兩行程式碼的 `mutex` 模型，`mutexInv`（不同時在 critical section）
  經 `mutex_inv_init`／`mutex_inv_step` 驗證後得到 `mutex_safe`——
  這就是工業界「歸納不變式驗證安全協定」的最小完整案例

### 5.2 CTL 模型檢查 —— [`ModelChecking.lean`](Ct/ModelChecking.lean)／[`ModelChecking.md`](Ct/ModelChecking.md)

LTL 沿**單一路徑**量化；CTL（Clarke–Emerson–Sistla, 1986）在**分支時間**
上量化，狀態語意形如 `EX`／`EG`／`EU`（路徑量詞與時序算子交錯）。

有限 Kripke 結構 `FinKS` 上的模型檢查是**不動點迭代**：

$$
\mathit{EG}\,f = \nu Z.\; f \wedge \mathbf{EX}\,Z
\qquad
\mathit{EU}\,(f,g) = \mu Z.\; g \vee (f \wedge \mathbf{EX}\,Z)
$$

`egIter`／`euIter` 從全域開始迭代收縮／擴張，迭代次數以狀態數為界
（`countZ_le_length` 等度量引理）。

核心正確性定理（完整證明）：

```lean
theorem sat_iff (K : FinKS S) (f : Formula S) (s : S) :
    sat K f s = true ↔ Holds K f s
```

「檢查器說真 ⟺ 語意上真」——演算法與數學定義的一致性證明。
這與 `Stlc.infer_sound`／`infer_complete` 是同一種價值：
**演算法的正確性不再是測試出來的信心，而是證明出來的事實**。

## 6. 模組總表

| 模組 | 程式 | 說明文件 | 內容 | 關鍵定理／結果 |
|---|---|---|---|---|
| `Ct.Fsm` | [`Fsm.lean`](Ct/Fsm.lean) | [`Fsm.md`](Ct/Fsm.md) | DFA 與 accept | 範例 `even0`／`anbm` |
| `Ct.Automata` | [`Automata.lean`](Ct/Automata.lean) | [`Automata.md`](Ct/Automata.md) | DFA/NFA + 子集構造 | `toDFA_accepts_iff`（已證） |
| `Ct.Regex` | [`Regex.lean`](Ct/Regex.lean) | [`Regex.md`](Ct/Regex.md) | 正規表達式 + Brzozowski 導數 | `nullable`／`deriv`／`matchRe` |
| `Ct.Grammar` | [`Grammar.lean`](Ct/Grammar.lean) | [`Grammar.md`](Ct/Grammar.md) | 生成文法（隨機推導） | $a^n b^n$、$a^n b^n c^n$ 範例 |
| `Ct.Turing` | [`Turing.lean`](Ct/Turing.lean) | [`Turing.md`](Ct/Turing.md) | 單帶/多帶/通用圖靈機 | `tmAnbncn`、`UTM.encode` |
| `Ct.Mu` | [`Mu.lean`](Ct/Mu.lean) | [`Mu.md`](Ct/Mu.md) | μ-遞迴函數語法樹 + 解釋器 | `isqrt`（μ 搜尋） |
| `Ct.MuEqTuring` | [`MuEqTuring.lean`](Ct/MuEqTuring.lean) | [`MuEqTuring.md`](Ct/MuEqTuring.md) | 兩模型等價性的構造說明（骨架） | 雙向模擬方向 |
| `Ct.Halting` | [`Halting.lean`](Ct/Halting.lean) | [`Halting.md`](Ct/Halting.md) | 停機問題對角化 | `halting_undecidable`（已證） |
| `Ct.NPHard` | [`NPHard.lean`](Ct/NPHard.lean) | [`NPHard.md`](Ct/NPHard.md) | NP 問題 + 多項式化約 | SAT→ILP、SubsetSum→ILP（`ProvenRed`） |
| `Ct.Lambda` | [`Lambda.lean`](Ct/Lambda.lean) | [`Lambda.md`](Ct/Lambda.md) | Church encoding（宿主版） | `fact 5 = 120`（`rfl`） |
| `Ct.CurryHoward` | [`CurryHoward.lean`](Ct/CurryHoward.lean) | [`CurryHoward.md`](Ct/CurryHoward.md) | 命題即型別 | `curry_howard`、`subject_reduction` |
| `Ct.Stlc` | [`Stlc.lean`](Ct/Stlc.lean) | [`Stlc.md`](Ct/Stlc.md) | STLC 型別安全 + 推演 | `progress`、`preservation`、`infer_sound`/`complete` |
| `Ct.StlcData` | [`StlcData.lean`](Ct/StlcData.lean) | [`StlcData.md`](Ct/StlcData.md) | STLC + bool/積/和 | `progress`、`preservation`、四個 canonical forms |
| `Ct.StlcFix` | [`StlcFix.lean`](Ct/StlcFix.lean) | [`StlcFix.md`](Ct/StlcFix.md) | STLC + `let`/`fix` | `progress`、`preservation`、`loop`（良型發散） |
| `Ct.SystemF` | [`SystemF.lean`](Ct/SystemF.lean) | [`SystemF.md`](Ct/SystemF.md) | explicit System F | `progress`（preservation 待補） |
| `Ct.Temporal` | [`Temporal.lean`](Ct/Temporal.lean) | [`Temporal.md`](Ct/Temporal.md) | Kripke + LTL + 不變式 | `safety_of_invariant`、`mutex_safe` |
| `Ct.ModelChecking` | [`ModelChecking.lean`](Ct/ModelChecking.lean) | [`ModelChecking.md`](Ct/ModelChecking.md) | CTL 有限模型檢查 | `sat_iff`（已證） |

## 7. 建置與使用

```sh
lake build Ct   # 建置；#eval 範例會在建置時輸出
```

```lean
import Ct
open Ct

-- 自動機／文法／圖靈機（可計算的 #eval）
#eval even0.accept "010".toList                  -- true
#eval (anbn.gen (seed := 42)).map Grammar.show   -- 隨機推導，可重現
#eval tmAnbncn.run "aabbcc"                      -- some true

-- 型別理論（定理，#check 而非 #eval）
#check @Ct.StlcFix.progress      -- HasTy [] t A → Value t ∨ ∃ t', Step t t'
#check @Ct.StlcFix.loop_typed    -- fix (λx:unit. x) : unit（卻發散）
#check @Ct.SystemF.idPoly_typed  -- Λα. λx:α. x : ∀α. α → α
#check @Ct.SystemF.idAtUnit_step -- (Λα.λx:α.x)[unit] → λx:unit. x

-- 形式化驗證
#check @Ct.ModelChecking.sat_iff -- 檢查器 ⟺ 語意（正確性定理）
```

## 8. 理論地圖與延伸

```mermaid
flowchart TD
    CHOMSKY["Chomsky 階層<br/>正規 ⊂ CF ⊂ CS ⊂ RE"] -->|"Type-3"| AUTO["DFA/NFA/Regex"]
    CHOMSKY -->|"Type-0 ＝ 圖靈機"| TM["Turing / UTM"]
    TM -->|"對角化"| HALT["停機問題不可判定"]
    TM <-->|"Church–Turing"| MU["μ-遞迴函數"]
    HALT -->|"化約"| NP["NP-完全"]
    LAM["λ 演算"] -->|"Curry–Howard"| STLC["STLC"]
    STLC -->|"加資料"| DATA["StlcData"]
    STLC -->|"加 let/fix"| FIX["StlcFix<br/>失去正規化"]
    STLC -->|"加 ∀"| SF["System F"]
    STLC -->|"強正規化（Tait）"| SN["未做：SN 證明<br/>（fix 是反例，須先移除）"]
    TM2["Kripke 結構"] --> LTL["LTL（線性時間）"]
    TM2 --> CTL["CTL（分支時間）"]
    CTL -->|"不動點迭代"| MC["模型檢查 + 正確性定理"]
```

**尚未涵蓋**（依難度）：

1. System F 的 **preservation**（需型別層 renaming/substitution composition 引理，
   見 [`SystemF.md`](Ct/SystemF.md) §5）
2. STLC 的**強正規化**（Tait 的 logical relations；注意 `StlcFix` 的 `loop`
   正是「為什麼必須先刪掉 `fix`」的反例）
3. **參數性**（parametricity）——System F 良型項的「免費定理」
4. 正規語言的 **pumping lemma** 與 DFA 極小化
5. LTL／CTL 的**互模擬**（bisimulation）與表達力比較

各模組的 `.md` 檔尾都附練習，從「加一個型別建構子重跑證明」到
「補完 System F preservation」都可以直接在這個 codebase 上動手。
