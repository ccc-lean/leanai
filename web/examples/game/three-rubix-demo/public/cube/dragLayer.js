// 拖曳轉層（移植自 dragLayer.ts）：在方塊上按住拖動＝轉那一層；
// 拖曳方向決定轉哪個軸（把兩條面內切線投影到螢幕比對）。空白處拖曳＝轉相機。
import * as THREE from "three";

const LOCK_THRESHOLD_PX = 8;
const PIXELS_PER_QUARTER = 110;
const QUARTER = Math.PI / 2;

function snapToAxis(v) {
  const abs = [Math.abs(v.x), Math.abs(v.y), Math.abs(v.z)];
  const axis = abs.indexOf(Math.max(...abs));
  const out = [0, 0, 0];
  out[axis] = v.getComponent(axis) >= 0 ? 1 : -1;
  return out;
}

function axisIndexOf(v) {
  if (v[0] !== 0) return 0;
  if (v[1] !== 0) return 1;
  if (v[2] !== 0) return 2;
  return -1;
}

function cross(a, b) {
  return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
}

function capturePointer(element, pointerId, capture) {
  try {
    if (capture) element.setPointerCapture(pointerId);
    else element.releasePointerCapture(pointerId);
  } catch { /* best-effort */ }
}

export class LayerDragger {
  constructor(domElement, camera, view, engine, orbit) {
    this.domElement = domElement;
    this.camera = camera;
    this.view = view;
    this.engine = engine;
    this.orbit = orbit;
    this.enabled = true;
    this.raycaster = new THREE.Raycaster();
    this.ndc = new THREE.Vector2();
    this.grab = null;
    this.lock = null;

    domElement.addEventListener("pointerdown", this.onPointerDown, { capture: true });
    domElement.addEventListener("pointermove", this.onPointerMove);
    domElement.addEventListener("pointerup", this.onPointerUp);
    domElement.addEventListener("pointercancel", this.onPointerUp);
  }

  setNdc(event) {
    const rect = this.domElement.getBoundingClientRect();
    this.ndc.x = ((event.clientX - rect.left) / rect.width) * 2 - 1;
    this.ndc.y = -((event.clientY - rect.top) / rect.height) * 2 + 1;
  }

  onPointerDown = (event) => {
    if (!this.enabled || this.engine.isBusy) return;
    if (event.button !== 0 && event.pointerType === "mouse") return;
    this.setNdc(event);
    this.raycaster.setFromCamera(this.ndc, this.camera);
    const hits = this.raycaster.intersectObjects(this.view.pickTargets(), true);
    if (hits.length === 0) return;   // 空白處：交給相機軌道
    const hit = hits[0];
    const cubie = this.view.cubieFromObject(hit.object);
    if (!cubie || !hit.face) return;
    const normal = hit.face.normal.clone().transformDirection(hit.object.matrixWorld);
    this.grab = {
      pointerId: event.pointerId,
      startX: event.clientX, startY: event.clientY,
      cubie,
      normal: snapToAxis(normal),
      point: hit.point.clone(),
    };
    this.lock = null;
    this.orbit.enabled = false;
    capturePointer(this.domElement, event.pointerId, true);
  };

  onPointerMove = (event) => {
    const grab = this.grab;
    if (!grab || event.pointerId !== grab.pointerId) return;
    const dx = event.clientX - grab.startX;
    const dy = event.clientY - grab.startY;
    if (!this.lock) {
      if (Math.hypot(dx, dy) < LOCK_THRESHOLD_PX) return;
      this.lock = this.resolveLock(grab, dx, dy);
      if (!this.lock) return;
      this.engine.beginManual(this.lock.axis, grab.cubie.pos[this.lock.axis]);
    }
    const along = dx * this.lock.screenTangent.x + dy * this.lock.screenTangent.y;
    const angle = (along / PIXELS_PER_QUARTER) * QUARTER * this.lock.sign;
    this.engine.setManualAngle(angle);
  };

  onPointerUp = (event) => {
    const grab = this.grab;
    if (!grab || event.pointerId !== grab.pointerId) return;
    if (this.lock) this.engine.endManual();
    this.grab = null;
    this.lock = null;
    this.orbit.enabled = true;
    capturePointer(this.domElement, event.pointerId, false);
  };

  /** 選出與拖曳最匹配的面內切線 → 旋轉軸 ⊥ (法線, 切線)。 */
  resolveLock(grab, dx, dy) {
    const dragLength = Math.hypot(dx, dy);
    if (dragLength === 0) return null;
    const dragX = dx / dragLength, dragY = dy / dragLength;
    const normalAxis = axisIndexOf(grab.normal);
    let best = null;
    for (let axis = 0; axis < 3; axis++) {
      if (axis === normalAxis) continue;
      for (const sign of [1, -1]) {
        const tangent = [0, 0, 0];
        tangent[axis] = sign;
        const screen = this.screenDirection(grab.point, tangent);
        if (!screen) continue;
        const score = screen.x * dragX + screen.y * dragY;
        if (!best || score > best.score) best = { score, tangent, screen };
      }
    }
    if (!best) return null;
    const axisVector = cross(grab.normal, best.tangent);
    const axis = axisIndexOf(axisVector);
    if (axis < 0) return null;
    return { axis, sign: Math.sign(axisVector[axis]), screenTangent: best.screen };
  }

  /** 世界方向投影到螢幕的單位向量（y 向下）。 */
  screenDirection(origin, direction) {
    const rect = this.domElement.getBoundingClientRect();
    const a = origin.clone().project(this.camera);
    const b = origin.clone()
      .add(new THREE.Vector3(direction[0], direction[1], direction[2]).multiplyScalar(0.4))
      .project(this.camera);
    const px = (b.x - a.x) * (rect.width / 2);
    const py = -(b.y - a.y) * (rect.height / 2);
    const length = Math.hypot(px, py);
    if (length < 1e-6) return null;
    return new THREE.Vector2(px / length, py / length);
  }
}
