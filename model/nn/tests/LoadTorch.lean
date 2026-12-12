import NN
open NN Tensor

/-- 讀取 `tests/pt_cross.py` 用 torch.save 寫出的檔案，驗證數值。 -/
def main : IO Unit := do
  let loaded ← loadParams "/tmp/torch_ref.pt"
  if loaded.map (·.1) != ["w", "b"] then
    throw (IO.userError s!"鍵名不符：{loaded.map (·.1)}")
  let w := (loaded.filter (fun p => p.1 == "w")).head!.2
  unless w.shape == #[2, 3] do
    throw (IO.userError s!"w 形狀不符：{w.shape}")
  let expect := (Array.range 6).map (fun i => i.toFloat)
  unless (w.data.zip expect).all (fun q => Float.abs (q.1 - q.2) < 1e-6) do
    throw (IO.userError s!"w 數值不符：{w.data}")
  let b := (loaded.filter (fun p => p.1 == "b")).head!.2
  unless b.shape == #[2] && (b.data.zip #[1.5, -2.5]).all (fun q => Float.abs (q.1 - q.2) < 1e-6) do
    throw (IO.userError s!"b 數值不符：{b.data}")
  IO.println "PASS  loadParams 讀 torch.save 寫出的 .pt（鍵名、形狀、數值）"
