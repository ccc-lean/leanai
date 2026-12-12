# crypto：雜湊與編碼工具

[English](README.md) | [繁體中文](README.tw.md)

純 Lean 實作的雜湊與編碼工具。web 套件用於 WebSocket 握手（SHA-1 + Base64）
與 session 簽章（SHA-256/HMAC）。

## 模組

| 模組 | 內容 |
|---|---|
| `Crypto.SHA1` | SHA-1（FIPS 180-4） |
| `Crypto.SHA256` | SHA-256 與 HMAC-SHA256 |
| `Crypto.Base64` | Base64 與 base64url 編解碼 |

## 使用範例

```lean
import Crypto
open Crypto

#eval SHA1.hash "abc".toUTF8
#eval Base64.encode "hello".toUTF8   -- "aGVsbG8="
```
