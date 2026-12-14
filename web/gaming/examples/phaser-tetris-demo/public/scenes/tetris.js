import * as Phaser from 'phaser';

// 俄羅斯方塊：遊戲邏輯 100% 在前端（本場景）。後端只收 game over 的分數、
// 廣播共享排行榜。
const COLS = 10, ROWS = 20, CELL = 24;
const COLORS = {
  I: 0x4fd8e8, O: 0xf0d840, T: 0xc060f0, S: 0x60e060,
  Z: 0xf06060, J: 0x6090f0, L: 0xf0a040,
};
const SHAPES = {
  I: [[1, 1, 1, 1]],
  O: [[1, 1], [1, 1]],
  T: [[1, 1, 1], [0, 1, 0]],
  S: [[0, 1, 1], [1, 1, 0]],
  Z: [[1, 1, 0], [0, 1, 1]],
  J: [[1, 0, 0], [1, 1, 1]],
  L: [[0, 0, 1], [1, 1, 1]],
};
const CLEAR_SCORE = [0, 100, 300, 500, 800];

function rotate(m) {   // 順時針 90°
  const rows = m.length, cols = m[0].length;
  const out = [];
  for (let c = 0; c < cols; c++) {
    out.push([]);
    for (let r = rows - 1; r >= 0; r--) out[c].push(m[r][c]);
  }
  return out;
}

