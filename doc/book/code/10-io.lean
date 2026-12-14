/-!
# 第十章：IO——與真實世界溝通

- 前一章：[09-monads.lean](09-monads.lean)
- 執行：`lake env lean doc/book/code/10-io.lean`

IO 是最實用的 Monad：每一步都會對真實世界產生副作用（印字、讀檔），
而 Lean 用型別把這些「不純」的運算明確標記出來——
`IO α` 型別的值就是「執行後會得到 α 的動作」。
-/

/-! ## 1. 印出與讀入 -/

#eval IO.println "Hello, IO!"
#eval IO.print "不換行"
#eval IO.println ""

/-! `IO.println` 的型別是 `String → IO Unit`：
吃一個字串，回傳「一個 IO 動作，執行後沒有結果（Unit）」。
`#eval` 會真的執行這個動作。

在一般程式裡，串接多個 IO 動作就是 do： -/

def greetAll : IO Unit := do
  let names := ["Alice", "Bob", "Cindy"]
  for n in names do
    IO.println s!"你好，{n}！"

#eval greetAll

/-! ## 2. 檔案讀寫 -/

def path := "/tmp/lean_book_demo.txt"

#eval IO.FS.writeFile path "第一行\n第二行\n" -- 寫入（覆蓋）
#eval IO.FS.readFile path -- 整個讀回來
#eval IO.FS.lines path -- 逐行 → Array String
#eval System.FilePath.pathExists path -- 存在嗎？
#eval IO.FS.removeFile path -- 刪除
#eval System.FilePath.pathExists path -- 沒了

/-! `IO.FS.writeFile` 的型別是 `FilePath → String → IO Unit`。
所有的副作用都留在 `IO` 裡——純函數絕不偷讀檔案，
這讓 Lean 程式的「哪裡有副作用」一目了然。

## 3. 例外處理：try / catch

讀不存在的檔案會丟出 `IO.Error`。用 try/catch 攔截： -/

def safeRead (p : String) : IO String :=
  try
    IO.FS.readFile p
  catch e =>
    pure s!"（讀不到：{e}）"

#eval IO.FS.writeFile "/tmp/book_exists.txt" "存在的檔案"
#eval safeRead "/tmp/book_exists.txt" -- 正常讀到
#eval safeRead "/tmp/lean_book_demo.txt" -- 已被刪除 → 錯誤訊息

/-! `catch e =>` 綁定錯誤值；`pure` 把字串包回 IO——
在 do 裡最後一行會自動 pure，這裡是單行所以明寫。

也可以**自己丟出**錯誤：`throw`。 -/

def requireEven (n : Nat) : IO Nat :=
  if n % 2 == 0 then pure n
  else throw (IO.userError s!"{n} 不是偶數")

#eval requireEven 4
#eval try
  let _ ← requireEven 5
  pure "ok"
catch e =>
  pure s!"攔截：{e}"

/-! ## 4. 環境與時間 -/

#eval (do
  let home ← IO.getEnv "HOME"
  match home with
  | some h => IO.println s!"HOME = {h}"
  | none => IO.println "沒有 HOME" : IO Unit)

#eval IO.monoMsNow -- 開機以來的毫秒數（量測用）

def timedSum : IO Unit := do
  let t0 ← IO.monoMsNow
  let s := (List.range 100000).foldl (· + ·) 0
  let t1 ← IO.monoMsNow
  IO.println s!"1..100000 的和 = {s}（耗時 {t1 - t0} 毫秒）"

#eval timedSum

/-! ## 5. 把動作組合起來：IO 也是 Monad

`←` 在 IO 裡表示「執行動作、取出結果」。
下面把讀檔、處理、寫回組成一個管線： -/

def upcaseFile (src dst : String) : IO Unit := do
  let content ← IO.FS.readFile src -- 執行：讀檔
  let upper := content.toUpper -- 純運算：不需要 ←
  IO.FS.writeFile dst upper -- 執行：寫檔

#eval IO.FS.writeFile "/tmp/src.txt" "hello lean\n"
#eval upcaseFile "/tmp/src.txt" "/tmp/dst.txt"
#eval IO.FS.readFile "/tmp/dst.txt"

/-! 注意 `upper` 沒有 `←`——它不是 IO 動作，只是普通值。
Type system 逼你分清楚「動作」與「值」，這是 IO Monad 的核心價值。

## 6. 完整小程式：main

真正的執行檔從 `main` 開始。下面是一個命令列字數統計工具——
用 `lake env lean --run` 執行它看看：

```bash
echo "hello lean world" > /tmp/wc.txt
lake env lean --run doc/book/code/10-io.lean /tmp/wc.txt
```
-/

def wc (path : String) : IO Unit := do
  let text ← IO.FS.readFile path
  let lines := (text.splitOn "\n").dropLast.length
  let words := text.splitOn " " |>.filter (· != "") |>.length
  let chars := text.length
  IO.println s!"行數 = {lines}，詞數 = {words}，字元數 = {chars}"

def main (args : List String) : IO Unit := do
  match args with
  | [path] => wc path
  | _ => IO.println "用法：lean --run doc/book/code/10-io.lean <檔案路徑>"

/-! 在 REPL（第一章）裡用 `:import` 不方便跑 main，
但本書各章的 `#eval` 都可以在 REPL 中逐行輸入執行。
從第一頁到這裡，你已經會讀寫任何 Lean 程式了。

## 重點回顧

1. `IO α` = 「執行後得到 α 的動作」；副作用全部顯式標記
2. `IO.println`、`IO.FS.writeFile/readFile/lines/removeFile`
3. `try/catch` 攔 `IO.Error`；`throw` 自行丟出
4. `←` 執行動作取結果；純值不需要 `←`
5. 執行檔進入點：`def main (args : List String) : IO Unit`

下一章：證明——Lean 與其他語言真正分道揚鑣的地方。 -/
