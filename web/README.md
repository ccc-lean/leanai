# web: vendored LeanWeb

[English](README.md) | [繁體中文](README.tw.md)

This directory vendors the [LeanWeb](https://github.com/ccc-lean/leanweb) web framework (HTTP/1.1 + WebSocket server, Rust-backed TLS) so that Reservoir builds work without git submodules. It is part of `leanai` and licensed under the repository's MIT license.

Used by the `world` package (`World.Animate`, `World.WebAnim`) to render FrozenLake / CartPole animations in the browser.

- Build the library: `lake build` (pure Lean, no Rust needed)
- Build the TLS backend (only needed for the `demo`/`webapp` executables and for linking `world`'s executables): `sh tls/build.sh` (requires Rust/cargo)
- See the original repository for full documentation.
