import * as Phaser from 'phaser';
import { GameScene } from './scenes/game.js';

// 模式 A（房主權威）：房主端的 scenes/game.js 跑整場模擬，
// 其他客戶端送輸入、收快照。聊天走 relay，記分板走伺服器 score 封套。
window.onerror = (msg) => {
  const st = document.getElementById('stat');
  if (st) st.textContent = '⚠ JS 錯誤：' + msg;
};

const ws = new WebSocket('ws://' + location.host + '/ws');
let seq = 0;

const net = {
  id: null,
  host: null,
  name: 'P' + Math.floor(Math.random() * 100),
  remote: new Map(),   // pid -> 最後收到的 payload
  left: new Set(),
  send(o) { o.seq = seq++; if (ws.readyState === 1) ws.send(JSON.stringify(o)); },
  isHost() { return net.id !== null && net.id === net.host; },
};

const ui = {
  chat(line) {
    const el = document.getElementById('chat');
    const d = document.createElement('div');
    d.innerHTML = line;
    el.appendChild(d);
    el.scrollTop = el.scrollHeight;
  },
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
    net.id = m.player; net.host = m.host; net.roster = m.players;
    document.getElementById('stat').textContent =
      `你是玩家 #${m.player}${net.isHost() ? '（房主）' : ''}；房內 ${m.players.length} 人`;
  } else if (m.t === 'roster') {
    net.host = m.host;
    net.roster = m.players;
    document.getElementById('stat').textContent =
      `房內 ${m.players.length} 人${net.isHost() ? '（你是房主）' : ''}`;
  } else if (m.t === 'relay') {
    if (m.payload && m.payload.chat) {
      // 注意：名字由客戶端自報，demo 用途；正式遊戲應由伺服器附上身份
      ui.chat(`<b>${m.payload.chat.from}</b>：${m.payload.chat.text}`);
    } else {
      // 合併而非覆蓋：快照（房主）與輸入事件可並存
      net.remote.set(m.from, Object.assign(net.remote.get(m.from) || {}, m.payload));
      net.left.delete(m.from);
    }
  } else if (m.t === 'scores') {
    ui.setScores(m.top);
  } else if (m.t === 'error') {
    ui.chat(`<i>⚠ ${m.message}</i>`);
  }
};

ws.onclose = () => setTimeout(() => location.reload(), 1000);

// 聊天輸入
const chatIn = document.getElementById('chatIn');
chatIn.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && chatIn.value.trim()) {
    net.send({ t: 'relay', payload: { chat: { from: net.name, text: chatIn.value.trim() } } });
    chatIn.value = '';
  }
  e.stopPropagation();   // 不讓聊天打字觸發遊戲方向鍵
});

new Phaser.Game({
  type: Phaser.AUTO,
  parent: 'game',
  width: 480,
  height: 480,
  backgroundColor: '#10151f',
  scene: GameScene(net, ui),
});
