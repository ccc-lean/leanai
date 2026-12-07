# crypto: Hashing and Encoding Utilities

[English](README.md) | [繁體中文](README.tw.md)

Pure-Lean hashing and encoding utilities. The `web` package uses them for the WebSocket handshake (SHA-1 + Base64) and signed sessions (SHA-256/HMAC).

## Modules

| Module | Contents |
|---|---|
| `Crypto.SHA1` | SHA-1 (FIPS 180-4) |
| `Crypto.SHA256` | SHA-256 and HMAC-SHA256 |
| `Crypto.Base64` | Base64 and base64url encode/decode |

## Usage

```lean
import Crypto
open Crypto

#eval SHA1.hash "abc".toUTF8
#eval Base64.encode "hello".toUTF8   -- "aGVsbG8="
```
