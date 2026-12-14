# Automata.lean — DFA、NFA 與子集構造

> 對應程式：[`Ct/Automata.lean`](Ct/Automata.lean)
> 與 [`Fsm.md`](Fsm.md) 是同一主題的兩種實作層次——本檔附**證明**。

## 1. 理論背景

Rabin–Scott（1959）的非確定性有限自動機（NFA）允許：
一個符號多個可能的後繼、多個起始狀態。
**子集構造**（subset construction / powerset construction）證明
NFA 與 DFA 語言等價：DFA 的每個狀態對應 NFA 狀態的**一個子集**
（「目前可能處於的所有狀態」），狀態數最壞 $2^n$ 。

本檔的特點：不只實作子集構造，還**證明它的正確性**——

```lean
theorem toDFA_accepts_iff (N : NFA α) (w : List α) :
    N.toDFA.accepts w = true ↔ N.Lang w
```

## 2. 兩種語意：演算法 vs 路徑

NFA 的接受語意有兩種寫法，本檔刻意**分開**：

- **演算法語意**：`runSet`——從起始集合出發，逐符號取
  `stepSet`（所有後繼的聯集、去重）。這是可執行的演算法。
- **路徑語意**：`Reach` 歸納關係 + `Lang` 存在命題——
  「存在一條從起始狀態沿 $w$ 走到接受狀態的路徑」。
  這是**獨立於任何演算法**的數學定義。

```mermaid
flowchart LR
    A["NFA（轉移關係）"] -->|"演算法語意"| B["runSet<br/>（狀態集合的迭代）"]
    A -->|"路徑語意"| C["Reach 歸納關係<br/>Lang = 存在路徑"]
    B -->|"runSet_spec：對 w 歸納"| D["兩者一致"]
    C --> D
    D --> E["toDFA_accepts_iff"]
```

`runSet_spec` 證明兩者一致（對 $w$ 歸納）：執行後的狀態集合
恰好是「所有可達狀態」。這個引理是連接演算法與語意的橋樑。

## 3. 子集構造的實作

```lean
structure DFA (α σ : Type) where
  start : σ
  step : σ → α → σ
  accept : σ → Bool

def NFA.toDFA (N : NFA α) : DFA α (List Nat) :=
  { start := N.start.eraseDups
    step := fun S a => N.stepSet S a
    accept := fun S => S.any N.final }
```

DFA 的狀態型別是 `List Nat`——**NFA 狀態的子集**（去重列表）。
這是「冪集構造」的直接呈現：DFA 的狀態空間 = NFA 狀態的冪集。

與 [`Fsm.md`](Fsm.md) 的 `Fsm` 比較：`Fsm` 用 `String` 狀態 + 查找表
（教育導向，對照 Python 版）；本檔的 `DFA` 用**任意型別** $\sigma$
作狀態 + 函數型轉移（證明導向，泛型且無需查找）。
兩者是同一概念的不同實作層次。

## 4. 正確性證明的結構

`toDFA_accepts_iff` 的證明分兩步：

1. **`runSet_spec`**（對 $w$ 歸納）：
   $q \in \mathrm{runSet}\ S\ w \iff \exists p \in S,\ \mathrm{Reach}\ p\ w\ q$
   基底（空字串）：可達 = 本身；
   歸納步：用 `mem_stepSet` 把 flatMap 展開，與 `Reach.cons` 對齊
2. **接受條件對齊**：DFA 接受 = 狀態集裡有接受狀態
   $\iff \exists f$ 可達且 $f$ 是接受狀態 $= \mathrm{Lang}$

**公理依賴**：`propext`、`Classical.choice`、`Quot.sound`。
`Classical.choice` 來自 `mem_stepSet` 證明中 List 引理的
核心實例（論證本身沒有用排中律）——這是 Lean 數學基礎建設的
常見現象：自動化戰術偶爾拖入古典公理。

## 5. 正規表達式（Regex.lean）

`Re` 歸納型別（ $\emptyset$ 、 $\varepsilon$ 、字元、|、串接、star）
配 **Brzozowski 導數**： $\partial_a(r)$ 的語意是
$\{w : aw \in L(r)\}$ 。匹配 = 逐字母取導數，最後檢查 nullable：

$\text{match}(w, r) \iff \mathrm{nullable}(\partial_{a_1} \partial_{a_2} \cdots \partial_{a_n}(r))$

導數構造是純函數式正規語言處理的經典（Brzozowski, 1964）——
不需要 NFA/DFA 中間表示，正規表達式本身就是狀態機。

## 6. 停機問題的對角化（Halting.lean）

抽象版**停機問題不可判定**：假設判定器
$h\ e\ x = \text{true} \Leftrightarrow \varphi_e(x)$ 停機，
對角函數 $d(x) =$ 「若 $h\ x\ x$ 則不停機，否則輸出 0」。
若編號系統封閉於對角化（ $d$ 也在枚舉中， $\varphi_k = d$ ），
則 $h\ k\ k$ 導出矛盾。

```mermaid
flowchart TD
    A["假設判定器 h 存在"] --> B["構造對角函數 d<br/>d x = if h x x then ⊥ else 0"]
    B -->|"封閉性：d = φ_k"| C["h k k ↔ φ_k k 停機<br/>= d k 停機 = ¬ h k k"]
    C --> D["矛盾 → h 不存在"]
```

**前提「封閉於對角化」**是抽象論證的核心假設——
要用真正的計算模型（如 `Turing.lean` 的編碼 + `UTM`）實例化：
「任何可計算函數都有編碼」正是通用機存在的內容。
本檔不做這一步，只呈现對角論證的邏輯骨架。

## 7. 與其他模組的關聯

| 模組 | 關聯 |
|---|---|
| `Fsm.lean` | 同主題的教育版（String 狀態 + 查找表，無證明） |
| `Regex.lean` | 導數構造：正規表達式 ≡ NFA ≡ DFA（測試驗證） |
| `Halting.lean` | 對角論證——圖靈 1936 的核心 |
| `Turing.lean` | 停機問題的完整模型層級版本（UTM） |
| `Grammar.lean` | 正規語言 ⊂ 3 型文法 |

## 8. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| 子集構造 | `NFA.toDFA` |
| 子集構造正確性 | `toDFA_accepts_iff`（定理） |
| 演算法語意 = 路徑語意 | `runSet_spec`（歸納引理） |
| Brzozowski 導數 | `Re.deriv` + `matchRe` |
| 停機問題不可判定（抽象版） | `halting_undecidable`（定理） |

## 練習

1. 為 `Re` 加上補集構造 `comp (r : Re α) : Re α` 並證明語意正確
2. 實作 NFA 的 ε-轉移版本，並擴充子集構造的證明
3. 把 Halting 的抽象對角化實例化到 `Ct.Mu`：
  以「列舉所有 Code + eval」為 $\varphi$ ，證明封閉性前提
