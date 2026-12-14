import * as Phaser from 'phaser';

// 遊戲場景：自己是綠色方塊（本機模擬），遠端玩家是粉色方塊（收到的位置做插值）。
// 這就是「主要邏輯在前端」：移動、渲染、輸入全在這支；後端只轉發 relay。
export function GameScene(net) {
  return class GameScene extends Phaser.Scene {
    constructor() { super('game'); }

    create() {
      this.cursors = this.input.keyboard.createCursorKeys();
      this.wasd = this.input.keyboard.addKeys('W,A,S,D');
      this.me = this.add.rectangle(320, 210, 28, 28, 0x9fe8b0);
      this.meLabel = this.add.text(this.me.x - 10, this.me.y + 18, 'me',
        { fontSize: '11px', color: '#9fe8b0' });
      this.others = new Map();   // pid -> { rect, label, tx, ty }
      this.sendTimer = 0;
    }

    update(_time, dt) {
      // 1) 自己的移動（本機即時模擬，不經伺服器）
      const sp = 2.4;
      if (this.cursors.left.isDown || this.wasd.A.isDown) this.me.x -= sp;
      if (this.cursors.right.isDown || this.wasd.D.isDown) this.me.x += sp;
      if (this.cursors.up.isDown || this.wasd.W.isDown) this.me.y -= sp;
      if (this.cursors.down.isDown || this.wasd.S.isDown) this.me.y += sp;
      this.me.x = Phaser.Math.Clamp(this.me.x, 14, 626);
      this.me.y = Phaser.Math.Clamp(this.me.y, 14, 406);
      this.meLabel.setPosition(this.me.x - 10, this.me.y + 18);

      // 2) 以 ~10Hz 廣播自己的位置（模式 B：全員廣播，後端只轉發）
      this.sendTimer -= dt;
      if (this.sendTimer <= 0 && net.id !== null) {
        net.send({ t: 'relay', payload: { x: Math.round(this.me.x), y: Math.round(this.me.y) } });
        this.sendTimer = 100;
      }

      // 3) 遠端玩家：新出现的建 sprite、離開的移除、其餘插值跟隨
      for (const [pid, p] of net.remote) {
        if (pid === net.id) continue;
        if (!this.others.has(pid)) {
          const rect = this.add.rectangle(p.x ?? 320, p.y ?? 210, 28, 28, 0xe8a0b0);
          const label = this.add.text(rect.x - 10, rect.y + 18, '#' + pid,
            { fontSize: '11px', color: '#e8a0b0' });
          this.others.set(pid, { rect, label, tx: p.x ?? 320, ty: p.y ?? 210 });
        }
        const o = this.others.get(pid);
        o.tx = p.x; o.ty = p.y;
      }
      for (const pid of [...this.others.keys()]) {
        if (net.left.has(pid)) {
          const o = this.others.get(pid);
          o.rect.destroy(); o.label.destroy();
          this.others.delete(pid);
        }
      }
      for (const o of this.others.values()) {
        o.rect.x += (o.tx - o.rect.x) * 0.18;   // client-side 插值
        o.rect.y += (o.ty - o.rect.y) * 0.18;
        o.label.setPosition(o.rect.x - 10, o.rect.y + 18);
      }
    }
  };
}
