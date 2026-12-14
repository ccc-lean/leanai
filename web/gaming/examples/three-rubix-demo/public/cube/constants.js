// 方塊常數（移植自 mintdotgg/mint-playground rubix-cube src/cube/constants.ts）
// 授權：參考實作為公開 playground；本移植保留其整數狀態設計與互動手感。

export const CUBE_SIZES = [2, 3, 4, 5];
export const DEFAULT_SIZE = 3;

export function isCubeSize(value) {
  return CUBE_SIZES.includes(value);
}

/** 格座標用「兩倍整數」：偶數尺寸的層落在半整數，加倍後全部為整數。 */
export function extentOf(n) {
  return n - 1;
}

/** 尺寸 n 的兩倍格座標（低到高）。 */
export function coordsOf(n) {
  const extent = extentOf(n);
  const out = [];
  for (let c = -extent; c <= extent; c += 2) out.push(c);
  return out;
}

/** 所有尺寸佔同一世界範圍，相機取景不隨尺寸變。 */
export const WORLD_EXTENT = 3.18;

const FILL = 1 / 1.06;

export function spacingOf(n) {
  return WORLD_EXTENT / n;
}

export function cubieSizeOf(n) {
  return spacingOf(n) * FILL;
}

export const STICKER_SCALE = 0.82;
export const STICKER_RADIUS = 0.14;
export const STICKER_OFFSET_RATIO = 0.006;

export const X = 0, Y = 1, Z = 2;

export const FACE_NORMALS = {
  U: [0, 1, 0], D: [0, -1, 0],
  F: [0, 0, 1], B: [0, 0, -1],
  R: [1, 0, 0], L: [-1, 0, 0],
};

/** 標準西式（BOY）配色。 */
export const FACE_COLORS = {
  U: 0xffffff, D: 0xffd500,
  F: 0x009b48, B: 0x0045ad,
  R: 0xb90000, L: 0xff5900,
};

export const FACE_IDS = ["U", "D", "F", "B", "R", "L"];
export const FACE_NORMAL_LIST = FACE_IDS.map((id) => [id, FACE_NORMALS[id]]);

export function axisOfNormal(v) {
  return v[0] !== 0 ? 0 : v[1] !== 0 ? 1 : 2;
}
