// 圖層旋轉引擎（移植自 moves.ts 的 MoveEngine）。
// 拖曳、打亂、遠端轉動全部經過這裡；同一時間只有一個轉動在飛行。
import * as THREE from "three";

const QUARTER = Math.PI / 2;
const AXIS_NAME = ["x", "y", "z"];

function easeOutCubic(t) {
  return 1 - Math.pow(1 - t, 3);
}

export class MoveEngine {
  constructor(state, view) {
    this.state = state;
    this.view = view;
    this.pivot = new THREE.Group();
    this.view.group.add(this.pivot);
    this.active = null;
    this.manual = null;
    this.manualAngle = 0;
    /** 完成並寫入邏輯狀態後觸發：(move, tag)。tag 標記本地/遠端來源。 */
    this.onMoveApplied = null;
    this.onIdle = null;
  }

  get isBusy() { return this.active !== null || this.manual !== null; }

  /** 播放單一轉動（busy 時回 false）。tag 隨完成事件回傳。 */
  play(move, durationMs, tag = "local") {
    if (this.isBusy) return false;
    this.attach(move.axis, move.layer);
    this.active = {
      move, tag,
      from: 0, to: move.turns * QUARTER,
      elapsed: 0, duration: Math.max(1, durationMs),
      commit: true,
    };
    return true;
  }

  /* ---- 拖曳 ---- */

  beginManual(axis, layer) {
    if (this.isBusy) return false;
    this.attach(axis, layer);
    this.manual = { axis, layer };
    this.manualAngle = 0;
    return true;
  }

  setManualAngle(radians) {
    if (!this.manual) return;
    this.manualAngle = radians;
    this.pivot.rotation[AXIS_NAME[this.manual.axis]] = radians;
  }

  /** 放開拖曳：吸附最近 90°；沒過半就彈回。 */
  endManual(snapMs = 170) {
    if (!this.manual) return;
    const { axis, layer } = this.manual;
    const angle = this.manualAngle;
    this.manual = null;
    let steps = Math.round(angle / QUARTER);
    if (steps > 2) steps = 2;
    if (steps < -2) steps = -2;
    if (steps === 0) {
      this.active = { move: { axis, layer, turns: 1 }, tag: "local",
        from: angle, to: 0, elapsed: 0, duration: snapMs, commit: false };
      return;
    }
    const turns = (steps === 2 || steps === -2) ? 2 : steps;
    this.active = { move: { axis, layer, turns }, tag: "local",
      from: angle, to: steps * QUARTER, elapsed: 0, duration: snapMs, commit: true };
  }

  update(deltaMs) {
    const turn = this.active;
    if (!turn) return;
    turn.elapsed += deltaMs;
    const t = Math.min(1, turn.elapsed / turn.duration);
    const angle = turn.from + (turn.to - turn.from) * easeOutCubic(t);
    this.pivot.rotation[AXIS_NAME[turn.move.axis]] = angle;
    if (t < 1) return;
    this.active = null;
    if (turn.commit) this.state.applyMove(turn.move);
    this.detach();
    if (turn.commit) this.onMoveApplied?.(turn.move, turn.tag);
    if (!this.isBusy) this.onIdle?.();
  }

  /** 放棄在飛轉動，還原到邏輯狀態（同步/重置前呼叫）。 */
  cancel() {
    this.active = null;
    this.manual = null;
    this.manualAngle = 0;
    this.detach();
  }

  /* ---- pivot ---- */

  attach(axis, layer) {
    this.pivot.rotation.set(0, 0, 0);
    this.pivot.updateMatrix();
    for (const object of this.view.layerObjects(axis, layer)) this.pivot.add(object);
  }

  detach() {
    for (let i = this.pivot.children.length - 1; i >= 0; i--)
      this.view.group.add(this.pivot.children[i]);
    this.pivot.rotation.set(0, 0, 0);
    this.view.syncFromState();
  }
}
