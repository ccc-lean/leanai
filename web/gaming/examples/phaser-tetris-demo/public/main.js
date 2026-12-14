import * as Phaser from 'phaser';
import { TetrisScene } from './scenes/tetris.js';

window.onerror = (msg) => {
  const st = document.getElementById('stat');
  if (st) st.textContent = '⚠ JS 錯誤：' + msg;
};

// 後端只有 WebSocket 大廳：加入房間、game over 時上報分數、收共享排行榜。
const ws = new WebSocket('ws://' + location.host + '/ws');
let seq = 0;
const net = {
  id: null,
  name: 'P' + Math.floor(Math.random() * 100),
  send(o) { o.seq = seq++; if (ws.readyState === 1) ws.send(JSON.stringify(o)); },
};

const ui = {
  setStat(t) { document.getElementById('stat').textContent = t; },
  setScores(top) {
    const ol = document.getElementById('scores');
    ol.innerHTML = top.length
      ? top.map(p => `<li>${p.name}：${p.score}</li>`).join('')
      : '<li>—</li>';
  },
};

ws.onopen = () => net.send({ t: 'join', room: 'main', name: net.name });

ws.onmessage = (e) => {
  let m; try { m = JSON.parse(e.data); } catch { return; }
  if (m.t === 'welcome') {
    net.id = m.player;
    ui.setStat(`你是玩家 #${m.player}`);
  } else if (m.t === 'scores') {
    ui.setScores(m.top);
  } else if (m.t === 'error') {
    ui.setStat('⚠ ' + m.message);
  }
};

ws.onclose = () => setTimeout(() => location.reload(), 1000);

new Phaser.Game({
  type: Phaser.AUTO,
  parent: 'game',
  width: 10 * 24,
  height: 20 * 24,
  backgroundColor: '#10151f',
  scene: TetrisScene(net, ui),
});
