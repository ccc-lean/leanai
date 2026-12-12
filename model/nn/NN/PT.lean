import Lib
import NN.Layers
import Lean.Data.Json

open Lib




/-! # PyTorch `.pt` 模型檔的讀寫

`torch.save(state_dict, "model.pt")` 的格式（1.6 版之後）：
一個 STORED 的 ZIP 檔，內含

- `<前綴>/data.pkl`：pickle（protocol 2）描述的「名稱 → tensor」字典；
  每個 tensor 以 `torch._utils._rebuild_tensor_v2(storage, offset, size, stride, …)`
  表示，storage 以 persistent id（`('storage', FloatStorage/DoubleStorage, 檔名, 裝置, 元素數)`）
  指向 `<前綴>/data/<key>` 的原始 little-endian 位元組。

本模組提供：

- `saveParams path names params`：以 PyTorch 預設的 float32 寫出 `.pt`
  （`Float.toFloat32` 為硬體捨入），可用 `torch.load(path)` 讀回。
- `loadParams path`：讀取 `.pt`（支援 FloatStorage／DoubleStorage，
  含非連續 stride 的視圖），其他 dtype 的 tensor 會被略過。
- `Sequential.save`／`Sequential.loadInto`：以 `"i.weight"`／`"i.bias"`
  命名（`i` 為 linear 層序號）直接存取整個模型。

值的型別是 Lean 的 `Float`（64 位元）：寫入 float32 會有捨入誤差，
讀入 float32 自動升為 float64。 -/

namespace NN
open Tensor

/-! ## float32 ↔ float64 位元轉換 -/

/-- 取出 f32 位元（little-endian 4 bytes）並轉成 `Float`。 -/
def f32At (b : ByteArray) (i : Nat) : Float :=
  let bits : UInt32 :=
    (b[i]!.toUInt32) ||| ((b[i+1]!.toUInt32) <<< 8) |||
    ((b[i+2]!.toUInt32) <<< 16) ||| ((b[i+3]!.toUInt32) <<< 24)
  (Float32.ofBits bits).toFloat

/-- 取出 f64 位元（little-endian 8 bytes）並轉成 `Float`。 -/
def f64At (b : ByteArray) (i : Nat) : Float :=
  let bits : UInt64 := Id.run do
    let mut v : UInt64 := 0
    for k in [0:8] do
      v := v ||| ((b[i + k]!.toUInt64) <<< ((8 * k).toUInt64))
    v
  Float.ofBits bits

/-- 逐元素以 float32 位元寫入（`Float.toFloat32` 為硬體捨入）。 -/
def f32Bytes (xs : Array Float) : ByteArray :=
  (Array.range xs.size).foldl (fun (acc : ByteArray) i =>
    let bits := xs[i]!.toFloat32.toBits
    (List.range 4).foldl (fun (a : ByteArray) k =>
      a.push (((bits >>> ((8 * k).toUInt32)) &&& 0xFF).toUInt8)) acc) ByteArray.empty

/-! ## pickle 值的模型 -/

/-- pickle 反序列化後的值（只保留我們需要解讀的結構）。 -/
inductive PV where
  | none | btrue | bfalse
  | int (n : Int)
  | str (s : String)
  | global (g : String)                    -- "module name"
  | tuple (xs : Array PV)
  | list (xs : Array PV)
  | dict (kvs : Array (PV × PV))
  | persid (xs : Array PV)                 -- BINPERSID 的 persistent id tuple
  | reduce (fn : PV) (args : Array PV)     -- REDUCE（不執行，保留結構）
  deriving Repr, Inhabited

/-! ## pickle 讀取（protocol 0/2 的常用子集） -/

structure PickleState where
  data : ByteArray
  pos : Nat := 0
  stack : Array PV := #[]
  marks : Array Nat := #[]
  memo : Array PV := #[]

