import Expert.Core
import Lean

/-!
# DSLExpert：嵌入 Lean 的專家系統 DSL

語法：
```
expert 名稱 where
  fact    述詞(參數, ...)
  rule    頭部 if 條件1, 條件2, ...
  ask     述詞1, 述詞2, ...          -- 可詢問的述詞
  answer  地面文字 yes|no            -- 預先給定的使用者回答
end

#query 名稱 地面或含變數文字
```
大寫開頭的識別字是變數（如 `X`），小寫開頭是常數（如 `alice`）。
-/

namespace Expert.DSL

open Expert

/-- DSL 的語句（展開後的內部表示）。 -/
inductive Stmt where
  | fact (l : Lit)
  | rule (h : Lit) (body : List Lit)
  | ask (ps : List String)
  | answer (l : Lit) (b : Bool)

/-- 把語句列表編譯成知識庫；規則名稱依語句位置產生。 -/
def Stmt.ofStmts (ss : List Stmt) : KB :=
  let idxd := (List.range ss.length).zip ss
  let rules : List Rule := idxd.filterMap (fun p =>
    match p.2 with
    | .fact l => some { name := s!"fact{p.1}:{l.pred}", head := l, body := [] }
    | .rule h b => some { name := s!"rule{p.1}:{h.pred}", head := h, body := b }
    | _ => none)
  let asks : List String := ss.foldl (fun acc s =>
    match s with
    | .ask ps => acc ++ ps
    | _ => acc) []
  let ans : List (Lit × Bool) := ss.filterMap (fun s =>
    match s with
    | .answer l b => some (l, b)
    | _ => none)
  { rules := rules, askable := asks, answers := ans }

end Expert.DSL

namespace Expert.DSL

open Lean

declare_syntax_cat xterm
syntax ident : xterm

declare_syntax_cat xlit
syntax ident "(" xterm,* ")" : xlit

declare_syntax_cat xstmt
syntax "fact" xlit : xstmt
syntax "rule" xlit "if" xlit,+ : xstmt
syntax "ask" ident,+ : xstmt
syntax "answer" xlit ident : xstmt

syntax "expert" ident "where" xstmt* "end" : command
syntax "#query" ident xlit : command

open Macro

/-- 字串常數的表達式。 -/
def strLit (s : String) : MacroM (TSyntax `term) := `($(Lean.quote s))

/-- 識別字 → 項的表達式：大寫為變數，小寫為常數。 -/
def termOf (t : TSyntax `xterm) : MacroM (TSyntax `term) := do
  match t with
  | `(xterm| $x:ident) =>
    let s := x.getId.toString
    if s.front.isUpper then `(Expert.v $(Lean.quote s))
    else `(Expert.c $(Lean.quote s))
  | _ => Macro.throwUnsupported

/-- 文字 → Lit 表達式。 -/
def litOf (l : TSyntax `xlit) : MacroM (TSyntax `term) := do
  match l with
  | `(xlit| $p:ident ( $args:xterm,* )) =>
    let ts ← args.getElems.mapM termOf
    let lst ← `([$ts,*])
    let ps ← strLit p.getId.toString
    `(Expert.lit $ps $lst)
  | _ => Macro.throwUnsupported

/-- 語句 → Stmt 表達式。 -/
def stmtOf (s : TSyntax `xstmt) : MacroM (TSyntax `term) := do
  match s with
  | `(xstmt| fact $l:xlit) =>
    let lt ← litOf l
    `(Expert.DSL.Stmt.fact $lt)
  | `(xstmt| rule $h:xlit if $bs:xlit,*) =>
    let ht ← litOf h
    let bts ← bs.getElems.mapM litOf
    `(Expert.DSL.Stmt.rule $ht [$bts,*])
  | `(xstmt| ask $ids:ident,*) =>
    let names ← ids.getElems.mapM (fun i => strLit i.getId.toString)
    `(Expert.DSL.Stmt.ask [$names,*])
  | `(xstmt| answer $l:xlit $v:ident) =>
    let lt ← litOf l
    let bt : TSyntax `term ←
      if v.getId.toString == "yes" then `(true)
      else if v.getId.toString == "no" then `(false)
      else Macro.throwError "answer 的值必須是 yes 或 no"
    `(Expert.DSL.Stmt.answer $lt $bt)
  | _ => Macro.throwUnsupported

macro_rules
  | `(expert $name:ident where $ss:xstmt* end) => do
    let ts ← ss.mapM stmtOf
    `(def $name : Expert.KB := Expert.DSL.Stmt.ofStmts [$ts,*])

macro_rules
  | `(#query $kb:ident $g:xlit) => do
    let gt ← litOf g
    `(#eval (Expert.query $kb $gt).map (fun r => (Expert.showLit r.1, r.2)))

end Expert.DSL