export function TetrisScene(net, ui) {
  return class TetrisScene extends Phaser.Scene {
    constructor() { super('tetris'); }

    create() {
      this.grid = Array.from({ length: ROWS }, () => Array(COLS).fill(null));
      this.queue = [];
      this.hold = null;    // 未用（簡化）
      this.score = 0; this.lines = 0; this.level = 1;
      this.over = false; this.paused = false;
      this.dropAcc = 0;
      this.board = this.add.graphics();
      this.uiG = this.add.graphics();
      this.blockViews = [];
      this.spawn();
      this.draw();
      this.keys = this.input.keyboard.addKeys({
        left: 'LEFT', right: 'RIGHT', down: 'DOWN', up: 'UP', space: 'SPACE',
        p: 'P', r: 'R',
      });
      this.lastKey = {};
    }

    gridColor(x, y, color) {   // world → pixel 由 draw 統一處理
      return color;
    }

    spawn() {
      while (this.queue.length < 3) {
        const bag = Object.keys(SHAPES).sort(() => Math.random() - 0.5);
        this.queue.push(...bag);
      }
      const type = this.queue.shift();
      const shape = SHAPES[type].map(r => [...r]);
      this.piece = { type, shape, x: Math.floor((COLS - shape[0].length) / 2), y: 0 };
      if (this.collides(this.piece.shape, this.piece.x, this.piece.y)) {
        this.gameOver();
      }
    }

    collides(shape, px, py) {
      for (let r = 0; r < shape.length; r++)
        for (let c = 0; c < shape[r].length; c++) {
          if (!shape[r][c]) continue;
          const x = px + c, y = py + r;
          if (x < 0 || x >= COLS || y >= ROWS) return true;
          if (y >= 0 && this.grid[y][x]) return true;
        }
      return false;
    }

    move(dx, dy) {
      if (this.over || this.paused) return false;
      if (!this.collides(this.piece.shape, this.piece.x + dx, this.piece.y + dy)) {
        this.piece.x += dx; this.piece.y += dy;
        this.draw();
        return true;
      }
      return false;
    }

    rotatePiece() {
      if (this.over || this.paused) return;
      const rotated = rotate(this.piece.shape);
      for (const k of [0, -1, 1, -2, 2]) {   // 簡易 wall kick
        if (!this.collides(rotated, this.piece.x + k, this.piece.y)) {
          this.piece.shape = rotated;
          this.piece.x += k;
          this.draw();
          return;
        }
      }
    }

    hardDrop() {
      if (this.over || this.paused) return;
      let dist = 0;
      while (this.move(0, 1)) dist++;
      this.score += dist * 2;
      this.lock();
    }

    lock() {
      const { shape, x, y, type } = this.piece;
      for (let r = 0; r < shape.length; r++)
        for (let c = 0; c < shape[r].length; c++)
          if (shape[r][c] && y + r >= 0) this.grid[y + r][x + c] = type;
      this.clearLines();
      this.spawn();
      this.draw();
    }

    clearLines() {
      let cleared = 0;
      for (let y = ROWS - 1; y >= 0; y--) {
        if (this.grid[y].every(c => c)) {
          this.grid.splice(y, 1);
          this.grid.unshift(Array(COLS).fill(null));
          cleared++;
          y++;
        }
      }
      if (cleared) {
        this.score += CLEAR_SCORE[cleared] * this.level;
        this.lines += cleared;
        this.level = 1 + Math.floor(this.lines / 10);
      }
    }

    gameOver() {
      this.over = true;
      // 分數進伺服器記分板（同名取最高、廣播前 10）
      net.send({ t: 'score', name: net.name, score: this.score });
      ui.setStat(`遊戲結束！分數 ${this.score} —— 按 R 重開`);
    }

    draw() {
      const g = this.board;
      g.clear();
      // 背景格線
      g.lineStyle(1, 0x1e2a3a, 1);
      for (let x = 0; x <= COLS; x++) g.lineBetween(x * CELL, 0, x * CELL, ROWS * CELL);
      for (let y = 0; y <= ROWS; y++) g.lineBetween(0, y * CELL, COLS * CELL, y * CELL);
      // 已落塊
      for (let y = 0; y < ROWS; y++)
        for (let x = 0; x < COLS; x++) {
          const t = this.grid[y][x];
          if (t) { g.fillStyle(COLORS[t], 1); g.fillRect(x * CELL + 1, y * CELL + 1, CELL - 2, CELL - 2); }
        }
      // 當前方塊
      if (!this.over && this.piece) {
        const { shape, x, y, type } = this.piece;
        g.fillStyle(COLORS[type], 1);
        for (let r = 0; r < shape.length; r++)
          for (let c = 0; c < shape[r].length; c++)
            if (shape[r][c] && y + r >= 0)
              g.fillRect((x + c) * CELL + 1, (y + r) * CELL + 1, CELL - 2, CELL - 2);
      }
      // HUD
      this.uiG.clear();
      this.uiG.setDepth(1);
      if (this.scoreText) this.scoreText.destroy();
      if (this.levelText) this.levelText.destroy();
      this.scoreText = this.add.text(6, 4, `分數 ${this.score}`, { fontSize: '13px', color: '#e8e8e8' });
      this.levelText = this.add.text(6, 22, `等級 ${this.level} · ${this.lines} 行`, { fontSize: '11px', color: '#9fe8b0' });
    }

    update(_time, dt) {
      if (this.over) {
        if (this.keys.r.isDown && !this.lastKey.r) this.scene.restart();
        this.lastKey = { r: this.keys.r.isDown };
        return;
      }
      if (this.keys.p.isDown && !this.lastKey.p) {
        this.paused = !this.paused;
        ui.setStat(this.paused ? '暫停中（P 繼續）' : `等級 ${this.level}`);
      }
      this.lastKey = { r: this.keys.r.isDown, p: this.keys.p.isDown };
      if (this.paused) return;

      if (Phaser.Input.Keyboard.JustDown(this.keys.left)) this.move(-1, 0);
      if (Phaser.Input.Keyboard.JustDown(this.keys.right)) this.move(1, 0);
      if (Phaser.Input.Keyboard.JustDown(this.keys.up)) this.rotatePiece();
      if (Phaser.Input.Keyboard.JustDown(this.keys.space)) this.hardDrop();

      // 重力：等級越高越快；按住 ↓ 6 倍速
      const interval = Math.max(80, 620 - (this.level - 1) * 55);
      const speed = this.keys.down.isDown ? interval / 6 : interval;
      this.dropAcc += dt;
      if (this.dropAcc >= speed) {
        this.dropAcc = 0;
        if (!this.move(0, 1)) this.lock();
      }
    }
  };
}
