namespace Tensor

/-- 多維陣列。資料以 row-major（C 順序）存放於扁平的 `data` 中。 -/
structure NDArray (α : Type) where
  shape : Array Nat
  data  : Array α
  deriving Repr, Inhabited

namespace NDArray

variable {α β : Type}

/-- 元素總數（形狀各維度的乘積；純量的 shape 為 `#[]`，元素數為 1）。 -/
def size (a : NDArray α) : Nat := a.shape.foldl (· * ·) 1

/-- 維度數。 -/
def ndim (a : NDArray α) : Nat := a.shape.size

/-- 檢查資料長度是否與形狀一致。 -/
def isValid (a : NDArray α) : Bool := a.size == a.data.size

/-- row-major 的步幅（stride）。 -/
def strides (shape : Array Nat) : Array Nat := Id.run do
  let n := shape.size
  let mut st : Array Nat := (Array.range n).map fun _ => 1
  let mut acc := 1
  for i in [0:n] do
    let j := n - 1 - i
    st := st.set! j acc
    acc := acc * shape[j]!
  return st

/-- 不做邊界檢查，直接由步幅與多維索引計算扁平位置。 -/
def rawFlat (st idx : Array Nat) : Nat :=
  (idx.zip st).foldl (fun acc p => acc + p.1 * p.2) 0

/-- 多維索引轉扁平索引；越界或維度不符時回傳 `none`。 -/
def flatIndex (shape idx : Array Nat) : Option Nat :=
  if idx.size != shape.size then none
  else if (idx.zip shape).any (fun p => decide (p.1 ≥ p.2)) then none
  else some (rawFlat (strides shape) idx)

/-- 以多維索引取值。 -/
def get? (a : NDArray α) (idx : Array Nat) : Option α := do
  let k ← flatIndex a.shape idx
  a.data[k]?

/-- 由 `List` 建立一維陣列。 -/
def ofList (xs : List α) : NDArray α :=
  { shape := #[xs.length], data := xs.toArray }

/-- 由二維 `List` 建立矩陣；各列長度必須相同。 -/
def ofList2D (rows : List (List α)) : Except String (NDArray α) :=
  match rows with
  | [] => Except.ok { shape := #[0, 0], data := #[] }
  | r :: _ =>
    let c := r.length
    if rows.all (fun row => row.length == c) then
      Except.ok { shape := #[rows.length, c],
                  data := (rows.map List.toArray).foldl (· ++ ·) #[] }
    else
      Except.error "ofList2D: 各列長度不一致"

/-- 純量（0 維陣列）。 -/
def scalar (v : α) : NDArray α := { shape := #[], data := #[v] }

/-- 以常數填滿指定形狀。 -/
def full (shape : Array Nat) (v : α) : NDArray α :=
  { shape := shape, data := (Array.range (shape.foldl (· * ·) 1)).map fun _ => v }

def zeros [OfNat α 0] (shape : Array Nat) : NDArray α := full shape 0

def ones [OfNat α 1] (shape : Array Nat) : NDArray α := full shape 1

/-- 類似 `np.arange(n)`。 -/
def arange (n : Nat) : NDArray Nat := { shape := #[n], data := Array.range n }

/-- 改變形狀但不改變資料順序；元素總數必須不變。 -/
def reshape (a : NDArray α) (newShape : Array Nat) : Except String (NDArray α) :=
  if newShape.foldl (· * ·) 1 == a.size then
    Except.ok { shape := newShape, data := a.data }
  else
    Except.error s!"reshape: 無法將大小 {a.size} 的陣列改為形狀 {newShape}"

/-- 逐元素映射（可改變元素型別）。 -/
def map (f : α → β) (a : NDArray α) : NDArray β :=
  { shape := a.shape, data := a.data.map f }

/-- 類 NumPy 的文字表示：0 維印值、1 綠 `[a, b]`、2 維每列一行。 -/
instance [ToString α] [Inhabited α] : ToString (NDArray α) where
  toString a :=
    match a.ndim with
    | 0 => toString a.data[0]!
    | 1 => "[" ++ String.intercalate ", " (a.data.toList.map toString) ++ "]"
    | 2 =>
      let r := a.shape[0]!
      let c := a.shape[1]!
      String.intercalate "\n" (((Array.range r).map fun i =>
        "[" ++ String.intercalate ", "
          ((a.data.extract (i * c) ((i + 1) * c)).toList.map toString) ++ "]").toList)
    | _ => s!"NDArray(shape = {a.shape})"

end NDArray
end Tensor
