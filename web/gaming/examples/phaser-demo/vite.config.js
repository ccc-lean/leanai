import { defineConfig } from 'vite';

// 開發：npm run dev → http://127.0.0.1:5173（HMR），ws 代理到 leanai 後端
// 產物：npm run build → dist/，交給 Game.Page.serveRelay（把 dir 指到 dist）服務
export default defineConfig({
  root: 'public',
  base: './',
  server: {
    port: 5173,
    proxy: { '/ws': { target: 'ws://127.0.0.1:8090', ws: true } },
  },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
  },
});
