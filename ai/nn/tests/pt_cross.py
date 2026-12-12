# 驗證 Lean 寫出的 .pt 可被 torch.load 正確讀回（先跑 tests/Check.lean 產生 /tmp/nn_test.pt）
# 並寫出 /tmp/torch_ref.pt 供 tests/LoadTorch.lean 驗證 Lean 端讀取。
import torch

sd = torch.load("/tmp/nn_test.pt")
assert list(sd.keys()) == ["0.weight", "0.bias", "1.weight"], sd.keys()
assert sd["0.weight"].shape == (2, 3)
assert torch.allclose(sd["0.weight"], torch.tensor([[0.1, 0.2, 0.3], [0.4, 0.5, 0.6]]), atol=1e-6)
assert torch.allclose(sd["0.bias"], torch.tensor([1.0, -2.5, 3.25]), atol=1e-6)
assert sd["1.weight"].shape == (2, 2, 2)
print("pt_cross: torch.load 讀 Lean 寫出的 .pt ✓")

ref = {"w": torch.arange(6, dtype=torch.float32).reshape(2, 3),
       "b": torch.tensor([1.5, -2.5], dtype=torch.float32)}
torch.save(ref, "/tmp/torch_ref.pt")
print("pt_cross: 已寫 /tmp/torch_ref.pt（供 tests/LoadTorch.lean 驗證）")
