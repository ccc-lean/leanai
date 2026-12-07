# web：內嵌版 LeanWeb

[English](README.md) | [繁體中文](README.tw.md)

本目錄收錄 [LeanWeb](https://github.com/ccc-lean/leanweb) 網頁框架（HTTP/1.1 + WebSocket 伺服器、Rust 後端 TLS），讓 Reservoir 不需要 git submodule 也能建置。它已是 `leanai` 的一部分，適用本儲存庫的 MIT 授權。

`world` 套件（`World.Animate`、`World.WebAnim`）用它把 FrozenLake／CartPole 動畫呈現在瀏覽器。

- 建置函式庫：`lake build`（純 Lean，不需要 Rust）
- 建置 TLS 後端（只有 `demo`／`webapp` 執行檔與連結 `world` 的執行檔需要）：`sh tls/build.sh`（需 Rust/cargo）
- 完整文件見原始儲存庫。
