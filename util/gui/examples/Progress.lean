import GUI
import Lean.Data.Json

/-! 完整示範：JSON 協定、背景計算、主執行緒派送（進度與結果），以及資源目錄（CSS）。 -/

open GUI Lean

def isPrime (n : Nat) : Bool := Id.run do
  if n < 2 then return false
  let mut d := 2
  while d * d ≤ n do
    if n % d == 0 then return false
    d := d + 1
  return true

/-- 計算 `[0, limit)` 內的素數個數，分 20 段，每段回報一次進度（百分比）。 -/
def countPrimes (limit : Nat) (onProgress : Nat → IO Unit) : IO Nat := do
  let chunks := 20
  let mut total := 0
  for c in [0:chunks] do
    let lo := c * limit / chunks
    let hi := (c + 1) * limit / chunks
    for n in [lo:hi] do
      if isPrime n then total := total + 1
    onProgress ((c + 1) * 100 / chunks)
    IO.sleep 150   -- 讓進度肉眼可見
  return total

def handle : JsonHandler := fun cmd arg => do
  match cmd with
  | "count" =>
    let limit := (arg.getObjValAs? Nat "limit").toOption.getD 200000
    background do
      let n ← countPrimes limit fun p =>
        onMain (eval s!"setProgress({p})")
      onMain (eval s!"setResult({n})")
    return Json.mkObj [("started", toJson true)]
  | _ => return Json.mkObj [("error", toJson s!"unknown command: {cmd}")]

def main : IO Unit := do
  -- 頁面 HTML 從檔案讀入（執行目錄為專案根目錄）；注入協定輔助函式
  let page ← IO.FS.readFile "examples/progress/page.html"
  let html := page.replace "</head>" ("<script>" ++ leanJsonScript ++ "</script></head>")
  runJson { title := "leanai-gui 進度示範", html := html, assets := "examples/progress/assets" } handle
