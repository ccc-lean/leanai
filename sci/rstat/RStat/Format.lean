import RStat.Special

namespace RStat

def pow10 (k : Nat) : Float := Float.pow 10 k.toFloat

/-- 把整數值的 Float 轉為 Int（用於指數）。 -/
def floatToInt (e : Float) : Int :=
  if e >= 0 then (e.toUInt64.toNat : Int) else -((-e).toUInt64.toNat : Int)

/-- 固定 p 位小數的字串表示。 -/
def fmtFixed (x : Float) (p : Nat) : String :=
  if x.isNaN then "NaN"
  else if x == inf then "Inf"
  else if x == -inf then "-Inf"
  else
    let neg := x < 0
    let scaled := (Float.abs x * pow10 p).round
    let n := scaled.toUInt64.toNat
    let base := (10 : Nat) ^ p
    let ip := n / base
    let fp := n % base
    let sign := if neg && n != 0 then "-" else ""
    if p == 0 then sign ++ toString ip
    else
      let fs := toString fp
      let padded := String.join (List.replicate (p - fs.length) "0") ++ fs
      sign ++ toString ip ++ "." ++ padded

/-- 有效位數表示，等同 R 的 `format(x, digits = d)` 對單一數值的效果。 -/
def fmtSig (x : Float) (digits : Nat) : String :=
  if x.isNaN then "NaN"
  else if x == 0 then "0"
  else if x == inf || x == -inf then fmtFixed x 0
  else
    let e := floatToInt (Float.floor (Float.log10 (Float.abs x)))
    let p : Int := (digits : Int) - 1 - e
    if p >= 0 then fmtFixed x p.toNat
    else
      let m := pow10 (-p).toNat
      fmtFixed (Float.round (x / m) * m) 0

/-- 去掉小數點後多餘的零（例如 `9.000` → `9`、`5.50` → `5.5`），等同 R 對單一數值的 `format`。 -/
def stripZeros (s : String) : String :=
  if s.contains '.' then
    let cs := (s.toList.reverse.dropWhile (· == '0'))
    let cs := (match cs with
      | '.' :: rest => rest
      | _ => cs)
    String.join (cs.reverse.map Char.toString)
  else s

/-- 有效位數表示並去掉多餘的零。 -/
def fmtNum (x : Float) (digits : Nat) : String := stripZeros (fmtSig x digits)

/-- 科學記號，例如 `1.234e-05`（指數至少兩位）。 -/
def fmtSci (x : Float) : String :=
  let e := floatToInt (Float.floor (Float.log10 x))
  let mant := if e >= 0 then x / pow10 e.toNat else x * pow10 (-e).toNat
  let aE := if e < 0 then -e else e
  let expDigits := toString aE.toNat
  let expPad := String.join (List.replicate (2 - expDigits.length) "0") ++ expDigits
  fmtFixed mant 3 ++ "e" ++ (if e < 0 then "-" else "+") ++ expPad

/-- p 值的顯示格式，等同 R 的 `format.pval`（digits = 4）。 -/
def fmtPval (p : Float) : String :=
  if p < 2.2e-16 then "< 2.2e-16"
  else if p < 1e-4 then fmtSci p
  else fmtSig p 4

end RStat
