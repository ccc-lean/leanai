import Crypto.SHA1
import Crypto.SHA256
import Crypto.Base64

/-! # crypto：雜湊與編碼工具（SHA-1、SHA-256/HMAC、Base64）

純 Lean 實作的通用雜湊與編碼工具。web 套件用於 WebSocket 握手
（SHA-1 + Base64）與 session 簽章（SHA-256/HMAC）。 -/