/-- 依 opcode 推進直到 STOP；不認得的 opcode 會回報位置。 -/
partial def unpickleLoop (st : PickleState) : Except String PV := do
  let mut s := st
  while true do
    if s.pos ≥ s.data.size then
      throw "unpickle: 資料提前結束（沒有 STOP）"
    let op := s.data[s.pos]!.toNat
    match op with
    | 0x2E =>                                               -- STOP
      match s.stack.back? with
      | some v => return v
      | none => throw "unpickle: 空的 pickle"
    | 0x80 => s := { s with pos := s.pos + 2 }              -- PROTO
    | 0x95 => s := { s with pos := s.pos + 9 }              -- FRAME
    | 0x4E => s := { s with pos := s.pos + 1, stack := s.stack.push .none }        -- NONE
    | 0x88 => s := { s with pos := s.pos + 1, stack := s.stack.push .btrue }       -- NEWTRUE
    | 0x89 => s := { s with pos := s.pos + 1, stack := s.stack.push .bfalse }      -- NEWFALSE
    | 0x4B =>                                                                -- BININT1
      s := { s with pos := s.pos + 2, stack := s.stack.push (.int (s.data[s.pos + 1]!.toNat)) }
    | 0x4D =>                                                                -- BININT2
      let v := Zip.u16le s.data (s.pos + 1)
      s := { s with pos := s.pos + 3, stack := s.stack.push (.int v) }
    | 0x4A =>                                                                -- BININT4（帶號）
      let u := Zip.u32le s.data (s.pos + 1)
      let v : Int := if u ≥ 0x80000000 then (u : Int) - 0x100000000 else (u : Int)
      s := { s with pos := s.pos + 5, stack := s.stack.push (.int v) }
    | 0x8A =>                                                                -- LONG1
      let cnt := s.data[s.pos + 1]!.toNat
      let mut v : Int := 0
      for k in [0:cnt] do
        v := v + (s.data[s.pos + 2 + k]!.toNat) * 256 ^ k
      s := { s with pos := s.pos + 2 + cnt, stack := s.stack.push (.int v) }
    | 0x47 => s := { s with pos := s.pos + 9 }              -- BINFLOAT（略過）
    | 0x58 =>                                                                -- BINUNICODE
      let len := Zip.u32le s.data (s.pos + 1)
      let start := s.pos + 5
      unless start + len ≤ s.data.size do throw "unpickle: BINUNICODE 超出範圍"
      let str := String.fromUTF8? (s.data.extract start (start + len)) |>.getD ""
      s := { s with pos := start + len, stack := s.stack.push (.str str) }
    | 0x55 =>                                                                -- SHORT_BINUNICODE
      let len := s.data[s.pos + 1]!.toNat
      let start := s.pos + 2
      let str := String.fromUTF8? (s.data.extract start (start + len)) |>.getD ""
      s := { s with pos := start + len, stack := s.stack.push (.str str) }
    | 0x63 =>                                                                -- GLOBAL（兩行文字）
      let after := s.pos + 1
      let rest := s.data.extract after s.data.size
      let nl := (0x0A : UInt8)
      let some i1 := rest.findIdx? (· == nl) | throw "unpickle: GLOBAL 格式錯誤"
      let rest2 := rest.extract (i1 + 1) rest.size
      let some i2 := rest2.findIdx? (· == nl) | throw "unpickle: GLOBAL 格式錯誤"
      let mod := String.fromUTF8? (rest.extract 0 i1) |>.getD ""
      let nm := String.fromUTF8? (rest2.extract 0 i2) |>.getD ""
      s := { s with pos := after + i1 + i2 + 2, stack := s.stack.push (.global (mod ++ " " ++ nm)) }
    | 0x28 =>                                                                -- MARK
      s := { s with pos := s.pos + 1, marks := s.marks.push s.stack.size }
    | 0x74 =>                                                                -- TUPLE
      match s.marks.back? with
      | none => throw "unpickle: TUPLE 沒有對應的 MARK"
      | some m =>
        let items := s.stack.drop m
        s := { s with stack := s.stack.take m, marks := s.marks.pop }
        s := { s with stack := s.stack.push (.tuple items) }
        s := { s with pos := s.pos + 1 }
    | 0x85 =>                                                                -- TUPLE1
      let x := s.stack.back!
      s := { s with pos := s.pos + 1, stack := (s.stack.pop).push (.tuple #[x]) }
    | 0x86 =>                                                                -- TUPLE2
      let y := s.stack.back!
      let x := s.stack[s.stack.size - 2]!
      s := { s with pos := s.pos + 1, stack := (s.stack.pop.pop).push (.tuple #[x, y]) }
    | 0x87 =>                                                                -- TUPLE3
      let z := s.stack.back!
      let y := s.stack[s.stack.size - 2]!
      let x := s.stack[s.stack.size - 3]!
      s := { s with pos := s.pos + 1, stack := (s.stack.pop.pop.pop).push (.tuple #[x, y, z]) }
    | 0x29 => s := { s with pos := s.pos + 1, stack := s.stack.push (.tuple #[]) } -- EMPTY_TUPLE
    | 0x5D => s := { s with pos := s.pos + 1, stack := s.stack.push (.list #[]) }  -- EMPTY_LIST
    | 0x7D => s := { s with pos := s.pos + 1, stack := s.stack.push (.dict #[]) }  -- EMPTY_DICT
    | 0x71 =>                                                                -- BINPUT
      let n := s.data[s.pos + 1]!.toNat
      let v := s.stack.back!
      let memo := if n < s.memo.size then s.memo.set! n v else s.memo.push v
      s := { s with pos := s.pos + 2, memo }
    | 0x68 =>                                                                -- BINGET
      let n := s.data[s.pos + 1]!.toNat
      let v := s.memo.getD n .none
      s := { s with pos := s.pos + 2, stack := s.stack.push v }
    | 0x72 =>                                                                -- LONG_BINPUT
      let n := Zip.u32le s.data (s.pos + 1)
      let v := s.stack.back!
      let memo := if n < s.memo.size then s.memo.set! n v else s.memo.push v
      s := { s with pos := s.pos + 5, memo }
    | 0x51 =>                                                                -- BINPERSID
      let v := s.stack.back!
      match v with
      | .tuple xs =>
        s := { s with pos := s.pos + 1, stack := (s.stack.pop).push (.persid xs) }
      | _ => throw "unpickle: BINPERSID 的堆疊頂不是 tuple"
    | 0x52 =>                                                                -- REDUCE
      let args := s.stack.back!
      let fn := s.stack[s.stack.size - 2]!
      let argsXs := match args with | .tuple xs => xs | _ => #[]
      s := { s with pos := s.pos + 1, stack := (s.stack.pop.pop).push (.reduce fn argsXs) }
    | 0x75 =>                                                                -- SETITEMS
      match s.marks.back? with
      | none => throw "unpickle: SETITEMS 沒有對應的 MARK"
      | some m =>
        let items := s.stack.drop m
        s := { s with stack := s.stack.take m, marks := s.marks.pop }
        let d := s.stack.back!
        match d with
        | .dict kvs =>
          let mut kvs' := kvs
          let mut i := 0
          while i + 1 < items.size do
            kvs' := kvs'.push (items[i]!, items[i + 1]!)
            i := i + 2
          s := { s with stack := (s.stack.pop).push (.dict kvs'), pos := s.pos + 1 }
        | _ => throw "unpickle: SETITEMS 的堆疊頂不是 dict"
    | 0x73 =>                                                                -- SETITEM
      let v := s.stack.back!
      let k := s.stack[s.stack.size - 2]!
      let d := s.stack[s.stack.size - 3]!
      match d with
      | .dict kvs =>
        s := { s with pos := s.pos + 1, stack := (s.stack.pop.pop.pop).push (.dict (kvs.push (k, v))) }
      | _ => throw "unpickle: SETITEM 的堆疊頂不是 dict"
    | 0x65 =>                                                                -- APPENDS
      match s.marks.back? with
      | none => throw "unpickle: APPENDS 沒有對應的 MARK"
      | some m =>
        let items := s.stack.drop m
        s := { s with stack := s.stack.take m, marks := s.marks.pop }
        let l := s.stack.back!
        match l with
        | .list xs =>
          s := { s with stack := (s.stack.pop).push (.list (xs ++ items)), pos := s.pos + 1 }
        | _ => throw "unpickle: APPENDS 的堆疊頂不是 list"
    | 0x61 =>                                                                -- APPEND
      let v := s.stack.back!
      let l := s.stack[s.stack.size - 2]!
      match l with
      | .list xs =>
        s := { s with pos := s.pos + 1, stack := (s.stack.pop.pop).push (.list (xs.push v)) }
      | _ => throw "unpickle: APPEND 的堆疊頂不是 list"
    | _ => throw s!"unpickle: 位置 {s.pos} 有不支援的 opcode（十進位 {op}）"
  throw "unpickle: unreachable"

def unpickle (b : ByteArray) : Except String PV :=
  unpickleLoop { data := b }

/-! ## pickle 寫入（protocol 2，不使用 memo opcode） -/

def binunicode (s : String) : ByteArray :=
  let bs := s.toUTF8
  Zip.setU32le ((ByteArray.empty).push 0x58) 1 bs.size ++ bs

def globalOp (module name : String) : ByteArray :=
  (ByteArray.empty).push 0x63 ++ (module ++ "\n" ++ name ++ "\n").toUTF8

def intOp (n : Nat) : ByteArray :=
  if n < 256 then
    (ByteArray.empty).push 0x4B |>.push n.toUInt8
  else if n < 65536 then
    Zip.setU16le ((ByteArray.empty).push 0x4D) 1 n
  else
    Zip.setU32le ((ByteArray.empty).push 0x4A) 1 n

/-- 把 `size`／`stride` 陣列編成 pickle tuple（1~3 個用專用 opcode）。 -/
def tupleOp (xs : Array Nat) : ByteArray :=
  match xs.size with
  | 0 => (ByteArray.empty).push 0x29    -- EMPTY_TUPLE
  | 1 => intOp xs[0]! ++ (ByteArray.empty).push 0x85
  | 2 => intOp xs[0]! ++ intOp xs[1]! ++ (ByteArray.empty).push 0x86
  | 3 => intOp xs[0]! ++ intOp xs[1]! ++ intOp xs[2]! ++ (ByteArray.empty).push 0x87
  | _ =>
    (xs.foldl (fun acc v => acc ++ intOp v) ((ByteArray.empty).push 0x28)) ++
      (ByteArray.empty).push 0x74

/-- C 語言連續（row-major）的 stride。 -/
def contiguousStride (shape : Array Nat) : Array Nat :=
  NDArray.strides shape

/-! ## state dict 的解讀 -/

/-- 從 `_rebuild_tensor_v2` 的 REDUCE 值取出
    （dtype 名稱、storage 檔名、offset、size、stride）。 -/
def tensorInfo? (v : PV) : Option (String × String × Nat × Array Nat × Array Nat) := do
  match v with
  | .reduce (.global "torch._utils _rebuild_tensor_v2") args => do
    let sto := args.getD 0 .none
    match sto with
    | .persid #[.str "storage", .global g, .str key, _, .int _] =>
      let dtype := (g.splitOn " ").getLast?.getD ""
      let offset := match args.getD 1 .none with | .int n => n.toNat | _ => 0
      let intsOf (x : PV) : Array Nat := match x with
        | .tuple xs => xs.filterMap (fun y => match y with | .int n => some n.toNat | _ => none)
        | _ => #[]
      some (dtype, key, offset, intsOf (args.getD 2 .none), intsOf (args.getD 3 .none))
    | _ => none
  | _ => none

/-- 依 size/stride（可非連續）從 storage 位元組取出元素。 -/
def gatherElems (bytes : ByteArray) (dtype : String) (offset : Nat)
    (size stride : Array Nat) : Except String (Array Float) := do
  let n := size.foldl (· * ·) 1
  let (elem, get) ←
    match dtype with
    | "FloatStorage" => pure (4, f32At bytes)
    | "DoubleStorage" => pure (8, f64At bytes)
    | d => throw s!"loadParams: 不支援的 dtype（{d}）"
  let out : Array Float := Id.run do
    let mut acc : Array Float := Array.mkEmpty n
    let mut idx : Array Nat := Array.replicate size.size 0
    for _ in [0:n] do
      let flat := offset + (idx.zip stride).foldl (fun p q => p + q.1 * q.2) 0
      if flat * elem + elem ≤ bytes.size then
        acc := acc.push (get (flat * elem))
      else
        acc := acc.push 0
      -- 多維計數器進位（row-major）
      let mut k := size.size
      let mut carry := true
      while carry && k > 0 do
        k := k - 1
        if idx[k]! + 1 < size[k]! then
          idx := idx.set! k (idx[k]! + 1)
          carry := false
        else
          idx := idx.set! k 0
    return acc
  return out

/-! ## 公開 API -/

/-- 由路徑取得 ZIP 內的前綴（torch 慣例：檔名去掉 `.pt`）。 -/
def prefixOf (path : String) : String :=
  let base := (path.splitOn "/").getLast?.getD ""
  let stem := if base.endsWith ".pt" then (base.take (base.length - 3)).toString else base
  if stem.isEmpty then "archive" else stem

/-- 把參數存成 PyTorch 的 `.pt`（float32；names 與 params 長度需相同且名稱唯一）。
    可用 `torch.load(path)` 讀回（同鍵名的 state dict）。 -/
def saveParams (path : String) (names : Array String) (params : Array (NDArray Float)) :
    IO Unit := do
  unless names.size == params.size do
    throw (IO.userError s!"saveParams: names（{names.size}）與 params（{params.size}）數量不符")
  let mut seen : Array String := #[]
  for nm in names do
    unless !seen.contains nm do
      throw (IO.userError s!"saveParams: 名稱 {nm} 重複")
    seen := seen.push nm
  let mut pkl := (ByteArray.empty).push 0x80 |>.push 0x02   -- PROTO 2
  pkl := pkl.push 0x7D                                      -- EMPTY_DICT
  pkl := pkl.push 0x28                                      -- MARK（所有 key/value 對）
  let mut files : Array Zip.FileEntry := #[]
  let archPrefix := prefixOf path
  for i in [0:names.size] do
    let name := names[i]!
    let arr := params[i]!
    let numel := arr.size
    if numel ≥ 0x80000000 then
      throw (IO.userError s!"saveParams: {name} 的元素數過大")
    let key := toString i
    pkl := pkl ++ binunicode name
    pkl := pkl ++ globalOp "torch._utils" "_rebuild_tensor_v2"
    pkl := pkl.push 0x28                 -- MARK（參數 tuple）
    pkl := pkl.push 0x28                 -- MARK（persistent id tuple）
    pkl := pkl ++ binunicode "storage"
    pkl := pkl ++ globalOp "torch" "FloatStorage"
    pkl := pkl ++ binunicode key
    pkl := pkl ++ binunicode "cpu"
    pkl := pkl ++ intOp numel
    pkl := pkl.push 0x74                 -- TUPLE（結束 persistent id）
    pkl := pkl.push 0x51                 -- BINPERSID
    pkl := pkl ++ intOp 0                -- storage_offset
    pkl := pkl ++ tupleOp arr.shape      -- size
    pkl := pkl ++ tupleOp (contiguousStride arr.shape)  -- stride
    pkl := pkl.push 0x89                 -- NEWFALSE（requires_grad）
    pkl := pkl ++ globalOp "collections" "OrderedDict"
    pkl := pkl.push 0x29                 -- EMPTY_TUPLE
    pkl := pkl.push 0x52                 -- REDUCE（OrderedDict()）
    pkl := pkl.push 0x74                 -- TUPLE（結束參數）
    pkl := pkl.push 0x52                 -- REDUCE（_rebuild_tensor_v2(...)）
    files := files.push { name := archPrefix ++ "/data/" ++ key, data := f32Bytes arr.data }
  pkl := pkl.push 0x75                    -- SETITEMS
  pkl := pkl.push 0x2E                    -- STOP
  files := files.push { name := archPrefix ++ "/data.pkl", data := pkl }
  files := files.push { name := archPrefix ++ "/version", data := "3\n".toUTF8 }
  files := files.push { name := archPrefix ++ "/byteorder", data := "little".toUTF8 }
  IO.FS.writeBinFile path (Zip.write files)

/-- 取出第一個符合條件的 ZIP 條目。 -/
def firstEntryWith (entries : Array Zip.Entry) (p : Zip.Entry → Bool) : Option Zip.Entry :=
  (entries.filter p)[0]?

/-- 從 `.pt` 位元組解出 state dict（純函數，測試用）。 -/
def loadFromBytes (bytes : ByteArray) : Except String (List (String × NDArray Float)) := do
  let entries ← Zip.read bytes
  let some pklEntry := firstEntryWith entries (fun e =>
      (e.name.endsWith "/data.pkl") || (e.name == "data.pkl"))
    | throw "loadParams: 找不到 data.pkl"
  let pklBytes ← Zip.slice bytes pklEntry
  let top ← unpickle pklBytes
  let kvs ← match top with
    | .dict kvs => pure kvs
    | _ => throw "loadParams: data.pkl 的頂層不是 dict"
  let archPrefix := (pklEntry.name.take (pklEntry.name.length - "/data.pkl".length)).toString
  let mut out : Array (String × NDArray Float) := #[]
  for kv in kvs do
    match kv with
    | (.str name, v) =>
      match tensorInfo? v with
      | none => continue
      | some (dtype, key, offset, size, stride) =>
        unless dtype == "FloatStorage" || dtype == "DoubleStorage" do
          continue   -- 略過非浮點的 tensor（例如 num_batches_tracked）
        let dataEntry := firstEntryWith entries (fun e =>
          (e.name == (archPrefix ++ "/data/" ++ key)) || (e.name.endsWith ("/data/" ++ key)))
        match dataEntry with
        | none => continue
        | some de =>
          let raw ← Zip.slice bytes de
          let xs ← gatherElems raw dtype offset size stride
          out := out.push (name, { shape := size, data := xs })
    | _ => continue
  return out.toList

/-- 讀取 `.pt`：回傳（名稱, 參數）串列（依 state dict 的順序）。 -/
def loadParams (path : String) : IO (List (String × NDArray Float)) := do
  let bytes ← IO.FS.readBinFile path
  match loadFromBytes bytes with
  | .ok r => pure r
  | .error e => throw (IO.userError e)

/-! ## Sequential 的存取 -/

/-- 依層順序產生 state dict 的鍵名：第 `i` 個 linear 層 → `"i.weight"`、`"i.bias"`。 -/
def sequentialNames (m : Sequential) : Array String := Id.run do
  let mut out : Array String := #[]
  let mut i := 0
  for l in m.layers do
    if let .linear _ _ := l then
      out := out.push s!"{i}.weight"
      out := out.push s!"{i}.bias"
    i := i + 1
  return out

/-- 把模型的參數存成 `.pt`（鍵名 `"i.weight"`／`"i.bias"`）。 -/
def Sequential.save (m : Sequential) (path : String) : IO Unit :=
  saveParams path (sequentialNames m) (m.params.toArray)

/-- 從 `.pt` 載入參數：鍵名與形狀都要對得上，回傳更新後的模型。 -/
def Sequential.loadInto (m : Sequential) (path : String) : IO Sequential := do
  let loaded ← loadParams path
  let names := sequentialNames m
  let ps := m.params.toArray
  let mut newPs : Array (NDArray Float) := Array.mkEmpty ps.size
  for q in names.zip ps do
    let nm := q.1
    let p := q.2
    match (loaded.filter (fun r => r.1 == nm)).head? with
    | none => throw (IO.userError s!"loadInto: 檔案裡找不到 {nm}")
    | some v =>
      unless v.2.shape == p.shape do
        throw (IO.userError s!"loadInto: {nm} 形狀不符（檔案 {v.2.shape}，模型 {p.shape}）")
      newPs := newPs.push v.2
  return m.setParams newPs.toList

end NN
