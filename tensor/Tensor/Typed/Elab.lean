import Tensor.Typed
import Lean

/-! ## 形狀型別 Tensor：elaborator 層（設計第三期）

獨立模組，避免 `import Lean` 拖重核心 `Tensor.Typed`；需要時才 import 本檔：

- **delaborator**：`STensor [m, n] α` 顯示為 `Tensor.Mat m n α`、
  `STensor [n] α` 顯示為 `Tensor.Vec n α`、`STensor [] α` 顯示為 `Scalar α`，
  讓錯誤訊息兩邊對稱（設計 §5.3.1）。
- **`mat![[1,2],[3,4]]` 矩陣字面值**：各列等長在 elaboration 期檢查，
  形狀寫進型別（設計 §5.3.3）。
- **`badd! a b`**：通用 broadcast 的 elaborator 版，形狀字面值不相容時
  拋自訂錯誤訊息（設計 §5.3.2）；符號形狀退回 `STensor.badd` 的證明義務。
-/

open Tensor Lean Elab Term PrettyPrinter Delaborator Meta

/-- `STensor [m,n] α` → `Tensor.Mat m n α` 等顯示。 -/
@[app_delab Tensor.STensor]
def Tensor.delabSTensor : Delab := do
  let e ← SubExpr.getExpr
  let args := e.getAppArgs
  if args.size != 2 then failure
  let s := args[0]!
  let α := args[1]!
  let rec elems : Nat → Expr → Option (List Expr)
    | 0, _ => none
    | fuel + 1, e =>
      match e.getAppFnArgs with
      | (``List.cons, #[_, h, t]) => (elems fuel t).map (h :: ·)
      | (``List.nil, #[_]) => some []
      | _ => none
  match elems 10 s with
  | some [m, n] =>
    let mStx ← Lean.PrettyPrinter.delab m
    let nStx ← Lean.PrettyPrinter.delab n
    let aStx ← Lean.PrettyPrinter.delab α
    `($(mkIdent ``Tensor.Mat) $mStx $nStx $aStx)
  | some [n] =>
    let nStx ← Lean.PrettyPrinter.delab n
    let aStx ← Lean.PrettyPrinter.delab α
    `($(mkIdent ``Tensor.Vec) $nStx $aStx)
  | some [] =>
    let aStx ← Lean.PrettyPrinter.delab α
    `($(mkIdent ``Tensor.Scalar) $aStx)
  | _ => failure

/-- 矩陣字面值：`mat![[1.0, 2.0], [3.0, 4.0]] : Mat 2 2 Float`。
    各列長度不一致在 elaboration 期報錯。 -/
syntax "mat![" term,* "]" : term

elab_rules : term
  | `(mat![ $rows,* ]) => do
    let mut elems : Array Term := #[]
    let mut ncols : Option Nat := none
    for row in rows.getElems do
      match row with
      | `([$cells,*]) =>
        let cs := cells.getElems
        match ncols with
        | none => ncols := some cs.size
        | some n =>
          if cs.size != n then
            throwError "mat!: 各列長度不一致（期望 {n}，得到 {cs.size}）"
        elems := elems ++ cs
      | _ => throwError "mat!: 每列必須是 [..] 列表字面值"
    let m := rows.getElems.size
    let n := ncols.getD 0
    let mStx := Syntax.mkNatLit m
    let nStx := Syntax.mkNatLit n
    elabTerm (← `(STensor.ofData (s := [$mStx, $nStx]) #[$elems,*] (by decide))) none

/-- 通用 broadcast（elaborator 版）：`badd! a b`。
    兩邊形狀皆為字面值且不相容時，錯誤訊息直接指出形狀；
    符號形狀退回 `STensor.badd`（證明義務 `rfl`/手證）。 -/
syntax "badd!" term:max term:max : term

elab_rules : term
  | `(badd! $a $b) => do
    let aExpr ← elabTerm a none
    let bExpr ← elabTerm b none
    let aTy ← whnf (← inferType aExpr)
    let bTy ← whnf (← inferType bExpr)
    let shapeOf (ty : Expr) : Option (List Nat) := do
      let args := ty.getAppArgs
      if args.size != 2 then none
      let rec elems : Nat → Expr → Option (List Nat)
        | 0, _ => none
        | fuel + 1, e =>
          match e.getAppFnArgs with
          | (``List.cons, #[_, h, t]) => do
            let n ← h.nat?
            (elems fuel t).map (n :: ·)
          | (``List.nil, #[_]) => some []
          | _ => none
      elems 10 args[0]!
    match shapeOf aTy, shapeOf bTy with
    | some s, some t =>
      match STensor.bcast s t with
      | some _ => elabTerm (← `(STensor.badd $a $b)) none
      | none =>
        throwError "badd!: broadcast 不相容：{s} 與 {t}（尾端對齊後某軸既不相等也非 1）"
    | _, _ => elabTerm (← `(STensor.badd $a $b)) none
