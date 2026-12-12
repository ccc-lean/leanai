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

/-! ## 以參數列表為單位的 Adam（對應 `NN.Adam`，供 MNIST / GPT 使用） -/

/-- Adam 超參數（`wd` 為 decoupled weight decay，0 表示不使用）。 -/
structure AdamCfg where
  lr : Float := 0.01
  beta1 : Float := 0.9
  beta2 : Float := 0.999
  eps : Float := 1.0e-8
  wd : Float := 0.0

/-- 單一參數的 Adam 更新，回傳新參數、一階動量、二階動量。 -/
def adamParam (lr b1 b2 eps : Float) (t : Nat) (p g m v : Tensor) :
    Except String (Tensor × Tensor × Tensor) := do
  let m' ← Tensor.map2 (fun (a b : Float) => b1 * a + (1 - b1) * b) m g
  let v' ← Tensor.map2 (fun (a b : Float) => b2 * a + (1 - b2) * b * b) v g
  let c1 := 1 - Float.pow b1 t.toFloat
  let c2 := 1 - Float.pow b2 t.toFloat
  let delta ← Tensor.map2
    (fun (mi vi : Float) => lr * (mi / c1) / (Float.sqrt (vi / c2) + eps)) m' v'
  let p' ← Tensor.map2 (fun (a b : Float) => a - b) p delta
  pure (p', m', v')

/-- 對整個參數列表做一次 Adam 更新。 -/
def adamStep (lr b1 b2 eps : Float) (t : Nat) :
    List Tensor → List Tensor → List (Tensor × Tensor) →
    Except String (List Tensor × List (Tensor × Tensor))
  | p :: ps, g :: gs, (m, v) :: st => do
    let (p', m', v') ← adamParam lr b1 b2 eps t p g m v
    let (ps', st') ← adamStep lr b1 b2 eps t ps gs st
    pure (p' :: ps', (m', v') :: st')
  | _, _, _ => pure ([], [])

/-- 單一參數的 AdamW 更新（decoupled weight decay）：先做 Adam 的動量更新，
    再額外減去 `lr · wd · p`（不把 wd 混入梯度，動量不受影響）。 -/
def adamParamWd (lr b1 b2 eps wd : Float) (t : Nat) (p g m v : Tensor) :
    Except String (Tensor × Tensor × Tensor) := do
  let (pAdam, m', v') ← adamParam lr b1 b2 eps t p g m v
  let p' ← Tensor.map2 (fun (a b : Float) => a - lr * wd * b) pAdam p
  pure (p', m', v')

/-- 對整個參數列表做一次 AdamW 更新。 -/
def adamStepWd (lr b1 b2 eps wd : Float) (t : Nat) :
    List Tensor → List Tensor → List (Tensor × Tensor) →
    Except String (List Tensor × List (Tensor × Tensor))
  | p :: ps, g :: gs, (m, v) :: st => do
    let (p', m', v') ← adamParamWd lr b1 b2 eps wd t p g m v
    let (ps', st') ← adamStepWd lr b1 b2 eps wd t ps gs st
    pure (p' :: ps', (m', v') :: st')
  | _, _, _ => pure ([], [])

/-- 初始化 Adam 狀態（動量皆為零）。 -/
def initAdam (params : List Tensor) : List (Tensor × Tensor) :=
  params.map fun p =>
    ((Tensor.zeros p.shape : Tensor), (Tensor.zeros p.shape : Tensor))

end IRNN
