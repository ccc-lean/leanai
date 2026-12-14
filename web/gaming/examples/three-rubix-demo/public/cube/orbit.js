// 極簡軌道相機（替代 three/addons 的 OrbitControls——vendored three.module.js
// 不含 addons）。拖空白處轉視角、滾輪縮放；目標永遠釘在原點。
export function createOrbit(camera, domElement) {
  const orbit = {
    enabled: true,
    azimuth: Math.atan2(1, 1),          // 初始對角視角
    polar: Math.acos(0.78 / Math.hypot(1, 0.78, 1)),
    radius: camera.position.length(),
    targetRadius: camera.position.length(),
    apply() {
      const sinP = Math.sin(this.polar);
      camera.position.set(
        this.radius * sinP * Math.cos(this.azimuth),
        this.radius * Math.cos(this.polar),
        this.radius * sinP * Math.sin(this.azimuth));
      camera.lookAt(0, 0, 0);
    },
  };
  orbit.apply();

  let dragging = false, lastX = 0, lastY = 0;
  domElement.addEventListener("pointerdown", (e) => {
    if (!orbit.enabled) return;
    dragging = true; lastX = e.clientX; lastY = e.clientY;
  });
  addEventListener("pointermove", (e) => {
    if (!dragging || !orbit.enabled) return;
    orbit.azimuth -= (e.clientX - lastX) * 0.008;
    orbit.polar = Math.min(Math.PI - 0.15, Math.max(0.15, orbit.polar - (e.clientY - lastY) * 0.008));
    lastX = e.clientX; lastY = e.clientY;
    orbit.apply();
  });
  addEventListener("pointerup", () => { dragging = false; });
  domElement.addEventListener("wheel", (e) => {
    if (!orbit.enabled) return;
    e.preventDefault();
    orbit.targetRadius = Math.min(30, Math.max(4.5, orbit.targetRadius * (e.deltaY > 0 ? 1.1 : 0.9)));
  }, { passive: false });

  // 每帧緩動縮放（在 main 迴圈呼叫）
  orbit.update = () => {
    if (Math.abs(orbit.radius - orbit.targetRadius) > 0.01) {
      orbit.radius += (orbit.targetRadius - orbit.radius) * 0.15;
      orbit.apply();
    }
  };
  return orbit;
}
