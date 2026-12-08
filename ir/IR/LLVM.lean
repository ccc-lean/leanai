import IR.Tensor
import IR.Graph

/-! # LLVM IR 輸出（Phase 5）

將 IR 圖輸出為 LLVM IR `.ll` 文字。產生的 `.ll` 可交給 `llc` 做 AOT 編譯，
或用 `lli` 直譯執行（需安裝 LLVM 工具鏈）。

v1 範圍：宣告 runtime 函數（`@mlr_matmul`）與 elementwise kernel 的直線碼；
matmul 以 `call void @mlr_matmul(...)` 呼叫；reduce 暫不支援（標記為 TODO）。 -/

namespace IR
open Lean

/-- 二元運算的 LLVM IR 指令（f32）。 -/
def binOpLLVM : BinOp → String
  | .add => "fadd float"
  | .sub => "fsub float"
  | .mul => "fmul float"
  | .div => "fdiv float"

/-- 一元運算的 LLVM IR（f32，使用 libm 宣告）。 -/
def unOpLLVM (op : UnOp) (result : String) (operand : String) : String :=
  match op with
  | .relu =>
    s!"  {result}_c = fcmp ogt float {operand}, 0.000000e+00\n" ++
      s!"  {result} = select i1 {result}_c, float {operand}, float 0.000000e+00"
  | .sigmoid =>
    s!"  {result}_f64 = fpext float {operand} to double\n" ++
      s!"  {result}_neg = fneg double {result}_f64\n" ++
      s!"  {result}_exp = call double @llvm.exp.f64(double {result}_neg)\n" ++
      s!"  {result}_d = fadd double {result}_exp, 1.000000e+00\n" ++
      s!"  {result}_inv = fdiv double 1.000000e+00, {result}_d\n" ++
      s!"  {result} = fptrunc double {result}_inv to float"
  | .tanh =>
    s!"  {result}_f64 = fpext float {operand} to double\n" ++
      s!"  {result}_t = call double @llvm.tanh.f64(double {result}_f64)\n" ++
      s!"  {result} = fptrunc double {result}_t to float"
  | .exp =>
    s!"  {result}_f64 = fpext float {operand} to double\n" ++
      s!"  {result}_e = call double @llvm.exp.f64(double {result}_f64)\n" ++
      s!"  {result} = fptrunc double {result}_e to float"
  | .neg => s!"  {result} = fneg float {operand}"

/-- 將 IR 圖輸出為 LLVM IR `.ll` 文字。
    僅支援 elementwise 與 matmul（matmul 以 runtime 呼叫）。 -/
def Graph.toLLVM (g : Graph) : Except String String := do
  let shapes ← g.validate
  -- 計算每個節點在 arena 中的 offset（以元素數計）
  let mut offsets : Array Nat := #[]
  let mut curOffset := 0
  for s in shapes do
    offsets := offsets.push curOffset
    curOffset := curOffset + s.foldl (· * ·) 1
  let totalElems := curOffset

  let mut lines : Array String := #[]
  lines := lines.push "; leanai IR graph → LLVM IR"
  lines := lines.push s!"; {g.nodes.size} nodes, {totalElems} f32 elements"
  lines := lines.push ""
  lines := lines.push "declare void @mlr_matmul(ptr, ptr, ptr, i64, i64, i64)"
  lines := lines.push "declare double @llvm.exp.f64(double)"
  lines := lines.push "declare double @llvm.tanh.f64(double)"
  lines := lines.push ""
  lines := lines.push "define void @ir_graph(ptr %arena) {"
  lines := lines.push "entry:"
  -- 每個節點配置一塊 arena：先發射所有 getelementptr（每節點恰好一次）
  for i in [0:g.nodes.size] do
    lines := lines.push s!"  %p{i} = getelementptr float, ptr %arena, i64 {offsets[i]!}"
  lines := lines.push ""

  for i in [0:g.nodes.size] do
    let off := offsets[i]!
    match g.nodes[i]! with
    | .input _ _ =>
      lines := lines.push s!"  ; node {i}: input (shape {shapes[i]!}) at offset {off}"
    | .const _ _ =>
      lines := lines.push s!"  ; node {i}: const (data preloaded into arena) at offset {off}"
    | .bin op a b =>
      lines := lines.push s!"  %x{i} = load float, ptr %p{a}"
      lines := lines.push s!"  %y{i} = load float, ptr %p{b}"
      lines := lines.push s!"  %v{i} = {binOpLLVM op} %x{i}, %y{i}"
      lines := lines.push s!"  store float %v{i}, ptr %p{i}"
    | .un op a =>
      lines := lines.push s!"  %x{i} = load float, ptr %p{a}"
      let llvmCode := unOpLLVM op s!"%v{i}" s!"%x{i}"
      for line in llvmCode.splitOn "\n" do
        lines := lines.push line
      lines := lines.push s!"  store float %v{i}, ptr %p{i}"
    | .matmul a b =>
      let sa := shapes[a]!
      let sb := shapes[b]!
      lines := lines.push s!"  call void @mlr_matmul(ptr %p{a}, ptr %p{b}, ptr %p{i}, i64 {sa[0]!}, i64 {sb[1]!}, i64 {sa[1]!})"
    | .reduce _ _ _ _ =>
      lines := lines.push s!"  ; node {i}: reduce (TODO: not yet supported in LLVM output)"
  lines := lines.push "  ret void"
  lines := lines.push "}"
  return String.intercalate "\n" lines.toList

end IR
