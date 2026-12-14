import Lib
open Lib

/-- `Lib.Zip` 示範：寫出 STORED 的 ZIP 檔、再讀回並驗證 CRC。 -/
def main : IO Unit := do
  -- 1) 寫入：三個條目（含中文與多位元組內容）
  let files := #[
    Zip.FileEntry.mk "demo/readme.txt" "lib 的極簡 ZIP 示範".toUTF8,
    Zip.FileEntry.mk "demo/data/0" ("並".toUTF8 ++ "你好".toUTF8),
    Zip.FileEntry.mk "demo/binary" (ByteArray.mk #[0, 1, 2, 255, 128])]
  let zipped := Zip.write files
  IO.FS.writeBinFile "/tmp/lib_zip_demo.zip" zipped
  IO.println s!"已寫 /tmp/lib_zip_demo.zip（{zipped.size} bytes，{files.size} 個條目，STORED 無壓縮）"

  -- 2) 讀回：解析中央目錄、取出每個條目並驗證 CRC32
  let z ← IO.FS.readBinFile "/tmp/lib_zip_demo.zip"
  match Zip.read z with
  | .error e => IO.println s!"讀取失敗：{e}"
  | .ok entries => do
    IO.println s!"中央目錄共 {entries.size} 個條目："
    for e in entries do
      match Zip.slice z e with
      | .ok body => do
        let text := String.fromUTF8? body
        IO.println s!"  {e.name}（{body.size} bytes）→ {match text with | some s => s | none => s!"<二進位 {body.size} bytes>"}"
      | .error se => IO.println s!"  {e.name} 讀取失敗：{se}"

  -- 3) CRC32 已知值對照
  let crcHex := String.mk ((Nat.toDigits 16 (Zip.crc32 ("123456789".toUTF8)).toNat).map Char.toUpper)
  IO.println s!"CRC32(123456789) = 0x{crcHex}（應為 0xCBF43926）"
