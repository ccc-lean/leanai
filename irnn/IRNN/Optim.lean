import IRNN.Layers

/-! # IRNN 最佳化器

- `sgdStep`：隨機梯度下降
- `Adam`：Adam（含 momentum/variance 狀態）
- `trainStep`：建圖 → 前向 → 反向 → 更新的單一步驟 -/

namespace IRNN
open IR

/-- SGD 一步：`W ← W - lr · ∇W`。 -/
def sgdStep (lr : Float) (ls : Array Linear) (grads : Array (Option Tensor)) : IO Unit := do
  for l in ls do
    let w ← l.wRef.get
    let wid ← l.wId.get
    match grads.getD wid none with
    | some g =>
      let nw := (Tensor.map2 (fun a g => a - lr * g) w g).toOption.getD w
      l.wRef.set nw
    | none => pure ()
    let b ← l.bRef.get
    let bid ← l.bId.get
    match grads.getD bid none with
    | some g =>
      let nb := (Tensor.map2 (fun a g => a - lr * g) b g).toOption.getD b
      l.bRef.set nb
    | none => pure ()

/-- Adam 最佳化器狀態。 -/
structure Adam where
  lr : Float
  beta1 : Float
  beta2 : Float
  eps : Float
  mRef : IO.Ref (Array Tensor)
  vRef : IO.Ref (Array Tensor)
  tRef : IO.Ref Nat

def Adam.create (lr : Float) : IO Adam := do
  let m ← IO.mkRef (#[] : Array Tensor)
  let v ← IO.mkRef (#[] : Array Tensor)
  let t ← IO.mkRef 0
  return { lr := lr, beta1 := 0.9, beta2 := 0.999, eps := 1.0e-8, mRef := m, vRef := v, tRef := t }

/-- Adam 一步（對所有層的 W 與 b）。 -/
def Adam.update (opt : Adam) (ls : Array Linear) (grads : Array (Option Tensor)) : IO Unit := do
  let mut refs : Array (IO.Ref Tensor) := #[]
  let mut gts : Array (Option Tensor) := #[]
  for l in ls do
    let wid ← l.wId.get
    refs := refs.push l.wRef
    gts := gts.push (grads.getD wid none)
    let bid ← l.bId.get
    refs := refs.push l.bRef
    gts := gts.push (grads.getD bid none)
  let mut mArr ← opt.mRef.get
  let mut vArr ← opt.vRef.get
  let t ← opt.tRef.get
  opt.tRef.set (t + 1)
  let tF := Float.ofNat (t + 1)
  let bc1 := 1 - Float.pow opt.beta1 tF
  let bc2 := 1 - Float.pow opt.beta2 tF
  let mut k := 0
  for slot in refs do
    let r := slot
    let go := gts.getD k none
    if let some g := go then
      let cur ← r.get
      let m0 := mArr.getD k (Tensor.zeros cur.shape)
      let v0 := vArr.getD k (Tensor.zeros cur.shape)
      let m1 ← liftEO (Tensor.map2 (fun m gi => opt.beta1 * m + (1 - opt.beta1) * gi) m0 g)
      let v1 ← liftEO (Tensor.map2 (fun v gi => opt.beta2 * v + (1 - opt.beta2) * gi * gi) v0 g)
      if k < mArr.size then mArr := mArr.set! k m1 else mArr := mArr.push m1
      if k < vArr.size then vArr := vArr.set! k v1 else vArr := vArr.push v1
      let mhat := Tensor.map1 (fun x => x / bc1) m1
      let vhat := Tensor.map1 (fun x => x / bc2) v1
      let denom := Tensor.map1 (fun x => Float.sqrt x + opt.eps) vhat
      let step1 ← liftEO (Tensor.map2 (fun mh d => mh / d) mhat denom)
      let newV ← liftEO (Tensor.map2 (fun c s => c - opt.lr * s) cur step1)
      r.set newV
    k := k + 1
  opt.mRef.set mArr
  opt.vRef.set vArr

/-- 建圖 → 前向 → 反向 → 更新的單一訓練步驟，回傳損失。 -/
def trainStep (ls : Array Linear) (hiddenAct : Var → M Var) (X Y : Tensor)
    (update : Array (Option Tensor) → IO Unit) : IO (Except String Float) := do
  try
    let act : M Var := do
      let x ← inputV X
      let out ← mlpV ls x hiddenAct
      let t ← inputV Y
      mse out t
    let (loss, tape) ← act.run #[]
    let grads ← backwardTape tape loss.id
    update grads
    return .ok (loss.value.data.getD 0 0)
  catch e =>
    return .error (toString e)

/-- 只做前向評估損失（不更新）。 -/
def evalLoss (ls : Array Linear) (hiddenAct : Var → M Var) (X Y : Tensor) : IO (Except String Float) := do
  try
    let act : M Var := do
      let x ← inputV X
      let out ← mlpV ls x hiddenAct
      let t ← inputV Y
      mse out t
    let (loss, _) ← act.run #[]
    return .ok (loss.value.data.getD 0 0)
  catch e =>
    return .error (toString e)

end IRNN
