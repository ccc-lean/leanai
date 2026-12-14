// 整數邏輯方塊狀態（移植自 mintdotgg/mint-playground rubix-cube src/cube/state.ts）
// 位置＝兩倍格座標、朝向＝帶號單位基底向量——純整數運算，永不飄移。
// Three.js 場景永遠「從狀態寫入」，不是反向。
import { coordsOf, extentOf, FACE_NORMAL_LIST, FACE_COLORS, axisOfNormal } from "./constants.js";

/** 四分之一轉：1 = 繞軸 +90°、-1 = -90°、2 = 180°。 */

export function rotateVecInPlace(v, axis, turns) {
  const steps = turns === 2 ? 2 : 1;
  const forward = turns !== -1;
  for (let i = 0; i < steps; i++) {
    const x = v[0], y = v[1], z = v[2];
    if (axis === 0) {        // X：(x,y,z) -> (x,-z,y)
      v[1] = forward ? -z : z;
      v[2] = forward ? y : -y;
    } else if (axis === 1) { // Y：(x,y,z) -> (z,y,-x)
      v[0] = forward ? z : -z;
      v[2] = forward ? -x : x;
    } else {                 // Z：(x,y,z) -> (-y,x,z)
      v[0] = forward ? -y : y;
      v[1] = forward ? x : -x;
    }
  }
}

function dot(a, b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
function eq(a, b) { return a[0] === b[0] && a[1] === b[1] && a[2] === b[2]; }

function identityOrient() {
  return [[1, 0, 0], [0, 1, 0], [0, 0, 1]];
}

/** 指定「本地方向」上的貼紙顏色；不在外側則 null。 */
export function stickerColorOnLocalDir(home, dir, extent) {
  for (const [face, normal] of FACE_NORMAL_LIST) {
    if (!eq(normal, dir)) continue;
    const axis = axisOfNormal(normal);
    const sign = normal[axis];
    return home[axis] === sign * extent ? FACE_COLORS[face] : null;
  }
  return null;
}

/** 以「可見貼紙」判定是否歸位（中心可自轉、4x4+ 同色中心可互換）。 */
export function pieceSolvedFast(c, extent) {
  const { pos, home, orient } = c;
  for (let a = 0; a < 3; a++) {
    if (pos[a] !== extent && pos[a] !== -extent) continue;
    if (home[a] !== pos[a]) return false;
    if (orient[a][a] !== 1) return false;
  }
  return true;
}

export class CubeState {
  constructor(n) {
    this.n = n;
    this.extent = extentOf(n);
    this.cubies = [];
    this.build();
  }

  build() {
    this.cubies = [];
    const coords = coordsOf(this.n);
    const extent = this.extent;
    for (const x of coords) for (const y of coords) for (const z of coords) {
      // 跳過看不見的核心塊
      if (Math.abs(x) !== extent && Math.abs(y) !== extent && Math.abs(z) !== extent) continue;
      this.cubies.push({ home: [x, y, z], pos: [x, y, z], orient: identityOrient() });
    }
  }

  /** 復原：就地重置（cubie 身分必須存活——場景物件以參考為鍵）。 */
  reset() {
    for (const c of this.cubies) {
      c.pos[0] = c.home[0]; c.pos[1] = c.home[1]; c.pos[2] = c.home[2];
      c.orient[0][0] = 1; c.orient[0][1] = 0; c.orient[0][2] = 0;
      c.orient[1][0] = 0; c.orient[1][1] = 1; c.orient[1][2] = 0;
      c.orient[2][0] = 0; c.orient[2][1] = 0; c.orient[2][2] = 1;
    }
  }

  applyMove(move) {
    const { axis, layer, turns } = move;
    for (const c of this.cubies) {
      if (c.pos[axis] !== layer) continue;
      rotateVecInPlace(c.pos, axis, turns);
      rotateVecInPlace(c.orient[0], axis, turns);
      rotateVecInPlace(c.orient[1], axis, turns);
      rotateVecInPlace(c.orient[2], axis, turns);
    }
  }

  applyMoves(moves) {
    for (const m of moves) this.applyMove(m);
  }

  isSolved() {
    return this.cubies.every((c) => pieceSolvedFast(c, this.extent));
  }

  /** 同步用序列化：[home(3), pos(3), orient(9)] 攤平。 */
  serialize() {
    return this.cubies.map((c) => [
      ...c.home, ...c.pos,
      ...c.orient[0], ...c.orient[1], ...c.orient[2],
    ]);
  }

  loadSerialized(rows) {
    for (let i = 0; i < this.cubies.length; i++) {
      const c = this.cubies[i];
      const r = rows[i];
      if (r[0] !== c.home[0] || r[1] !== c.home[1] || r[2] !== c.home[2]) {
        throw new Error("sync 序列與本地方塊不一致（尺寸不同？）");
      }
      c.pos = [r[3], r[4], r[5]];
      c.orient = [[r[6], r[7], r[8]], [r[9], r[10], r[11]], [r[12], r[13], r[14]]];
    }
  }
}

export function invertMove(m) {
  return { axis: m.axis, layer: m.layer, turns: m.turns === 2 ? 2 : (m.turns === 1 ? -1 : 1) };
}

/* ---- 打亂（移植自 scramble.ts；3x3 以下只用外層） ---- */

const TURNS = [1, -1, 2];

function scrambleLayers(n) {
  const coords = coordsOf(n);
  const extent = extentOf(n);
  if (n === 2) return [extent];
  if (n === 3) return coords.filter((c) => Math.abs(c) === extent);
  return coords;
}

export function randomScramble(n, length) {
  const layers = scrambleLayers(n);
  const base = { 2: 11, 3: 20, 4: 40, 5: 60 }[n] ?? 20 * n;
  const count = length ?? base + Math.floor(Math.random() * 6);
  const moves = [];
  let guard = 0;
  while (moves.length < count && guard < count * 100) {
    guard++;
    const axis = Math.floor(Math.random() * 3);
    const layer = layers[Math.floor(Math.random() * layers.length)];
    const turns = TURNS[Math.floor(Math.random() * TURNS.length)];
    const last = moves[moves.length - 1];
    const secondLast = moves[moves.length - 2];
    if (last && last.axis === axis && last.layer === layer) continue;
    if (last && secondLast && last.axis === axis && secondLast.axis === axis) continue;
    moves.push({ axis, layer, turns });
  }
  return moves;
}
