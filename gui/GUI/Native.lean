namespace GUI.Native

/-! 對應 `native/c/leanai_gui_shim.c` 與 Rust 的 `leanai_gui_native`。
    `runNative` 會阻塞直到視窗關閉，且必須在主執行緒（Lean 的 `main`）呼叫。 -/

@[extern "leanai_gui_run_lean"]
opaque runNative (title html assets : @& String) (handler : String → IO String) : IO Unit

/-- 在目前視窗執行 JavaScript。只能在主執行緒呼叫（例如在派送的工作或回呼之中）。 -/
@[extern "leanai_gui_eval_lean"]
opaque evalNative (js : @& String) : IO Unit

/-- 把工作派送到主執行緒執行（可從任何執行緒呼叫）。 -/
@[extern "leanai_gui_dispatch_lean"]
opaque dispatchNative (act : IO Unit) : IO Unit

end GUI.Native
