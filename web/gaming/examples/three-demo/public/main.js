import * as THREE from 'three';
import { createWorld } from './world.js';

// 後端只有 WebSocket 轉發：整個 3D 世界都在這支 + world.js。
window.onerror = (msg) => {
  const st = document.getElementById('stat');
  if (st) st.textContent = '⚠ JS 錯誤：' + msg;
};

const ws = new WebSocket('ws://' + location.host + '/ws');
let seq = 0;

const net = {
  id: null,
  remote: new Map(),   // pid -> 最後收到的 payload {x,z,ry}
  left: new Set(),
  send(o) { o.seq = seq++; if (ws.readyState === 1) ws.send(JSON.stringify(o)); },
};

ws.onopen = () => net.send({ t: 'join', room: 'main', name: 'P' + Math.floor(Math.random() * 100) });

ws.onmessage = (e) => {
  let m; try { m = JSON.parse(e.data); } catch { return; }
  if (m.t === 'welcome') {
    net.id = m.player;
    document.getElementById('stat').textContent =
      `你是玩家 #${m.player}；房內 ${m.players.length} 人`;
  } else if (m.t === 'relay') {
    net.remote.set(m.from, m.payload);
    net.left.delete(m.from);
  } else if (m.t === 'leave') {
    net.left.add(m.player);
  } else if (m.t === 'roster') {
    document.getElementById('stat').textContent =
      `房內 ${m.players.length} 人（${m.players.join(', ')}）`;
  } else if (m.t === 'error') {
    document.getElementById('stat').textContent = '⚠ ' + m.message;
  }
};

ws.onclose = () => setTimeout(() => location.reload(), 1000);

const world = createWorld(THREE, net, document.getElementById('game'));

function tick() {
  requestAnimationFrame(tick);
  world.update();
  world.renderer.render(world.scene, world.camera);
}
tick();
