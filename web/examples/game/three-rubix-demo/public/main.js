import * as THREE from 'three';
import { DEFAULT_SIZE } from './cube/constants.js';
import { CubeState, randomScramble, invertMove } from './cube/state.js';
import { CubeView } from './cube/geometry.js';
import { MoveEngine } from './cube/moves.js';
import { LayerDragger } from './cube/dragLayer.js';
import { createOrbit } from './cube/orbit.js';

window.onerror = (msg) => {
  const st = document.getElementById('stat');
  if (st) st.textContent = '⚠ JS 錯誤：' + msg;
};

// ---- 後端只有 WebSocket 轉發：轉動事件全員同步，新加入者由房主送整數狀態同步 ----
const ws = new WebSocket('ws://' + location.host + '/ws');
let seq = 0;
const net = {
  id: null, host: null,
  queue: [],            // 待播放的遠端轉動
  send(o) { o.seq = seq++; if (ws.readyState === 1) ws.send(JSON.stringify(o)); },
  isHost() { return net.id !== null && net.id === net.host; },
};

const stat = document.getElementById('stat');
function setStat(t) { stat.textContent = t; }

ws.onopen = () => net.send({ t: 'join', room: 'main', name: 'P' + Math.floor(Math.random() * 100) });
ws.onclose = () => setTimeout(() => location.reload(), 1000);

// ---- 場景 ----
const scene = new THREE.Scene();
scene.background = new THREE.Color(0x0d0f14);
const camera = new THREE.PerspectiveCamera(50, 640 / 480, 0.1, 100);
const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setSize(640, 480);
document.getElementById('game').appendChild(renderer.domElement);

scene.add(new THREE.AmbientLight(0xffffff, 0.65));
const dl = new THREE.DirectionalLight(0xffffff, 1.4);
dl.position.set(5, 9, 6);
scene.add(dl);
const dl2 = new THREE.DirectionalLight(0xffffff, 0.4);
dl2.position.set(-6, -4, -5);
scene.add(dl2);

// ---- 方塊 ----
let n = DEFAULT_SIZE;
let state = new CubeState(n);
let view = new CubeView(state);
scene.add(view.group);
const engine = new MoveEngine(state, view);
const orbit = createOrbit(camera, renderer.domElement);
const dragger = new LayerDragger(renderer.domElement, camera, view, engine, orbit);

const pending = [];        // 遠端轉動佇列
let solvedSeen = true;

function playRemote(move) {
  if (pending.length < 64) pending.push(move);
}

engine.onMoveApplied = (move, tag) => {
  if (tag === 'local') {
    // 本地拖曳的轉動 → 廣播給全房
    net.send({ t: 'relay', payload: { mv: { a: move.axis, l: move.layer, t: move.turns } } });
  }
  if (state.isSolved()) {
    if (!solvedSeen) { setStat('🎉 已解開！'); solvedSeen = true; }
  } else {
    solvedSeen = false;
  }
};



function applySync(payload) {
  engine.cancel();
  pending.length = 0;
  if (payload.n !== n) {
    // 尺寸不同：整個重建
    scene.remove(view.group);
    n = payload.n;
    state = new CubeState(n);
    view = new CubeView(state);
    scene.add(view.group);
    engine.state = state; engine.view = view;
    dragger.view = view;
  } else {
    state.loadSerialized(payload.cs);
    view.syncFromState();
  }
  view.group.add(engine.pivot);
}

// ---- ws 封套 ----
ws.onmessage = (e) => {
  let m; try { m = JSON.parse(e.data); } catch { return; }
  if (m.t === 'welcome') {
    net.id = m.player; net.host = m.host;
    setStat(`你是玩家 #${m.player}；拖方塊轉層、拖空白轉視角`);
  } else if (m.t === 'roster') {
    net.host = m.host;
    // 新成員加入且我是房主 → 送整數狀態同步
    if (net.isHost()) net.send({ t: 'relay', payload: { sync: { n, cs: state.serialize() } } });
  } else if (m.t === 'relay') {
    if (m.from === net.id) return;   // 自己的回聲：本地已套用，跳過
    const p = m.payload || {};
    if (p.mv) playRemote({ axis: p.mv.a, layer: p.mv.l, turns: p.mv.t });
    else if (p.scr) for (const mv of p.scr) playRemote(mv);
    else if (p.sync) applySync(p.sync);
  } else if (m.t === 'error') {
    setStat('⚠ ' + m.message);
  }
};

// ---- 按鈕 ----
document.getElementById('scramble').addEventListener('click', () => {
  const moves = randomScramble(n);
  for (const mv of moves) playRemote(mv);
  net.send({ t: 'relay', payload: { scr: moves } });
});
document.getElementById('reset').addEventListener('click', () => {
  engine.cancel();
  state.reset();
  view.syncFromState();
  pending.length = 0;
  net.send({ t: 'relay', payload: { sync: { n, cs: state.serialize() } } });
});
document.getElementById('size').addEventListener('change', (e) => {
  const v = parseInt(e.target.value, 10);
  if (!v || v === n) return;
  n = v;
  engine.cancel();
  scene.remove(view.group);
  state = new CubeState(n);
  view = new CubeView(state);
  scene.add(view.group);
  view.group.add(engine.pivot);
  engine.state = state; engine.view = view;
  dragger.view = view;
  pending.length = 0;
  net.send({ t: 'relay', payload: { sync: { n, cs: state.serialize() } } });
});

// ---- 迴圈 ----
let last = performance.now();
function tick(now) {
  requestAnimationFrame(tick);
  const dt = Math.min(now - last, 50);
  last = now;
  engine.update(dt);
  // 佇列抽送：引擎閒置時播放下一個遠端/打亂轉動
  if (!engine.isBusy && pending.length) engine.play(pending.shift(), 220, 'remote');
  orbit.update();
  renderer.render(scene, camera);
}
requestAnimationFrame(tick);
