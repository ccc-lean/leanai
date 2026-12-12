import NN

open NN Tensor Lib

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def close (a b : Float) : Bool := Float.abs (a - b) < 1e-6

def main : IO Unit := do
  let mut results : Array Bool := #[]

  -- CRC32 已知值
  results := results.push (← check "Zip.crc32(\"123456789\") = 0xCBF43926"
    (Zip.crc32 ("123456789".toUTF8) == 0xCBF43926))

  -- ZIP 寫讀 roundtrip
  let files := #[Zip.FileEntry.mk "a/x.txt" "hello".toUTF8,
                 Zip.FileEntry.mk "a/data/0" ("並".toUTF8 ++ "中文".toUTF8)]
  let zipped := Zip.write files
  match Zip.read zipped with
  | .ok entries => do
    let okN := entries.size == 2 && (entries.any (·.name == "a/x.txt"))
    let e0 := entries.find? (·.name == "a/x.txt")
    let body := match e0 with
      | some e => (Zip.slice zipped e).toOption.getD ByteArray.empty
      | none => ByteArray.empty
    results := results.push (← check "ZIP roundtrip（名稱與內容）" (okN && body == "hello".toUTF8))
  | .error e => results := results.push (← check s!"ZIP roundtrip 錯誤：{e}" false)

  -- f32 舍入：1/3 與 0.5
  results := results.push (← check "f32 舍入（0.5 精確、1/3 誤差 < 1e-7）"
    (close (f32At (f32Bytes #[0.5]) 0) 0.5 &&
     Float.abs (f32At (f32Bytes #[1.0 / 3.0]) 0 - 1.0 / 3.0) < 1e-7))

  -- saveParams → loadParams roundtrip（含 1/2/3 維形狀）
  let names := #["0.weight", "0.bias", "1.weight"]
  let params : Array (NDArray Float) :=
    #[{ shape := #[2, 3], data := #[0.1, 0.2, 0.3, 0.4, 0.5, 0.6] },
      { shape := #[3], data := #[1.0, -2.5, 3.25] },
      { shape := #[2, 2, 2], data := (Array.range 8).map (fun i => (i.toFloat + 1) / 7) }]
  saveParams "/tmp/nn_test.pt" names params
  let loaded ← loadParams "/tmp/nn_test.pt"
  let okCount := loaded.length == 3 && (loaded.map (·.1)) == names.toList
  let shapesOk := (loaded.all (fun p => match p.1 with
    | "0.weight" => p.2.shape == #[2, 3]
    | "0.bias" => p.2.shape == #[3]
    | _ => p.2.shape == #[2, 2, 2]))
  let vOk := (loaded.all (fun p => (p.2.data.zip
    (match p.1 with
     | "0.weight" => params[0]!.data
     | "0.bias" => params[1]!.data
     | _ => params[2]!.data)).all (fun q => close q.1 q.2)))
  results := results.push (← check "saveParams → loadParams roundtrip（鍵名、形狀、值）"
    (okCount && shapesOk && vOk))

  -- Sequential.save / loadInto（用 Demo 的 XOR 模型）
  let m : Sequential := { layers := [linearLayer 2 8 1, .tanh, linearLayer 8 1 7, .sigmoid] }
  m.save "/tmp/nn_seq.pt"
  let m2 ← m.loadInto "/tmp/nn_seq.pt"
  let same := (m.params.zip m2.params).all (fun q => (q.1.data.zip q.2.data).all (fun r => close r.1 r.2))
  results := results.push (← check "Sequential.save → loadInto roundtrip" same)

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
