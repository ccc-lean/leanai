// 場景鏡像（移植自 geometry.ts）：變換永遠從整數狀態寫入，動畫結束即重量化。
import * as THREE from "three";
import { FACE_COLORS, FACE_NORMAL_LIST, STICKER_OFFSET_RATIO, STICKER_RADIUS, STICKER_SCALE,
  WORLD_EXTENT, cubieSizeOf, spacingOf } from "./constants.js";
import { stickerColorOnLocalDir } from "./state.js";

/** XY 平面上的圓角方形貼紙，面向 +Z。 */
function stickerGeometry(size) {
  const half = size / 2;
  const radius = size * STICKER_RADIUS;
  const shape = new THREE.Shape();
  shape.moveTo(-half + radius, -half);
  shape.lineTo(half - radius, -half);
  shape.quadraticCurveTo(half, -half, half, -half + radius);
  shape.lineTo(half, half - radius);
  shape.quadraticCurveTo(half, half, half - radius, half);
  shape.lineTo(-half + radius, half);
  shape.quadraticCurveTo(-half, half, -half, half - radius);
  shape.lineTo(-half, -half + radius);
  shape.quadraticCurveTo(-half, -half, -half + radius, -half);
  return new THREE.ShapeGeometry(shape, 8);
}

export class CubeView {
  constructor(state) {
    this.state = state;
    this.group = new THREE.Group();
    this.objects = new Map();
    const n = state.n;
    this.cubieSize = cubieSizeOf(n);
    this.halfSpacing = spacingOf(n) / 2;
    this.stickerGeo = stickerGeometry(this.cubieSize * STICKER_SCALE);
    this.stickerMaterials = new Map();
    for (const color of Object.values(FACE_COLORS)) {
      if (!this.stickerMaterials.has(color))
        this.stickerMaterials.set(color, new THREE.MeshLambertMaterial({ color, side: THREE.FrontSide }));
    }
    // 外殼模板：單位立方體（黑底），縮放至 cubie 尺寸
    this.shellGeo = new THREE.BoxGeometry(1, 1, 1);
    this.shellMat = new THREE.MeshLambertMaterial({ color: 0x0b0b0d });

    for (const cubie of state.cubies) {
      const holder = new THREE.Group();
      holder.userData.cubie = cubie;
      const shell = new THREE.Mesh(this.shellGeo, this.shellMat);
      shell.scale.setScalar(this.cubieSize);
      holder.add(shell);
      for (const [, normal] of FACE_NORMAL_LIST) {
        const color = stickerColorOnLocalDir(cubie.home, normal, state.extent);
        if (color === null) continue;
        holder.add(this.createSticker(normal, color));
      }
      this.objects.set(cubie, holder);
      this.group.add(holder);
    }
    this.syncFromState();
  }

  createSticker(normal, color) {
    const material = this.stickerMaterials.get(color);
    const mesh = new THREE.Mesh(this.stickerGeo, material);
    const dir = new THREE.Vector3(normal[0], normal[1], normal[2]);
    const offset = this.cubieSize / 2 + this.cubieSize * STICKER_OFFSET_RATIO;
    mesh.position.copy(dir).multiplyScalar(offset);
    mesh.quaternion.setFromUnitVectors(new THREE.Vector3(0, 0, 1), dir);
    return mesh;
  }

  objectFor(cubie) {
    const o = this.objects.get(cubie);
    if (!o) throw new Error("No scene object for cubie");
    return o;
  }

  layerObjects(axis, layer) {
    return this.state.cubies.filter((c) => c.pos[axis] === layer).map((c) => this.objectFor(c));
  }

  /** 從整數狀態寫入每個 cubie 的變換（消除動畫浮點誤差）。 */
  syncFromState() {
    const m = new THREE.Matrix4();
    const q = new THREE.Quaternion();
    for (const cubie of this.state.cubies) {
      const object = this.objectFor(cubie);
      object.position.set(
        cubie.pos[0] * this.halfSpacing,
        cubie.pos[1] * this.halfSpacing,
        cubie.pos[2] * this.halfSpacing);
      const o = cubie.orient;
      m.set(
        o[0][0], o[1][0], o[2][0], 0,
        o[0][1], o[1][1], o[2][1], 0,
        o[0][2], o[1][2], o[2][2], 0,
        0, 0, 0, 1);
      object.quaternion.copy(q.setFromRotationMatrix(m));
    }
  }

  pickTargets() {
    return [...this.objects.values()];
  }

  cubieFromObject(object) {
    let node = object;
    while (node) {
      if (node.userData.cubie) return node.userData.cubie;
      node = node.parent;
    }
    return null;
  }
}

export function cubeRadius() {
  return WORLD_EXTENT / 2;
}
