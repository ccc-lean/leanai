import * as Phaser from 'phaser';

const N = 24, CELL = 20;          // 24x24 格、每格 20px
const DIRS = [[0, -1], [1, 0], [0, 1], [-1, 0]];   // 上右下左
const TICK_MS = 120;              // 模擬步長（房主端）
const COLORS = [0x9fe8b0, 0x8ab8f0, 0xf0d88a, 0xd88af0, 0x8af0d8, 0xf0a08a, 0xb08af0, 0xa0f08a];
const HUES = ['#9fe8b0', '#8ab8f0', '#f0d88a', '#d88af0', '#8af0d8', '#f0a08a', '#b08af0', '#a0f08a'];

// 模式 A：房主跑模擬、廣播快照；其他人送輸入、渲染快照。
// 房主離開 → 伺服器廣播轉移 → 新房主從空局重新開始（demo 取捨）。
export function GameScene(net, ui) {
  return class GameScene extends Phaser.Scene {
    constructor() { super('game'); }

    create() {
      this.cursors = this.input.keyboard.createCursorKeys();
      this.wasd = this.input.keyboard.addKeys('W,A,S,D');
      this.sim = null;             // 房主模擬狀態
      this.snap = null;            // 最後快照（渲染用）
      this.snakeViews = new Map(); // pid -> {rects, label}
      this.foodView = null;
      this.tickAcc = 0;
      this.myDir = -1;
      this.localInputs = new Map(); // 房主自己的輸入（避免被自己的快照回聲覆蓋）
    }

    // ---- 房主：模擬 ----

    ensureSim() {
      if (this.sim) return;
      const snakes = new Map();
      snakes.set(net.id, this.newSnake(net.id, 0));
      this.sim = { snakes, food: this.randFood(snakes) };
    }

    newSnake(pid, seat) {
      const y = 6 + (seat % 8);
      return { cells: [[4 + seat, y], [3 + seat, y], [2 + seat, y]], dir: 1, pending: -1, alive: true, score: 0, respawn: 0 };
    }

    randFood(snakes) {
      for (let tries = 0; tries < 500; tries++) {
        const x = Math.floor(Math.random() * N), y = Math.floor(Math.random() * N);
        let ok = true;
        for (const s of snakes.values())
          for (const c of s.cells) if (c[0] === x && c[1] === y) ok = false;
        if (ok) return { x, y };
      }
      return { x: 0, y: 0 };
    }

    collectInputs() {
      // 併入：房主本機輸入 + 其他玩家的 relay 輸入
      const out = new Map();
      for (const [pid, payload] of net.remote)
        if (payload && payload.input) out.set(pid, payload.input);
      for (const [pid, input] of this.localInputs) out.set(pid, input);
      this.localInputs.clear();
      return out;
    }

    hostTick() {
      const sim = this.sim;
      // 0) 離場玩家移除
      for (const pid of net.left) sim.snakes.delete(pid);
      // 1) 輸入（不可 180 度回頭）；新玩家建立蛇
      for (const [pid, input] of this.collectInputs()) {
        if (!sim.snakes.has(pid)) sim.snakes.set(pid, this.newSnake(pid, sim.snakes.size));
        const s = sim.snakes.get(pid);
        if (s.alive && input.d >= 0 && input.d <= 3 && input.d !== (s.dir + 2) % 4) s.pending = input.d;
      }
      // 2) 推進
      for (const [pid, s] of sim.snakes) {
        if (!s.alive) {
          s.respawn -= TICK_MS;
          if (s.respawn <= 0) {
            const ns = this.newSnake(pid, sim.snakes.size);
            s.cells = ns.cells; s.dir = ns.dir; s.alive = true; s.score = 0;
          }
          continue;
        }
        if (s.pending >= 0) { s.dir = s.pending; s.pending = -1; }
        const d = DIRS[s.dir];
        const head = [s.cells[0][0] + d[0], s.cells[0][1] + d[1]];
        const hitWall = head[0] < 0 || head[1] < 0 || head[0] >= N || head[1] >= N;
        let hitBody = false;
        for (const other of sim.snakes.values())
          for (const c of other.cells)
            if (c[0] === head[0] && c[1] === head[1]) hitBody = true;
        if (hitWall || hitBody) {
          s.alive = false; s.respawn = 3000;
          net.send({ t: 'score', name: '#' + pid, score: s.score });
          continue;
        }
        s.cells.unshift(head);
        if (head[0] === sim.food.x && head[1] === sim.food.y) {
          s.score += 1;
          sim.food = this.randFood(sim.snakes);
          net.send({ t: 'score', name: '#' + pid, score: s.score });
        } else {
          s.cells.pop();
        }
      }
      // 3) 廣播快照
      net.send({ t: 'relay', payload: {
        snap: {
          n: N, food: sim.food,
          snakes: [...sim.snakes.entries()].map(([pid, s]) => ({ p: pid, c: s.cells, a: s.alive, sc: s.score })),
        },
      } });
    }

    // ---- 渲染（以快照為準；房主也渲染自己的廣播） ----

    renderSnapshot(snap) {
      const ids = new Set(snap.snakes.map(s => s.p));
      for (const [pid, v] of this.snakeViews) {
        if (!ids.has(pid)) {
          v.rects.forEach(r => r.destroy()); v.label.destroy();
          this.snakeViews.delete(pid);
        }
      }
      const seatOf = new Map(snap.snakes.map((s, i) => [s.p, i]));
      for (const s of snap.snakes) {
        let v = this.snakeViews.get(s.p);
        if (!v) {
          const ci = seatOf.get(s.p) % COLORS.length;
          const rects = [];
          for (let i = 0; i < 80; i++) {
            const r = this.add.rectangle(-40, -40, CELL - 2, CELL - 2, i === 0 ? 0xffffff : COLORS[ci]);
            r.setVisible(false);
            rects.push(r);
          }
          const label = this.add.text(0, 0, '#' + s.p, { fontSize: '10px', color: HUES[ci] });
          v = { rects, label, ci };
          this.snakeViews.set(s.p, v);
        }
        v.rects.forEach((r, i) => {
          const c = s.c[i];
          if (c) {
            r.setPosition(c[0] * CELL + CELL / 2, c[1] * CELL + CELL / 2);
            r.setVisible(i === 0 || s.a);
          } else r.setVisible(false);
        });
        v.label.setText('#' + s.p + (s.a ? ' ' + s.sc : ' ✖'));
        v.label.setPosition(s.c[0][0] * CELL - 4, s.c[0][1] * CELL - 18);
      }
      if (!this.foodView) this.foodView = this.add.circle(0, 0, CELL / 2 - 2, 0xe05555);
      this.foodView.setPosition(snap.food.x * CELL + CELL / 2, snap.food.y * CELL + CELL / 2);
    }

    update(_time, dt) {
      // 輸入 → 房主
      let d = -1;
      if (this.cursors.up.isDown || this.wasd.W.isDown) d = 0;
      else if (this.cursors.right.isDown || this.wasd.D.isDown) d = 1;
      else if (this.cursors.down.isDown || this.wasd.S.isDown) d = 2;
      else if (this.cursors.left.isDown || this.wasd.A.isDown) d = 3;
      if (d >= 0 && d !== this.myDir) {
        this.myDir = d;
        if (net.isHost() && this.sim) this.localInputs.set(net.id, { d });
        else if (net.host !== null) net.send({ t: 'relay', to: net.host, payload: { input: { d } } });
      }

      if (net.isHost()) {
        this.ensureSim();
        this.tickAcc += dt;
        while (this.tickAcc >= TICK_MS) {
          this.tickAcc -= TICK_MS;
          this.hostTick();
        }
      }
      for (const payload of net.remote.values())
        if (payload && payload.snap) this.snap = payload.snap;
      if (this.snap) this.renderSnapshot(this.snap);
    }
  };
}
