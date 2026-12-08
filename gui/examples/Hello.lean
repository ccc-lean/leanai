import GUI

/-! 範例：計數器與問候，示範 JS → Lean（invoke）與 Lean → JS（eval）。 -/

open GUI

def page : String :=
"<!doctype html><html><head><meta charset=\"utf-8\"><title>leanai-gui</title>
<style>body{font-family:system-ui,sans-serif;margin:2rem;color:#1d2330}
button{font-size:1rem;padding:.4rem 1rem;margin-right:.5rem}
input{font-size:1rem;padding:.35rem;margin-right:.5rem}</style></head>
<body><h1>leanai-gui</h1>
<p>計數：<span id=\"count\">0</span></p>
<p><button id=\"inc\">+1（Lean 計算）</button></p>
<p><input id=\"name\" placeholder=\"你的名字\"><button id=\"greet\">問候</button></p>
<p id=\"msg\" style=\"color:#2f855a\"></p>
<script>
" ++ leanCallScript ++ "
document.getElementById('inc').onclick = async () => {
  document.getElementById('count').textContent = await leanCall('inc');
};
document.getElementById('greet').onclick = async () => {
  await leanCall('greet', document.getElementById('name').value);
};
</script></body></html>"

/-- 計數器狀態（只在主執行緒上存取）。 -/
def main : IO Unit := do
  let counter ← IO.mkRef (0 : Nat)
  run { title := "leanai-gui hello", html := page } fun cmd arg => do
    match cmd with
    | "inc" =>
      counter.modify (· + 1)
      return toString (← counter.get)
    | "greet" =>
      let who := if arg.trimAscii.isEmpty then "世界" else arg.trimAscii.toString
      eval s!"document.getElementById('msg').textContent = {jsString ("Lean 說：你好，" ++ who)}"
      return "ok"
    | _ => return s!"unknown command: {cmd}"
