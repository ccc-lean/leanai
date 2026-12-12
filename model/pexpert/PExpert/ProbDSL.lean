import PExpert.ProbCore
import Lean

/-!
# ProbExpert DSL（貝氏網路 + 變數消去）

```
probexpert 名稱 where
  prior     變數 機率                        -- 根變數的先驗
  causes    原因 -> 結果 機率                -- noisy-OR 因果（自動展開成 CPT）
  leak      變數 機率                        -- noisy-OR 的無因機率
  cpt       變數 : 機率                      -- 無父節點的 CPT 列
  cpt       變數 given 父 值, 父 值, ... : 機率   -- 任意 CPT 列
  evidence  變數 yes|no                      -- 證據
end

#prob   名稱 變數     -- 單一變數的後驗 P(變數 | 證據)
#post   名稱          -- 所有非證據變數的後驗
#verify 名稱          -- 變數消去與列舉交叉驗證
```
機率寫成 `a/b`，例如 `99/100`。編譯期檢查機率範圍。
-/

namespace ProbExpert.DSL

open Lean Macro

declare_syntax_cat pprob
syntax num "/" num : pprob
syntax num : pprob

declare_syntax_cat xcond
syntax ident ident : xcond

declare_syntax_cat pstmt
syntax "prior" ident pprob : pstmt
syntax "causes" ident "->" ident pprob : pstmt
syntax "leak" ident pprob : pstmt
syntax "cpt" ident ":" pprob : pstmt
syntax "cpt" ident "given" xcond,+ ":" pprob : pstmt
syntax "evidence" ident ident : pstmt

syntax "probexpert" ident "where" pstmt* "end" : command
syntax "#prob" ident ident : command
syntax "#post" ident : command
syntax "#verify" ident : command

/-- 字串常數的表達式。 -/
def strLit (s : String) : MacroM (TSyntax `term) := `($(Lean.quote s))

/-- 是非值 yes/no → Bool 表達式。 -/
def yesNo (b : Syntax) : MacroM (TSyntax `term) := do
  let s := b.getId.toString
  if s == "yes" then `(true)
  else if s == "no" then `(false)
  else Macro.throwError "值必須是 yes 或 no"

/-- 機率字面值：編譯期檢查範圍並轉為 Rat 表達式。 -/
def probOf (p : TSyntax `pprob) : MacroM (TSyntax `term) := do
  match p with
  | `(pprob| $n:num / $d:num) =>
    let nv := n.getNat
    let dv := d.getNat
    if dv == 0 || nv > dv then Macro.throwError "機率必須介於 0 與 1 之間"
    `(($n : Rat) / ($d : Rat))
  | `(pprob| $n:num) =>
    let nv := n.getNat
    if nv > 1 then Macro.throwError "機率必須介於 0 與 1 之間"
    `(($n : Rat))
  | _ => Macro.throwUnsupported

/-- 條件列表 → Assign 表達式。 -/
def condsOf (cs : Array (TSyntax `xcond)) : MacroM (TSyntax `term) := do
  let items ← cs.mapM (fun c =>
    match c with
    | `(xcond| $a:ident $b:ident) => do
      let an ← strLit a.getId.toString
      let bv ← yesNo b
      `(($an, $bv))
    | _ => Macro.throwUnsupported)
  `([$items,*])

def stmtOf (s : TSyntax `pstmt) : MacroM (TSyntax `term) := do
  match s with
  | `(pstmt| prior $v:ident $p:pprob) =>
    let vs ← strLit v.getId.toString
    let pt ← probOf p
    `(ProbExpert.Stmt.prior $vs $pt)
  | `(pstmt| causes $c:ident -> $e:ident $p:pprob) =>
    let cs ← strLit c.getId.toString
    let es ← strLit e.getId.toString
    let pt ← probOf p
    `(ProbExpert.Stmt.causes $cs $es $pt)
  | `(pstmt| leak $v:ident $p:pprob) =>
    let vs ← strLit v.getId.toString
    let pt ← probOf p
    `(ProbExpert.Stmt.leak $vs $pt)
  | `(pstmt| cpt $v:ident : $p:pprob) =>
    let vs ← strLit v.getId.toString
    let pt ← probOf p
    `(ProbExpert.Stmt.cpt $vs [] $pt)
  | `(pstmt| cpt $v:ident given $cs:xcond,* : $p:pprob) =>
    let vs ← strLit v.getId.toString
    let cl ← condsOf cs.getElems
    let pt ← probOf p
    `(ProbExpert.Stmt.cpt $vs $cl $pt)
  | `(pstmt| evidence $v:ident $b:ident) =>
    let vs ← strLit v.getId.toString
    let bt ← yesNo b
    `(ProbExpert.Stmt.evidence $vs $bt)
  | _ => Macro.throwUnsupported

macro_rules
  | `(probexpert $name:ident where $ss:pstmt* end) => do
    let ts ← ss.mapM stmtOf
    `(def $name : ProbExpert.Model := ProbExpert.Model.ofStmts [$ts,*])

macro_rules
  | `(#prob $m:ident $v:ident) => do
    let vs ← strLit v.getId.toString
    `(#eval ProbExpert.reportOne $m $vs)

macro_rules
  | `(#post $m:ident) => `(#eval ProbExpert.reportAll $m)

macro_rules
  | `(#verify $m:ident) => `(#eval ProbExpert.verifyVE $m)

end ProbExpert.DSL
