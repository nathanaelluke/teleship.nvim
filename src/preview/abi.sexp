; Additional stack operations built on the common LuaJIT ABI. Keep the
; caller's stack intact until a protected API invocation returns.
(add
  (module PV
    (fn push_bytes ((s Std.Foreign.C.VoidPtr) (bytes Std.Bytes.Slice)) (returns Unit)
      (do
        (let out (Std.Bytes.Buf.new (~capacity (Std.Bytes.len bytes))))
        (Std.Bytes.Buf.push out bytes)
        (LuaApi.Raw.lua_pushlstring s (Std.Bytes.Buf.freeze out))))
    (fn call ((s Std.Foreign.C.VoidPtr) (argc Int) (results Int)) (returns Unit)
      (errors (:preview String))
      (if (Std.Bool.not (LuaApi.call s argc results))
        (do
          (let msg (LuaApi.text s -1))
          (LuaApi.pop s 1)
          (error (:preview msg)))))
    (fn vim ((s Std.Foreign.C.VoidPtr) (name String)) (returns Unit)
      (do
        (LuaApi.get_field s -10002 "vim")
        (LuaApi.get_field s -1 name)
        (NativePicker.erase s -2)))
    (fn field ((s Std.Foreign.C.VoidPtr) (lib String) (name String)) (returns Unit)
      (do
        (vim s lib)
        (LuaApi.get_field s -1 name)
        (NativePicker.erase s -2)))
    (fn api ((s Std.Foreign.C.VoidPtr) (name String)) (returns Unit) (field s "api" name))
    ; Entry/options metatables may run user code. Never let a Lua error
    ; unwind through an allocating Ship frame. Required fields propagate;
    ; unavailable optional metadata falls back exactly like a missing key.
    (fn get ((s Std.Foreign.C.VoidPtr) (idx Int) (key String)) (returns Unit) (errors (:preview String))
      (match (LuaSafe.get_field s idx key)
        (_ ())
        ((error :callback) (error (:preview (LuaApi.text s -1))))))
    (fn optional ((s Std.Foreign.C.VoidPtr) (idx Int) (key String)) (returns Unit)
      (match (LuaSafe.get_field s idx key)
        (_ ())
        ((error :callback) (do (LuaApi.pop s 1) (LuaApi.Raw.lua_pushnil s)))))
    (fn store ((s Std.Foreign.C.VoidPtr) (idx Int) (key String)) (returns Unit)
      (do
        (let previous (- (LuaApi.top s) 1))
        (match (LuaSafe.set_field s idx key)
          (_ ()) ((error :callback) (NativePicker.set_top s previous)))))
    (fn method ((s Std.Foreign.C.VoidPtr) (obj Int) (name String) (results Int)) (returns Unit)
      (errors (:preview String))
      (do (get s obj name) (NativePicker.push_value s obj) (call s 1 results)))
    (fn set_buffer_option ((s Std.Foreign.C.VoidPtr) (buf Int) (key String) (value Int))
      (returns Unit) (errors (:preview String))
      (do
        (api s "nvim_set_option_value")
        (LuaApi.push s key)
        (NativePicker.push_value s value)
        (LuaApi.table s 0 1)
        (LuaApi.Raw.lua_pushinteger s buf)
        (LuaApi.set_field s -2 "buf")
        (call s 3 0)))
    (fn failure ((s Std.Foreign.C.VoidPtr) (message String)) (returns Int)
      (do (LuaApi.Raw.lua_pushnil s) (LuaApi.push s message) 2))))
