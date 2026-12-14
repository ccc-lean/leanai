// 3D 世界：場景、燈光、地板網格、自己的立方體（本機模擬）、
// 遠端玩家的立方體（收到的位置做 client-side 插值）。
export function createWorld(THREE, net, parent) {
  const scene = new THREE.Scene();
  scene.background = new THREE.Color(0x10151f);
  scene.fog = new THREE.Fog(0x10151f, 18, 34);

  const camera = new THREE.PerspectiveCamera(60, 640 / 420, 0.1, 100);
  camera.position.set(0, 7, 11);
  camera.lookAt(0, 0, 0);

  const renderer = new THREE.WebGLRenderer({ antialias: true });
  renderer.setSize(640, 420);
  parent.appendChild(renderer.domElement);

  scene.add(new THREE.AmbientLight(0xffffff, 0.55));
  const dl = new THREE.DirectionalLight(0xffffff, 1.3);
  dl.position.set(4, 9, 4);
  scene.add(dl);

  const grid = new THREE.GridHelper(20, 20, 0x2a3550, 0x1e2a3a);
  scene.add(grid);

  const me = new THREE.Mesh(
    new THREE.BoxGeometry(0.6, 0.6, 0.6),
    new THREE.MeshStandardMaterial({ color: 0x9fe8b0 }));
  me.position.set(0, 0.3, 0);
  scene.add(me);

  const remoteMat = new THREE.MeshStandardMaterial({ color: 0xe8a0b0 });
  const remoteGeo = new THREE.BoxGeometry(0.6, 0.6, 0.6);
  const others = new Map();   // pid -> { mesh, tx, tz, ry }

  const keys = {};
  addEventListener('keydown', (e) => {
    keys[e.key] = true;
    if (['ArrowUp','ArrowDown','ArrowLeft','ArrowRight',' '].includes(e.key)) e.preventDefault();
  });
  addEventListener('keyup', (e) => { keys[e.key] = false; });

  let sendTimer = 0;
  let last = performance.now();

  function update() {
    const now = performance.now();
    const dt = Math.min((now - last) / 1000, 0.1);
    last = now;

    // 1) 自己的移動（本機即時模擬）
    const sp = 3.5 * dt;
    let dx = 0, dz = 0;
    if (keys['ArrowLeft'] || keys['a']) dx -= 1;
    if (keys['ArrowRight'] || keys['d']) dx += 1;
    if (keys['ArrowUp'] || keys['w']) dz -= 1;
    if (keys['ArrowDown'] || keys['s']) dz += 1;
    me.position.x = THREE.MathUtils.clamp(me.position.x + dx * sp, -9.5, 9.5);
    me.position.z = THREE.MathUtils.clamp(me.position.z + dz * sp, -9.5, 9.5);
    if (dx !== 0 || dz !== 0) me.rotation.y = Math.atan2(dx, dz);

    // 2) ~10Hz 廣播自己的位置（模式 B；後端只轉發）
    sendTimer -= dt;
    if (sendTimer <= 0 && net.id !== null) {
      net.send({ t: 'relay', payload: {
        x: +me.position.x.toFixed(2),
        z: +me.position.z.toFixed(2),
        ry: +me.rotation.y.toFixed(2),
      } });
      sendTimer = 100;
    }

    // 3) 遠端玩家：新建 / 移除 / 插值
    for (const [pid, p] of net.remote) {
      if (pid === net.id) continue;
      if (!others.has(pid)) {
        const mesh = new THREE.Mesh(remoteGeo, remoteMat);
        mesh.position.set(p.x ?? 0, 0.3, p.z ?? 0);
        scene.add(mesh);
        others.set(pid, { mesh, tx: p.x ?? 0, tz: p.z ?? 0, ry: p.ry ?? 0 });
      }
      const o = others.get(pid);
      o.tx = p.x; o.tz = p.z; o.ry = p.ry ?? o.ry;
    }
    for (const pid of [...others.keys()]) {
      if (net.left.has(pid)) {
        scene.remove(others.get(pid).mesh);
        others.delete(pid);
      }
    }
    for (const o of others.values()) {
      o.mesh.position.x += (o.tx - o.mesh.position.x) * 0.15;
      o.mesh.position.z += (o.tz - o.mesh.position.z) * 0.15;
      // 角度走最短弧
      let d = o.ry - o.mesh.rotation.y;
      while (d > Math.PI) d -= Math.PI * 2;
      while (d < -Math.PI) d += Math.PI * 2;
      o.mesh.rotation.y += d * 0.2;
    }
  }

  return { scene, camera, renderer, update };
}
